-- Hardware boundary: only the flight coroutine writes motors, only the gas coroutine writes burners.
local A=require('domination_math');local C=require('domination_config')
local P=require('domination_performance')
local F=require('domination_control');local S=require('domination_sensors');local Z=require('domination_balloons')
local KineticCalibration=require('domination_kinetic_calibration')
local Rec=require('domination_recorder');local Gateway=require('domination_actuators');local H=require('domination_hardware');local Replay=require('domination_replay_context')
local K=require('domination_kinetic');local State=require('domination_state');local Mix=require('domination_mixer')
local E={cmd={},driveStop={},controller=F.new(),health={degraded=true,blockDrive=true,gyroFault=true},gas={ready=false}}
local names={'S1','S2','S3','S4','M1','M2','T1'}
local function validConfig()
 local seen={}
 for _,n in ipairs(names) do local id=C.motors[n];assert(A.finite(id) and id>=0 and id==math.floor(id) and not seen[id],'Invalid/duplicate motor ID '..n);seen[id]=true end
 for _,n in ipairs({'S1','S2','S3','S4'}) do assert(math.abs(C.liftSign[n])==1,'Invalid lift sign '..n) end
 assert(C.liftMin>=0 and C.liftMin<C.liftLow and C.liftLow<=C.liftNeutral and C.liftNeutral<=C.liftHigh and C.liftHigh<=C.liftMax and C.liftMax<=256,'Invalid lift limits')
 assert(C.motorTolerance>=0 and C.motorSettle>=0 and C.motorMismatchDwell>0 and C.motorMismatchPolls>=2 and C.driveLossDwell>0,'Invalid motor verification limits')
 assert(C.mainMax>0 and C.mainMax<=256 and C.yawMax>=0 and C.alignYawMax>=0 and C.alignYawMax<=256 and C.sideMax<=256 and C.thrustExponent>0,'Invalid motor limits')
 if C.gasIndependentZones then
  assert(A.finite(C.gasMidLever) and C.gasMidLever>=0.05 and C.gasMidLever<=0.95 and A.finite(C.gasMidShare) and C.gasMidShare>=0 and C.gasMidShare<=1,'Invalid independent balloon lever or share')
  assert(A.finite(C.gasMidTrimMax) and C.gasMidTrimMax>=0 and C.gasMidTrimMax<=Z.zones.MID_A.capacity/2 and A.finite(C.gasMidLagMax) and C.gasMidLagMax>0,'Invalid independent balloon trim limits')
 end
end
validConfig()
local function parallelJobs(jobs) if #jobs>0 then parallel.waitForAll(table.unpack(jobs)) end end
local revisions,writing,changedAt,rewrite,driveSince,bearingSince={},{},{},{},{},{}
-- Sole V2 command journal; invalidate cached intervals on both write edges.
local commandJournal={};local commandEpoch=0;local capabilityCache
-- Optional identities disappear on an unloaded RSC. Keep the last definite
local observedTopology={}
local zeroSince,discrepancies,stallSince={},{},{}
-- The cap is learned per actuator group, with symmetric lift/main allocation.
local stressSince,stressCaps,stressLast,stressProbe={},{},{},{}
local function stressGroup(n) return C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main' end
local groupMax={lift=C.liftMax,side=C.sideMax,main=C.mainMax}
local calibration=KineticCalibration.new(groupMax,nil,C.recorderStorageReserve)
function E.flushCalibration(now) return calibration:flush(now) end
local function derate(snapshot,now)
 local affected={}
 for n,m in pairs(snapshot.motors) do
  if m.overstress==true then
   affected[n]=true
   if m.network~=nil then
    for other,row in pairs(snapshot.motors) do if row.network==m.network then affected[other]=true end end
   end
  end
 end
 local groups,peaks,unknown={},{},{}
 for n in pairs(affected) do groups[stressGroup(n)]=true end
 -- A stationary motor on a shared overloaded network must not teach a
 for n,m in pairs(snapshot.motors) do
  local group=stressGroup(n)
  if m.error or type(m.overstress)~='boolean' or not A.finite(m.target)
    or not A.finite(m.speed) or type(m.hasSource)~='boolean' then unknown[group]=true end
  if groups[group] and A.finite(m.target) then
   peaks[group]=math.max(peaks[group] or 0,math.abs(m.target))
  end
 end
 -- Shared-network overload: shed nonessential propulsion before lift.
 if groups.lift and ((groups.main and (peaks.main or 0)>5) or (groups.side and (peaks.side or 0)>5)) then
  groups.lift=nil;stressLast.lift=now
 end
 for group,max in pairs(groupMax) do
  if groups[group] then
   local prior=stressCaps[group] or max
   local peak=peaks[group] or 0
   -- One reduction, then wait for the lower target to actually be
   local first=stressCaps[group]==nil
   if peak>0 and (first or (peak<=prior+1 and now-(stressProbe[group] or now)>=1)) then
    stressCaps[group]=math.min(prior,math.floor(peak*.75))
    stressProbe[group]=now
   end
   stressLast[group]=now
  elseif unknown[group] then
   -- An unreadable RSC is not an observed quiet kinetic network.
   stressLast[group]=now
  elseif calibration.hardwareId and not calibration.networkUnverified and not (calibration.unknownGroups and calibration.unknownGroups[group]) and stressCaps[group] and now-(stressLast[group] or now)>=60 and now-(stressProbe[group] or now)>=1 then
   stressCaps[group]=math.min(max,stressCaps[group]+1);stressProbe[group]=now
   if stressCaps[group]>=max then stressCaps[group]=nil end
  end
 end
 snapshot.stressCaps=calibration:effectiveCaps(stressCaps)
end
local function apply(out,refresh,lease,experiment,stop)
 local jobs,errors={},{};local stale=false
 local function valid()
  if not lease then return true end
  local ok,value=pcall(lease);return ok and not not value
 end
 if not valid() then return true,'',true end
 for _,n in ipairs(names) do
  local motor=n;local target=out[motor]
  local health=E.health
  local available=not health.availability or health.availability[motor]~=false
  local safeZero=target==0 and not C.liftSign[motor] and (stop or not available)
  if not available and not safeZero then E.cmd[motor]=nil end
  -- For an unverified stopped drive retry at the next health sample, not on
  local lastStop=E.driveStop[motor]
  local retryStop=safeZero and (not lastStop or lastStop.health~=health)
  if target~=nil and ((available and not safeZero and (rewrite[motor] or E.cmd[motor]~=target)) or
                    (safeZero and (refresh or retryStop))) then
   jobs[#jobs+1]=function()
    local prior=E.cmd[motor]
    revisions[motor]=(revisions[motor] or 0)+1;writing[motor]=true
    local rows=commandJournal[motor] or {};commandJournal[motor]=rows
    local entry={revision=revisions[motor],target=target,prior=prior,started=os.clock(),pending=true}
    rows[entry.revision%C.capabilityJournalSize]=entry;commandEpoch=commandEpoch+1
    local result
    if safeZero then result=Gateway.stopMotor(motor,lease)
    else result=Gateway.motor(motor,target,lease,experiment) end
    local ok,err=result.ok,result.error;writing[motor]=nil
    if entry then entry.pending=false;entry.ok=ok;entry.attempted=result.attempted;entry.stale=result.stale;entry.finished=result.finished or os.clock();commandEpoch=commandEpoch+1 end
    if result.stale then stale=true end
    if safeZero and not result.stale then
     E.driveStop[motor]={health=health,commanded=result.writeAccepted==true,verified=result.verified==true,
      disconnected=result.disconnected or nil,verificationUnavailable=result.verificationUnavailable or nil,readback=result.readback}
    end
    if result.disconnected then
     E.cmd[motor]=nil;driveSince[motor]=nil;zeroSince[motor]=nil;bearingSince[motor]=nil
     Rec.record('motors',{motor=motor,requested=target,prior=prior,attempted=false,disconnected=true,revision=revisions[motor]},true)
     return
    end
    if result.stale and not result.attempted then
     Rec.record('motors',{motor=motor,requested=target,prior=prior,commanded=E.cmd[motor],revision=revisions[motor],stale=true,attempted=false,error=err},true)
     return
    end
    if ok then E.cmd[motor]=target end
    changedAt[motor]=result.finished or os.clock();rewrite[motor]=nil
    if not ok then driveSince[motor]=nil
    elseif math.abs(target)<=5 then
     driveSince[motor]=nil
     -- T1 is a surveyed idle controller. A main/lift source that failed
     -- while driving must still be checked after a safety stop.
     if motor=='T1' then zeroSince[motor]=nil end
    elseif not prior or math.abs(prior)<=5 or prior*target<0 then driveSince[motor]=changedAt[motor] end
    if not ok or math.abs(target)<C.bearingDemandMin then bearingSince[motor]=nil
    elseif not prior or math.abs(prior)<C.bearingDemandMin or prior*target<0 then bearingSince[motor]=changedAt[motor] end
    if not ok then E.cmd[motor]=nil;errors[#errors+1]=motor..': '..tostring(err) end
    Rec.record('motors',{motor=motor,requested=target,prior=prior,commanded=E.cmd[motor],revision=revisions[motor],started=result.started,finished=changedAt[motor],ok=ok,attempted=result.attempted,stale=result.stale,error=not ok and tostring(err) or nil,readback=result.readback,stopRetried=result.stopRetried,verified=result.verified,writeAccepted=result.writeAccepted,verificationUnavailable=result.verificationUnavailable},result.stale or not ok)
   end
  end
 end
 parallelJobs(jobs)
 return #errors==0,table.concat(errors,'; '),stale or not valid()
end
function E.stopDrive()
 E.controller.main,E.controller.side,E.controller.yaw,E.controller.limit,E.controller.stable=0,0,0,0,0
 E.controller.appliedMain=0
 return apply({M1=0,M2=0,T1=0},true,nil,nil,true)
end
function E.sample() return S.sample() end
-- Poll target AND network state. RSC getSpeed is network RPM, not actual propeller RPM.
function E.pollHealth(preferQuiet)
 local queuedAt=os.clock()
 local old=E.health
 local busy=false
 for n in pairs(C.liftSign) do if writing[n] then busy=true;break end end
 local deferred=preferQuiet and busy and old and not old.gyroFault and not old.blockDrive and not old.degraded
  and A.finite(old.time) and queuedAt>=old.time and queuedAt-old.time<=C.healthInterval+.1
 if deferred then sleep(0) end
 local snapshot={time=os.clock(),queuedAt=queuedAt,quietYield=not not deferred,motors={},commandable={},availability={},verified={},degraded=false,blockDrive=false,gyroFault=false,issues={}}
 snapshot.quietWait=snapshot.time-queuedAt
 local jobs={}
 for _,n in ipairs(names) do
  local motor=n
  jobs[#jobs+1]=function()
   local m={};snapshot.motors[motor]=m
   local expected,revision=E.cmd[motor],revisions[motor]
   local started=os.clock();m.started=started;local inFlight=writing[motor];m.observedRevision=revision;m.inFlight=inFlight or nil
   local ok,err=pcall(function()
    -- Revision capture and health policy stay here; raw reads belong to HAL.
    H.motor(motor,m)
    m.readFinished=os.clock();m.readRevision=revisions[motor];m.readInFlight=writing[motor] or nil
    m.readCoherent=not inFlight and not writing[motor] and revision==revisions[motor]
    m.expected=expected
    assert(A.finite(m.target),m.targetError or 'invalid target')
    if m.overstress==true then
     stressSince[motor]=stressSince[motor] or os.clock()
     zeroSince[motor]=nil;discrepancies[motor]=nil
     m.stressSeconds=os.clock()-stressSince[motor]
     m.transientOverstress=m.stressSeconds<5
     error('overstressed network')
    end
    stressSince[motor]=nil
    local now=os.clock();local coherent=m.readCoherent and expected~=nil
    local stable=coherent and changedAt[motor] and started-changedAt[motor]>=C.motorSettle
    local mismatch=coherent and math.abs(m.target-expected)>C.motorTolerance
    local confirmed=stable and mismatch
    if mismatch and not confirmed then
     local expectedRow=State.copy(m);expectedRow.target=expected
     local bound=K.commandInterval(expectedRow,commandJournal[motor],revision or 0,started-C.motorSettle,now,motor)
     confirmed=bound and (m.target<bound.lower-C.motorTolerance or m.target>bound.upper+C.motorTolerance)
    end
    local d=discrepancies[motor]
    if confirmed then
     if not d or now-d.last>math.max(1.25,C.healthInterval*2+.2) then d={since=now,count=0};discrepancies[motor]=d end
     d.last=now;d.count=d.count+1
     if d.count>=C.motorMismatchPolls and now-d.since>=C.motorMismatchDwell then
      rewrite[motor]=true;discrepancies[motor]=nil;error('persistent target control failure (expected '..expected..', got '..m.target..')')
     end
    elseif coherent and not mismatch or d and now-d.last>math.max(1.25,C.healthInterval*2+.2) then discrepancies[motor]=nil end
    if not A.finite(m.speed) or type(m.overstress)~='boolean' or type(m.hasSource)~='boolean' then snapshot.degraded=true end
    -- Never infer propeller RPM from RSC network speed. An idle/transitioning motor may have no source.
    local current=E.cmd[motor]
    local lost=m.hasSource==false or A.finite(m.speed) and math.abs(m.speed)<.1
    local active=current and math.abs(current)>5 and driveSince[motor] and driveSince[motor]<=started
    if lost and (active or motor~='T1' and zeroSince[motor]) then
     zeroSince[motor]=zeroSince[motor] or now
     if now-zeroSince[motor]>=C.driveLossDwell then error('no kinetic drive') end
    elseif m.hasSource==true and A.finite(m.speed) and math.abs(m.speed)>=.1 or motor=='T1' and current==0 then zeroSince[motor]=nil end
    local bearing=C.bearings[motor]
    if bearing then
     H.motorBearing(bearing,m)
    end
   end)
   m.finished=os.clock()
   -- Readback/polling faults revoke ordinary allocation, not reachability
   snapshot.commandable[motor]=m.commandable==true
   snapshot.availability[motor]=m.commandable==true and (ok or m.overstress==true and A.finite(m.target))
   snapshot.verified[motor]=m.commandable==true and ok and expected~=nil and not inFlight and not writing[motor]
    and revision==revisions[motor] and A.finite(m.target) and math.abs(m.target-expected)<=C.motorTolerance
   if not ok then
    m.error=tostring(err);snapshot.issues[#snapshot.issues+1]=motor..': '..m.error
    snapshot.blockDrive=true;if motor:sub(1,1)=='S' then snapshot.gyroFault=true end
   end
  end
 end
 -- Sample the meter concurrently with the RSC reads. This shortens
 local meters={}
 local meterRevisions=State.copy(revisions);local meterWriting=State.copy(writing)
 jobs[#jobs+1]=function() snapshot.meterStarted=os.clock();meters=H.kineticMeters();snapshot.meterFinished=os.clock() end
 parallelJobs(jobs)
 snapshot.time=os.clock()
 snapshot.topology={}
 snapshot.liftReadConflicts=0;snapshot.liftPublishConflicts=0
 for n,m in pairs(snapshot.motors) do
  local known=observedTopology[n] or {}
  m.publishRevision=revisions[n];m.publishInFlight=writing[n] or nil
  m.identityCoherent=not m.inFlight and not writing[n] and m.observedRevision==revisions[n]
  if C.liftSign[n] then
   if not m.readCoherent then snapshot.liftReadConflicts=snapshot.liftReadConflicts+1
   elseif not m.identityCoherent then snapshot.liftPublishConflicts=snapshot.liftPublishConflicts+1 end
  end
  local row={network=m.identityCoherent and m.network~=nil and m.network or known.network,
             anchor=m.identityCoherent and m.anchor~=nil and m.anchor or known.anchor}
  observedTopology[n]=row;snapshot.topology[n]=row
 end
 if calibration:observe(C,snapshot.motors,stressCaps,snapshot.time) then
  for group in pairs(groupMax) do stressLast[group]=snapshot.time;stressProbe[group]=snapshot.time end
 end
 derate(snapshot,snapshot.time)
 calibration:observe(C,snapshot.motors,stressCaps,snapshot.time)
 snapshot.calibration={state=calibration.state,error=calibration.writeError,unknownGroups=calibration.unknownGroups,networkUnverified=calibration.networkUnverified or nil}
 snapshot.meters=meters
 -- A meter and its charged targets must describe the same command
 local coherent=true;local fence={}
 for n,m in pairs(snapshot.motors) do
  fence[n]=not m.inFlight and not writing[n] and not meterWriting[n] and m.observedRevision==revisions[n] and meterRevisions[n]==revisions[n]
  if not fence[n] then coherent=false end
 end
 snapshot.publishedAt=os.clock()
 snapshot.meterRevisions=meterRevisions;snapshot.meterFence=fence
 snapshot.kineticSampleCoherent=coherent
 local transient=#snapshot.issues>0
 for _,m in pairs(snapshot.motors) do if m.error and not m.transientOverstress then transient=false end end
 snapshot.transientOverstress=transient
 local interval,why=K.intervalBudget(snapshot,commandJournal,revisions,os.clock())
 snapshot.capabilityInterval=interval;snapshot.capabilityIntervalReason=why
 snapshot.kinetic=interval and interval.budgets or nil;snapshot.kineticMeasuredAt=interval and interval.sourceAt or nil
 snapshot.kineticReserve=K.summary(snapshot.kinetic,snapshot.motors)
 snapshot.kineticStatus=interval and interval.quality or why or 'UNAVAILABLE';snapshot.kineticNetworkStatus={}
 for id in pairs(meters) do snapshot.kineticNetworkStatus[type(id)..':'..tostring(id)]=snapshot.kineticStatus end
 E.health=snapshot;return snapshot
end
-- Recalculate against the live journal, not just the published revision.
function E.capabilityObservation(now)
 local cached=capabilityCache
 if cached and cached.health==E.health and cached.epoch==commandEpoch and cached.now==now then return cached.interval,cached.reason end
 local interval,why=K.intervalBudget(E.health,commandJournal,revisions,now)
 capabilityCache={health=E.health,epoch=commandEpoch,now=now,interval=interval,reason=why}
 return interval,why
end
function E.healthForFlight(now,g)
 local h=E.health
 local stale=not h.time or now-h.time>C.healthTimeout
 local gas=E.gas
 local bearing=E.bearingState
 local bearingLimited=not bearing or now<bearing.time or now-bearing.time>=C.bearingMaxAge or bearing.limited
 local gasStale=not gas.time or now-gas.time>math.max(4,C.gasInterval*4)
 local interval,why=E.capabilityObservation(now)
 local budget=interval and interval.budgets or nil
 return {degraded=h.degraded or bearingLimited or (g and (gas.degraded or gasStale or not gas.ready)) or false,
  blockDrive=h.blockDrive or stale or (g and not g.noTranslate and (gas.fault or gasStale)) or false,
  gyroFault=h.gyroFault or stale,transientOverstress=h.transientOverstress and not stale or false,stressCaps=h.stressCaps,availability=not stale and h.availability or nil,kinetic=budget,capabilityAvailable=interval~=nil,capabilityReason=why,capabilityValidUntil=interval and interval.validUntil or nil,kineticReserve=budget and K.summary(budget,h.motors) or nil,kineticStatus=interval and interval.quality or why or 'UNAVAILABLE',kineticNetworkStatus=h.kineticNetworkStatus}
end
-- A lease includes the constraints used by the allocator, not just
local function allocationLease(initial,out,original,initialDegraded,onReject,capabilityValidUntil)
 local observed=initial;local before=State.copy(E.cmd)
 local function reject(reason) if onReject then onReject(reason) end;return false end
 return function()
  if original then local ok,reason=original(out);if not ok then return reject(reason or 'SAFETY_LEASE') end end
  -- Rotor evidence can change independently of the RSC health revision.
  if not initialDegraded and E.healthForFlight(os.clock()).degraded
   and math.max(math.abs(out.M1 or 0),math.abs(out.M2 or 0),math.abs(out.T1 or 0))>C.degradedMax then return reject('HARDWARE_DEGRADED') end
  if capabilityValidUntil and os.clock()>capabilityValidUntil then return reject('CAPABILITY_INTERVAL_EXPIRED') end
  local h=E.health
  if A.finite(h.time) and os.clock()-h.time>C.healthTimeout then return reject('HEALTH_STALE') end
  if h==observed then return true end
  if not A.finite(h.time) then return reject('HEALTH_UNAVAILABLE') end
  local function value(map,n) return map and map[n] or nil end
  for _,n in ipairs(names) do
   local prior=observed.availability and observed.availability[n]~=false
   local current=h.availability and h.availability[n]~=false
   if prior~=current or (observed.commandable and observed.commandable[n])~=(h.commandable and h.commandable[n]) then return reject('MOTOR_AVAILABILITY') end
   local prevMotor=(observed.topology or observed.motors or {})[n]
   local motor=(h.topology or h.motors or {})[n]
   if prevMotor and motor then
    if prevMotor.network~=nil and motor.network~=nil and prevMotor.network~=motor.network then return reject('NETWORK_CHANGED') end
    if prevMotor.anchor~=nil and motor.anchor~=nil and prevMotor.anchor~=motor.anchor then return reject('NETWORK_ANCHOR_CHANGED') end
   end
   local old=value(observed.stressCaps,stressGroup(n))
   local cap=value(h.stressCaps,stressGroup(n))
   -- Raw test overrides can exceed normal hard caps, never evade a
   if cap and (not old or cap<old) and math.abs(out[n] or 0)>cap then return reject('STRESS_CAP_'..stressGroup(n)) end
  end
  for id,prior in pairs(observed.kinetic or {}) do
   local current=h.kinetic and h.kinetic[id]
   -- Missing budget is a loss of prediction, not observed overload.
   local status=h.kineticNetworkStatus and h.kineticNetworkStatus[id] or h.kineticStatus
    if not current and (status=='CAPACITY_CHANGED_OR_LOW' or status=='TOPOLOGY_OR_HEALTH_CHANGED') then return reject('KINETIC_CONTRADICTION') end
   if current then
   for n,m in pairs(prior.motors) do
    if not current.motors[n] or current.motors[n].cost~=m.cost then return reject('KINETIC_COEFFICIENT_OR_TOPOLOGY') end
   end
   for n in pairs(current.motors) do if not prior.motors[n] then return reject('KINETIC_TOPOLOGY') end end
   end
  end
  local interval=E.capabilityObservation(os.clock())
  -- A newly published V2 budget may restrict an in-flight batch even
  -- when subsequent journal writes prevent a fresh interval. It never
  -- grants additional authority to a later batch.
  if not K.transitionFeasible(before,out,h.kinetic) or not K.transitionFeasible(before,out,interval and interval.budgets or nil) then return reject('KINETIC_CAPACITY') end
  observed=h
  return true
 end
end
local flightModel={}
local lastMotion
local publishedBrake
function E.brakingEnvelope(now)
 local h=E.health
 local stale=not A.finite(h.time) or now<h.time or now-h.time>C.healthTimeout
 local bearing=E.bearingState
 local degraded=not not (h.degraded or not bearing or now<bearing.time or now-bearing.time>=C.bearingMaxAge or bearing.limited)
 local coefficient=flightModel.brakeCeiling
 local sideCoefficient=math.min(flightModel.sideBrakePositiveCeiling or math.huge,flightModel.sideBrakeNegativeCeiling or math.huge)
 if sideCoefficient==math.huge then sideCoefficient=nil end
 local interval,why=E.capabilityObservation(now)
 -- Real health publications always have a meter collection (possibly
 -- empty). Missing current authority must never restore nominal braking.
 -- The pure limit model is also used by isolated simulation fixtures.
 local live=h.meters~=nil
 local expired=h.kinetic and (not A.finite(h.kineticMeasuredAt) or now<h.kineticMeasuredAt or now-h.kineticMeasuredAt>C.capabilityMaxAge)
 local p=publishedBrake
 if not p or p.health~=h or p.stale~=stale or p.degraded~=degraded or p.coefficient~=coefficient or p.sideCoefficient~=sideCoefficient
  or p.bearing~=bearing or p.expired~=expired or p.epoch~=commandEpoch or p.intervalAvailable~=(interval~=nil) then
  local input=State.copy(h)
  if live then
   input.kinetic=interval and K.forCommands(interval.budgets,E.cmd) or nil
   input.capabilityQuality=interval and 'INTERVAL_ESTIMATED' or 'UNAVAILABLE'
   input.capabilitySourceAt=interval and interval.sourceAt;input.capabilityValidUntil=interval and interval.validUntil
  elseif expired then input.kinetic=nil;input.capabilityQuality='UNAVAILABLE' end
  local env=P.brakingEnvelope(input,coefficient,stale,degraded,sideCoefficient,bearing)
  if live and not interval then env.capabilityReason=why end
  -- A new epoch can preserve exactly the same projected capability.
  -- Reuse the published value only for identical evidence and bounds.
  if p and p.health==h then
   local prior=p.env;local equal=true
   for k,v in pairs(env) do if k~='directions' and prior[k]~=v then equal=false end end
   for k,v in pairs(prior) do if k~='directions' and env[k]~=v then equal=false end end
   for k,v in pairs(env.directions) do if prior.directions[k]~=v then equal=false end end
   if equal then env=prior end
  end
  p={health=h,stale=stale,degraded=degraded,coefficient=coefficient,sideCoefficient=sideCoefficient,bearing=bearing,expired=expired,
   epoch=commandEpoch,intervalAvailable=interval~=nil,env=env};publishedBrake=p
 end
 return p.env
end
function E.update(s,g,lease,decision,generation)
 local healthSnapshot=E.health
 local healthTime=healthSnapshot.time
 local h=E.healthForFlight(os.clock(),g)
 if not s.pressure then h.degraded=true end
 -- Observe before issuing a new command, against the independently read
 local now=os.clock()
 local b=E.bearingState
 if b and now>=b.time and now-b.time<C.bearingMaxAge then h.propulsion=Mix.physicalWrench(b.commands,s,b.rows,b.time,now);h.bearing=b;h.now=now;h.rotorJournal=commandJournal;h.rotorRevisions=revisions end
 if not flightModel.checked or now-flightModel.checked>=.45 then
  local ready=not lease or lease()
  local observed={};for k,v in pairs(E.health) do observed[k]=v end
  observed.propulsion=h.propulsion;observed.bearingCommands=b and b.commands
  E.flightModel=P.observeFlightModel(flightModel,s,ready and g or nil,E.diag,observed,E.gas,E.cmd,now,generation)
 end
 h.flightModel=flightModel.control
 h.kinetic=K.forCommands(h.kinetic,E.cmd)
 local candidate=State.copy(E.controller)
 local out,diag=F.step(candidate,s,g,h)
 -- Persist the compact qualified model input once, not the live journal
 -- or another copy of the complete raw bearing acquisition.
 local model=diag.allocation and diag.allocation.model
 if model then h.rotorState=model.evidence;model.evidence=nil end
 h.bearing=nil;h.rotorJournal=nil;h.rotorRevisions=nil -- independently recorded; never duplicate live journal in control rows
 diag.generation=generation
 -- Same existing command path and order: diagnostics never touch hardware.
 local leaseReason
 local ok,err,stale=apply(out,false,allocationLease(healthSnapshot,out,lease,h.degraded,function(reason)leaseReason=reason end,h.capabilityValidUntil),diag.testOverride and diag.testActuation or nil)
 local observation=Replay.actuation(s,decision,h,diag,ok,stale,healthTime)
 local motion={verticalReference=diag.desiredV,referenceAcceleration=diag.components and diag.components.vertical and diag.components.vertical.referenceAcceleration}
 local prior=lastMotion;local elapsed=prior and s.time-prior.time
 if prior and prior.generation==generation and prior.source==s.linearSource and elapsed>=.02 and elapsed<=C.sensorTimeout and s.hasPoseInterval
  and A.finite(s.vxWorld) and A.finite(s.vyWorld) and A.finite(s.vzWorld) and A.finite(prior.vx) and A.finite(prior.vy) and A.finite(prior.vz) then
  motion.acceleration={x=(s.vxWorld-prior.vx)/elapsed,y=(s.vyWorld-prior.vy)/elapsed,z=(s.vzWorld-prior.vz)/elapsed}
  if prior.acceleration then motion.jerk={x=(motion.acceleration.x-prior.acceleration.x)/elapsed,y=(motion.acceleration.y-prior.acceleration.y)/elapsed,z=(motion.acceleration.z-prior.acceleration.z)/elapsed} end
  motion.interval=elapsed
 end
 lastMotion={time=s.time,generation=generation,source=s.linearSource,vx=s.vxWorld,vy=s.vyWorld,vz=s.vzWorld,acceleration=motion.acceleration}
 E.controlObservation=observation
 Rec.record('control',{time=s.time,dt=s.dt,goal=g,diagnostics=diag,requested=out,health=h,braking=s.braking,actuation=observation,motion=motion,leaseRejection=leaseReason})
 Rec.record('motors',{cycle=true,time=s.time,requested=out,commanded=E.cmd,stale=stale,
  poseRevision=observation.poseRevision,decisionRevision=observation.decisionRevision,generation=observation.generation})
 if stale or not ok then
  -- The candidate integrators never become authoritative on an incomplete batch.
  local c=E.controller
  c.main=(E.cmd.M1 or 0)/2+(E.cmd.M2 or 0)/2;c.side=E.cmd.T1 or 0
  c.yaw=((E.cmd.M1 or 0)-(E.cmd.M2 or 0))/2
  -- Preserve previously committed hover/attitude trim through an aborted
  for _,n in ipairs({'S1','S2','S3','S4'}) do if E.cmd[n]==nil then c.vTrim,c.pTrim,c.rTrim=0,0,0;break end end
  E.diag=nil;E.collective=nil
 end
 if stale then
  -- A yielding write cannot be cancelled. Correct the propulsion motors at
  local stopped,stopError=E.stopDrive();E.lastMotorOK=false
  Rec.event('actuator.generation_correction',{ok=stopped,error=stopError,reason=leaseReason or 'HEALTH_OR_TOPOLOGY'})
  if not stopped then return false,stopError,h,true end
  return ok,err,h,true
 end
 if ok then E.controller=candidate;E.diag=diag;E.collective=diag.collective;E.goal=g end
 E.lastMotorOK=ok and not h.gyroFault
 if not ok then E.stopDrive() end
 return ok,err,h,false
end
-- Project already-observed control/health into a small display contract.
function E.performanceStatus(now,generation,s,ctx)
 local o=E.controlObservation;local h=E.health;local d=E.diag
 local available=s and A.finite(s.time) and now>=s.time and now-s.time<=C.sensorTimeout and not ctx.recovering
 local live=available and o and o.generation==generation and o.poseRevision==s.poseRevision
  and now>=o.poseTime and now-o.poseTime<=C.sensorTimeout and o.result=='COMMANDED'
 local freshHealth=A.finite(h.time) and now>=h.time and now-h.time<=C.healthTimeout
 local lift=available and s.liftReserve
 local freshLift=type(lift)=='table' and (lift.quality=='ESTIMATED' or lift.quality=='OBSERVED')
  and A.finite(lift.estimatedAt) and now>=lift.estimatedAt and now-lift.estimatedAt<=C.sensorTimeout
 local caps=freshHealth and h.stressCaps
 if caps and not next(caps) then caps=nil end
 local limits=live and o.limits or {}
 local kinetic=freshHealth and h.kineticReserve
 local knownKinetic=type(kinetic)=='table' and A.finite(kinetic.room) and kinetic.room>=0
 local overload=freshHealth and h.transientOverstress==true
 local reason=ctx.holdPending and 'HOLD' or ctx.faultLatched and 'FAULT' or ctx.phase=='HOLD' and 'HOLD'
  or not available and 'STALE' or (overload or limits.stress) and 'STRESS' or limits.radar and 'RADAR'
  or ctx.reserveReady==false and ctx.reserveReason and 'LIFT' or limits.attitude and 'ATTITUDE'
  or limits.saturation and 'SATURATION' or not live and 'UNKNOWN' or 'NONE'
 return {reason=reason,controlAge=live and math.floor((now-o.poseTime)*10+.5)/10 or nil,
  collectiveRPM=live and d.collective or nil,
  liftQuality=freshLift and lift.quality or nil,liftHeadroom=freshLift and A.finite(lift.headroom) and lift.headroom or nil,
  caps=caps,overloadRecoverable=overload or nil,kineticRoom=knownKinetic and kinetic.room or nil,
  kineticPartial=knownKinetic and (kinetic.complete~=true or kinetic.provisional==true) or nil}
end
-- Separate slow hardware sampling, one reading per known chamber for volume accounting.
local pendingGas={}
local chamberValidation={}
function E.pollBearings()
 local started=os.clock();local commands=State.copy(E.cmd);local rev=State.copy(revisions);local inFlight=State.copy(writing)
 local rows=H.bearingRows()
 local now=os.clock();local stalled,missing,groups={},{},{}
 for _,motor in ipairs(names) do
  for _,suffix in ipairs(C.bearingGroups[motor] or {}) do
   local bn='ship_propeller_bearing_'..suffix;local r=rows[bn];local active=bearingSince[motor]
   local target=commands[motor]
   local expected=target and math.abs(target)*C.bearingRotationPerRPM or 0
   local stable=rev[motor]==revisions[motor] and not writing[motor] and changedAt[motor] and started-changedAt[motor]>=C.motorSettle
   if not r or not A.finite(r.rotation) or not A.finite(r.thrust) then missing[#missing+1]=bn;groups[motor]='UNKNOWN';stallSince[bn]=nil
   elseif active and active<=started-C.bearingGrace and (math.abs(r.rotation)<C.bearingStopDegPerTick
    or stable and (math.abs(r.rotation)<expected*C.bearingMinimumFraction
     or math.abs(r.thrust)<expected*C.rotorForcePerDegree[C.liftSign[motor] and 'lift' or motor=='T1' and 'side' or 'main']*.25)) then
    local prior=stallSince[bn]
    if not prior or prior.active~=active then prior={active=active,since=now};stallSince[bn]=prior end
    if now-prior.since>=C.bearingStallDwell then stalled[#stalled+1]=motor..'/'..suffix;groups[motor]='LIMITED' end
   else stallSince[bn]=nil end
  end
 end
 E.bearingState={time=started,publishedAt=now,rows=rows,commands=commands,revisions=rev,inFlight=inFlight,stalled=stalled,missing=missing,groups=groups,limited=#stalled>0 or #missing>0}
 -- Forecast under a fixed hypothetical command. Do not equate the target
 E.bearingState.forecast=Mix.rotorForecast(rows,commands,C.rotorTickHz,nil,started,now)
 return E.bearingState
end
function E.setGas(g,s,stillValid,refresh,reconcile,generation)
 local list=H.burnerNames();local state={time=os.clock(),count=#list,targetsAt500=0,knownFill=0,filled=0,tracking=0,rows={},zones={},degraded=false,ready=false,fault=false,issues={}}
 local jobs={}
 -- Per-device health/target every cycle; shared chamber values once per
 local full=not chamberValidation.time or state.time-chamberValidation.time>=10 or reconcile~=nil
  or chamberValidation.signature~=table.concat(list,'|')
 local representatives={};for _,key in ipairs(Z.order) do representatives[Z.zones[key].names[1]]=true end
 state.fullChamberPoll=full and true or false
 local function issue(n,msg) state.fault=true;state.issues[#state.issues+1]=n..': '..msg end
 if #list~=C.burnerCount then issue('Burners',#list..'/'..C.burnerCount..' connected') end
 for _,key in ipairs(Z.order) do state.zones[key]={commanded=0,count=0,capacity=Z.zones[key].capacity} end
 for _,n in ipairs(list) do
  local bn=n;jobs[#jobs+1]=function()
   local row={name=bn,started=os.clock()};state.rows[bn]=row
   local ok,err=pcall(function()
    local key=assert(Z.lookup[bn],'unexpected burner name');row.zone=key
    local pending=pendingGas[bn]
    local function validTarget(value) return A.finite(value) and value>=0 and value<=C.gasMax end
    H.burner(bn,row,function(target)
     assert(validTarget(target),'invalid target')
     if pending then
      row.expected=pending.target
      if target==pending.target then pendingGas[bn]=nil
      else
       pending.misses=pending.misses+1;row.mismatch=pending.misses
       if pending.misses>=3 then issue(bn,'target readback mismatch: expected '..pending.target..', got '..target);pendingGas[bn]=nil end
      end
     end
    end,function(target)return validTarget(target) and (not pending or target==pending.target) end,full or representatives[bn]==true)
    if row.sharedStarted then assert(row.capacity==Z.zones[key].capacity,'balloon capacity differs from survey') end
    assert(row.attached~=false,'no balloon');assert(row.active~=false or row.target==0,'inactive burner')
    assert(not A.finite(row.signal) or row.signal>0,'no redstone signal')
    if row.signal~=15 or type(row.attached)~='boolean' or type(row.active)~='boolean' or (row.sharedStarted and (not A.finite(row.volume) or not A.finite(row.volumeTarget))) then state.degraded=true end
   end)
   row.finished=os.clock();if not ok then row.error=tostring(err);issue(bn,row.error) end
  end
 end
 parallelJobs(jobs)
 -- A failed/missing representative does not fabricate chamber data. Try
 for _,key in ipairs(Z.order) do
  local spec=Z.zones[key];local shared
  local function valid(r) return r and not r.error and r.capacity==spec.capacity and A.finite(r.volume) and A.finite(r.volumeTarget) end
  for _,n in ipairs(spec.names) do local r=state.rows[n];if valid(r) then shared=r;break end end
  if not shared and not full then
   chamberValidation={}
   for _,n in ipairs(spec.names) do local r=state.rows[n]
    if r and not r.error and not r.sharedStarted then
     local ok=pcall(H.burnerChamber,n,r);if ok and valid(r) then shared=r;break end
    end
   end
  end
  if shared then
   for _,n in ipairs(spec.names) do local r=state.rows[n]
    if r and not r.error then
     if not r.sharedStarted then
      r.sharedFrom=shared.name;r.sharedStarted=shared.sharedStarted;r.sharedFinished=shared.sharedFinished
      for _,f in ipairs({'volume','volumeTarget','capacity','lift','change'}) do r[f]=shared[f] end
     elseif full and valid(r) and (math.abs(r.volume-shared.volume)>math.max(10,spec.capacity*.05) or math.abs(r.volumeTarget-shared.volumeTarget)>math.max(10,spec.capacity*.05)) then
      state.degraded=true;chamberValidation={}
     end
    end
   end
  else state.degraded=true;chamberValidation={} end
 end
 if full and not state.fault and not state.degraded then chamberValidation={time=state.time,signature=table.concat(list,'|')} end
 if state.fault or state.degraded then chamberValidation={} end
 state.measuredFinished=os.clock()
 -- Validate exact mapped burner names and surveyed chamber capacities.
 local total=0
 for _,key in ipairs(Z.order) do
  local zone=state.zones[key];local spec=Z.zones[key]
  local sum=0;local count=0
  for _,n in ipairs(spec.names) do
   local row=state.rows[n]
   if row and A.finite(row.target) then
    sum=sum+row.target;count=count+1
    if A.finite(row.volume) and A.finite(row.volumeTarget) then
     state.knownFill=state.knownFill+1
     if math.abs(row.volume-row.volumeTarget)<=math.max(2,0.10*row.volumeTarget) then state.tracking=state.tracking+1 end
     if math.abs(row.volume-row.volumeTarget)<=math.max(1,0.02*row.volumeTarget) then state.filled=state.filled+1 end
     if not zone.volume then zone.volume=row.volume;zone.targetVolume=row.volumeTarget;zone.lift=row.lift;zone.change=row.change end
    end
   else issue(n,'mapped burner missing') end
  end
  zone.count=count;zone.commanded=math.min(sum,spec.capacity);total=total+zone.commanded
  if count~=#spec.names then state.degraded=true end
 end
 state.totalTarget=total
 -- Count each surveyed chamber once, not once per burner.
 local volume=0;local volumeKnown=true
 for _,key in ipairs(Z.order) do local z=state.zones[key];if z.volume then volume=volume+z.volume else volumeKnown=false end end
 state.volume=volumeKnown and volume or nil
 local now=os.clock();local dt=A.clamp(now-(E.lastGasTime or (now-C.gasInterval)),0.05,3)
 if reconcile then dt=reconcile.dt else E.lastGasTime=now end
 if refresh then g,s=refresh() end
 if g and s and g.y and not state.fault and (not stillValid or stillValid()) then
  local diag=Z.validDiag(E.diag,s,g,generation,os.clock())
  local input=Replay.gas(state,s,g,diag,E.gasPlan,dt,now)
  local targets,plan=Z.plan(state,s,g,diag,E.gasPlan,dt)
  local superseded=false
  input.targets=targets
  if not reconcile then state.replay=input;state.plan=plan end
  if targets then
   jobs={}
   for _,row in pairs(state.rows) do local r=row;jobs[#jobs+1]=function()
    local ok,err=pcall(function()
     local target=plan.testActuation and targets[r.name] or A.round(A.slew(r.target,targets[r.name],math.max(8,35*dt),1))
     if reconcile then
      local vent=reconcile.rows[r.name]
      if not vent or r.target~=vent.target or plan.testActuation or g.radarClimbBlocked then return end
      target=math.min(target,vent.previous)
      if target<=r.target then return end
     end
     -- Use the surveyed controller minimum for every path, including fill-only.
     if plan.arrivalGasHold and plan.total<=state.totalTarget then target=r.target end
     target=math.max(C.gasMinTarget,(g.recoveryFillOnly or plan.arrivalGasHold) and r.target or 0,target)
     local lease=stillValid and function()return stillValid(target>r.target,reconcile~=nil)end or nil
     if target==r.target then return end
     if pendingGas[r.name] then superseded=true;return end
     if lease and not lease() then superseded=true;r.writeRejected=true;return end
     if target~=r.target and not pendingGas[r.name] then
      r.requested=targets[r.name];r.attempted=target
      local result=Gateway.burner(r.name,target,lease)
      r.writeStarted=result.started;r.writeFinished=result.finished;r.writeOK=result.ok;r.writeStale=result.stale;r.writeAttempted=result.attempted
      if result.stale then Rec.event('actuator.burner_superseded',{burner=r.name,attempted=result.attempted,ok=result.ok,target=target,previous=r.target}) end
      if result.stale then superseded=true end
      if result.ok then
       r.changed=true
       if result.stale then
        if target<r.target then
         state.staleVent=state.staleVent or {rows={},dt=dt}
         state.staleVent.rows[r.name]={target=result.target,previous=r.target}
        end
       else
        pendingGas[r.name]={target=result.target,misses=0};r.expected=result.target
       end
       if reconcile then Rec.event('actuator.burner_reconciled',{burner=r.name,target=target,previous=r.target,stale=result.stale}) end
      elseif not result.stale or result.attempted then error(result.error or 'burner write failed') end
     end
    end)
    if not ok then r.error=tostring(err);issue(r.name,r.error) end
   end end
   parallelJobs(jobs)
  end
  if not reconcile and not superseded and not state.fault and (not stillValid or stillValid()) then E.gasPlan=plan end
 end
 state.totalTarget=0
 for _,key in ipairs(Z.order) do
  local z=state.zones[key];local sum=0
  for _,n in ipairs(Z.zones[key].names) do local r=state.rows[n];if r and A.finite(r.target) then
   sum=sum+r.target;state.min=math.min(state.min or r.target,r.target);state.max=math.max(state.max or r.target,r.target)
   if r.target==C.gasMax then state.targetsAt500=state.targetsAt500+1 end
  end end
  z.commanded=math.min(sum,z.capacity);state.totalTarget=state.totalTarget+z.commanded
 end
 state.ready=not state.fault and state.knownFill==C.burnerCount and not state.degraded
 state.full=state.ready and state.volume~=nil and state.volume>=Z.capacity*0.98
 state.publishedAt=os.clock();state.measuredAt=state.time;E.gas=state;E.gasMin,E.gasMax,E.burnersAt500=state.min,state.max,state.targetsAt500
 E.cruiseReady=state.full==true
 return state
end
return E
