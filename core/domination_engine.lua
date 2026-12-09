-- Hardware boundary: only the flight coroutine writes motors, only the gas coroutine writes burners.
local A=require('domination_math');local C=require('domination_config')
local F=require('domination_control');local S=require('domination_sensors');local Z=require('domination_balloons')
local Rec=require('domination_recorder');local Gateway=require('domination_actuators');local H=require('domination_hardware');local Replay=require('domination_replay_context')
local E={cmd={},controller=F.new(),health={degraded=true,blockDrive=true,gyroFault=true},gas={ready=false}}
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
local zeroSince,discrepancies,stallSince={},{},{}
-- The cap is learned per actuator group, with symmetric lift/main allocation.
-- Keep it for this Core session; only slowly probe upward after a quiet minute.
local stressSince,stressCaps,stressLast,stressProbe={},{},{},{}
local function stressGroup(n) return C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main' end
local groupMax={lift=C.liftMax,side=C.sideMax,main=C.mainMax}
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
 local reductions={}
 for n in pairs(affected) do
  local m=snapshot.motors[n];local group=stressGroup(n)
  local base=math.min(stressCaps[group] or groupMax[group],math.abs(E.cmd[n] or m.target or groupMax[group]))
  if not A.finite(base) then base=0 end
  local cap=math.max(0,math.floor(base*.75))
  reductions[group]=math.min(reductions[group] or groupMax[group],cap)
 end
 for group,max in pairs(groupMax) do
  if reductions[group] then
   stressCaps[group]=reductions[group];stressLast[group]=now;stressProbe[group]=now
  elseif stressCaps[group] and now-(stressLast[group] or now)>=60 and now-(stressProbe[group] or now)>=1 then
   stressCaps[group]=math.min(max,stressCaps[group]+1);stressProbe[group]=now
   if stressCaps[group]>=max then stressCaps[group]=nil end
  end
 end
 snapshot.stressCaps={lift=stressCaps.lift,main=stressCaps.main,side=stressCaps.side}
end
local function apply(out,refresh,lease,experiment)
 local jobs,errors={},{};local stale=false
 for _,n in ipairs(names) do
  local motor=n;local target=out[motor]
  if target~=nil and (refresh or rewrite[motor] or E.cmd[motor]~=target) then
   jobs[#jobs+1]=function()
    local prior=E.cmd[motor]
    revisions[motor]=(revisions[motor] or 0)+1;writing[motor]=true
    local result=Gateway.motor(motor,target,lease,experiment)
    local ok,err=result.ok,result.error;writing[motor]=nil
    if result.stale then stale=true end
    if result.stale and not result.attempted then
     Rec.record('motors',{motor=motor,requested=target,prior=prior,commanded=E.cmd[motor],revision=revisions[motor],stale=true,attempted=false,error=err},true)
     return
    end
    if ok then E.cmd[motor]=target end
    changedAt[motor]=result.finished or os.clock();rewrite[motor]=nil
    if not ok or math.abs(target)<=5 then driveSince[motor]=nil;zeroSince[motor]=nil
    elseif not prior or math.abs(prior)<=5 or prior*target<0 then driveSince[motor]=changedAt[motor];zeroSince[motor]=nil end
    if not ok or math.abs(target)<C.bearingDemandMin then bearingSince[motor]=nil
    elseif not prior or math.abs(prior)<C.bearingDemandMin or prior*target<0 then bearingSince[motor]=changedAt[motor] end
    if not ok then E.cmd[motor]=nil;errors[#errors+1]=motor..': '..tostring(err) end
    Rec.record('motors',{motor=motor,requested=target,prior=prior,commanded=E.cmd[motor],revision=revisions[motor],started=result.started,finished=changedAt[motor],ok=ok,attempted=result.attempted,stale=result.stale,error=not ok and tostring(err) or nil},result.stale or not ok)
   end
  end
 end
 parallelJobs(jobs)
 return #errors==0,table.concat(errors,'; '),stale
end
function E.stopDrive()
 E.controller.main,E.controller.side,E.controller.yaw,E.controller.limit,E.controller.stable=0,0,0,0,0
 E.controller.appliedMain=0
 return apply({M1=0,M2=0,T1=0},true)
end
function E.sample() return S.sample() end
-- Poll target AND network state. RSC getSpeed is network RPM, not actual propeller RPM.
-- Never equate it with the requested shaft target. Optional bearing mapping logs actual rotation/thrust.
function E.pollHealth()
 local snapshot={time=os.clock(),motors={},degraded=false,blockDrive=false,gyroFault=false,issues={}}
 local jobs={}
 for _,n in ipairs(names) do
  local motor=n
  jobs[#jobs+1]=function()
   local m={};snapshot.motors[motor]=m
   local expected,revision=E.cmd[motor],revisions[motor]
   local started=os.clock();m.started=started;local inFlight=writing[motor]
   local ok,err=pcall(function()
    -- Revision capture and health policy stay here; raw reads belong to HAL.
    H.motor(motor,m)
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
    local now=os.clock();local stable=expected~=nil and not inFlight and not writing[motor] and revision==revisions[motor]
     and changedAt[motor] and started-changedAt[motor]>=C.motorSettle
    if stable and math.abs(m.target-expected)>C.motorTolerance then
     local d=discrepancies[motor]
     if not d or d.revision~=revision then d={revision=revision,since=now,count=0};discrepancies[motor]=d end
     d.count=d.count+1
     if d.count>=C.motorMismatchPolls and now-d.since>=C.motorMismatchDwell then
      rewrite[motor]=true;discrepancies[motor]=nil;error('persistent target control failure (expected '..expected..', got '..m.target..')')
     end
    else discrepancies[motor]=nil end
    if not A.finite(m.speed) or type(m.overstress)~='boolean' or type(m.hasSource)~='boolean' then snapshot.degraded=true end
    -- Never infer propeller RPM from RSC network speed. An idle/transitioning motor may have no source.
    local current=E.cmd[motor]
    if current and math.abs(current)>5 and driveSince[motor] and driveSince[motor]<=started and (m.hasSource==false or (A.finite(m.speed) and math.abs(m.speed)<0.1)) then
     zeroSince[motor]=zeroSince[motor] or now
     if now-zeroSince[motor]>=C.driveLossDwell then error('no kinetic drive') end
    else zeroSince[motor]=nil end
    local bearing=C.bearings[motor]
    if bearing then
     H.motorBearing(bearing,m)
    end
   end)
   m.finished=os.clock()
   if not ok then
    m.error=tostring(err);snapshot.issues[#snapshot.issues+1]=motor..': '..m.error
    snapshot.blockDrive=true;if motor:sub(1,1)=='S' then snapshot.gyroFault=true end
   end
  end
 end
 parallelJobs(jobs)
 snapshot.time=os.clock()
 derate(snapshot,snapshot.time)
 local transient=#snapshot.issues>0
 for _,m in pairs(snapshot.motors) do if m.error and not m.transientOverstress then transient=false end end
 snapshot.transientOverstress=transient
 E.health=snapshot;return snapshot
end
function E.healthForFlight(now,g)
 local h=E.health
 local stale=not h.time or now-h.time>C.healthTimeout
 local gas=E.gas
 local bearing=E.bearingState
 local bearingLimited=bearing and now-bearing.time<C.bearingMaxAge and bearing.limited
 local gasStale=not gas.time or now-gas.time>math.max(4,C.gasInterval*4)
 return {degraded=h.degraded or bearingLimited or (g and (gas.degraded or gasStale or not gas.ready)) or false,
  blockDrive=h.blockDrive or stale or (g and not g.noTranslate and (gas.fault or gasStale)) or false,
  gyroFault=h.gyroFault or stale,transientOverstress=h.transientOverstress and not stale or false,stressCaps=h.stressCaps}
end
function E.update(s,g,lease)
 local h=E.healthForFlight(s.time,g)
 if not s.pressure then h.degraded=true end
 local out,diag=F.step(E.controller,s,g,h)
 -- Derate normal outputs symmetrically to preserve the intended pitch,
 -- roll and differential yaw ratios. Direct test commands are deliberately
 -- unmodified; their overload interrupts the pulse in Core.
 local caps=h.stressCaps or {};local groups={lift={},main={},side={}}
 for n,v in pairs(out) do
  if not (diag.testOverride and diag.testOverride[n]~=nil) then
   local list=groups[stressGroup(n)];list[#list+1]=n
  end
 end
 for group,list in pairs(groups) do
  local cap=caps[group]
  if cap then
   local peak=0;for _,n in ipairs(list)do peak=math.max(peak,math.abs(out[n]))end
   if peak>cap then for _,n in ipairs(list)do out[n]=A.round(out[n]*cap/peak)end end
  end
 end
 diag.stressCaps=caps;diag.stressLimited=true
 if not caps.lift and not caps.main and not caps.side then diag.stressLimited=false end
 if caps.main then
  E.controller.appliedMain=(out.M1+out.M2)/2;E.controller.main=E.controller.appliedMain
  E.controller.yaw=(out.M1-out.M2)/2;diag.appliedMain=E.controller.appliedMain
 end
 if caps.side then E.controller.side=out.T1 end
 -- On a motor/health fault continue best effort roll/pitch; don't keep stale translation.
 Rec.record('control',{time=s.time,dt=s.dt,goal=g,diagnostics=diag,requested=out,health=h})
 local ok,err,stale=apply(out,false,lease,diag.testOverride and diag.testActuation or nil)
 Rec.record('motors',{cycle=true,time=s.time,requested=out,commanded=E.cmd,stale=stale})
 if stale then
  -- A yielding write cannot be cancelled. Correct the propulsion motors at
  -- the first opportunity; leave lift motors for the next fresh control cycle.
  local stopped,stopError=E.stopDrive();E.lastMotorOK=false
  Rec.event('actuator.generation_correction',{ok=stopped,error=stopError})
  if not stopped then return false,stopError,h,true end
  return ok,err,h,true
 end
 E.diag=diag;E.collective=diag.collective;E.goal=g;E.lastMotorOK=ok and not h.gyroFault
 if not ok then E.stopDrive() end
 return ok,err,h,false
end
-- Separate slow hardware sampling, one reading per known chamber for volume accounting.
local pendingGas={}
function E.pollBearings()
 local started=os.clock();local rows=H.bearingRows()
 local now=os.clock();local stalled,missing={},{}
 for _,motor in ipairs(names) do
  for _,suffix in ipairs(C.bearingGroups[motor] or {}) do
   local bn='ship_propeller_bearing_'..suffix;local r=rows[bn];local active=bearingSince[motor]
   if not r or not A.finite(r.rotation) then missing[#missing+1]=bn;stallSince[bn]=nil
   elseif active and active<=started-C.bearingGrace and math.abs(r.rotation)<C.bearingStopDegPerTick then
    local prior=stallSince[bn]
    if not prior or prior.active~=active then prior={active=active,since=now};stallSince[bn]=prior end
    if now-prior.since>=C.bearingStallDwell then stalled[#stalled+1]=motor..'/'..suffix end
   else stallSince[bn]=nil end
  end
 end
 E.bearingState={time=now,rows=rows,stalled=stalled,missing=missing,limited=#stalled>0}
 return E.bearingState
end
function E.setGas(g,s,stillValid,refresh)
 local list=H.burnerNames();local state={time=os.clock(),count=#list,targetsAt500=0,knownFill=0,filled=0,tracking=0,rows={},zones={},degraded=false,ready=false,fault=false,issues={}}
 local jobs={}
 local function issue(n,msg) state.fault=true;state.issues[#state.issues+1]=n..': '..msg end
 if #list~=C.burnerCount then issue('Burners',#list..'/'..C.burnerCount..' connected') end
 for _,key in ipairs(Z.order) do state.zones[key]={commanded=0,count=0,capacity=Z.zones[key].capacity} end
 for _,n in ipairs(list) do
  local bn=n;jobs[#jobs+1]=function()
   local row={name=bn,started=os.clock()};state.rows[bn]=row
   local ok,err=pcall(function()
    local key=assert(Z.lookup[bn],'unexpected burner name');row.zone=key
    H.burner(bn,row,function(target)
     assert(A.finite(target) and target>=0 and target<=C.gasMax,'invalid target')
     local pending=pendingGas[bn]
     if pending then
      row.expected=pending.target
      if target==pending.target then pendingGas[bn]=nil
      else
       pending.misses=pending.misses+1;row.mismatch=pending.misses
       if pending.misses>=3 then issue(bn,'target readback mismatch: expected '..pending.target..', got '..target);pendingGas[bn]=nil end
      end
     end
    end)
    assert(row.capacity==Z.zones[key].capacity,'balloon capacity differs from survey')
    assert(row.attached~=false,'no balloon');assert(row.active~=false or row.target==0,'inactive burner')
    assert(not A.finite(row.signal) or row.signal>0,'no redstone signal')
    if row.signal~=15 or type(row.attached)~='boolean' or type(row.active)~='boolean' or not A.finite(row.volume) or not A.finite(row.volumeTarget) then state.degraded=true end
   end)
   row.finished=os.clock();if not ok then row.error=tostring(err);issue(bn,row.error) end
  end
 end
 parallelJobs(jobs)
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
 local now=os.clock();local dt=A.clamp(now-(E.lastGasTime or (now-C.gasInterval)),0.05,3);E.lastGasTime=now
 if refresh then g,s=refresh() end
 if g and s and g.y and not state.fault and (not stillValid or stillValid()) then
  local input=Replay.gas(state,s,g,E.diag,E.gasPlan,dt,now)
  local targets,plan=Z.plan(state,s,g,E.diag,E.gasPlan,dt);E.gasPlan=plan
  input.targets=targets;state.replay=input
  if targets then
   jobs={}
   for _,row in pairs(state.rows) do local r=row;jobs[#jobs+1]=function()
    local ok,err=pcall(function()
     local target=plan.testActuation and targets[r.name] or A.round(A.slew(r.target,targets[r.name],math.max(8,35*dt),1))
     -- Survey 163df9c: all 42 burners read back 5 after a successful
     -- write of 0. Request the observed hardware minimum, not an
     -- impossible setpoint. Exact readback validation remains active.
     target=math.max(5,target)
     local lease=stillValid and function()return stillValid(target>r.target)end or nil
     if lease and not lease() then return end
     if target~=r.target and not pendingGas[r.name] then
      r.requested=targets[r.name];r.attempted=target
      local result=Gateway.burner(r.name,target,lease)
      r.writeStarted=result.started;r.writeFinished=result.finished;r.writeOK=result.ok;r.writeStale=result.stale;r.writeAttempted=result.attempted
      if result.stale then Rec.event('actuator.burner_superseded',{burner=r.name,attempted=result.attempted,ok=result.ok,target=target,previous=r.target}) end
      if result.ok then
       pendingGas[r.name]={target=target,misses=0};r.expected=target;r.changed=true
       -- The next gas cycle re-reads the real target before computing new work.
      elseif not result.stale or result.attempted then error(result.error or 'burner write failed') end
     end
    end)
    if not ok then r.error=tostring(err);issue(r.name,r.error) end
   end end
   parallelJobs(jobs)
  end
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
 state.time=os.clock();E.gas=state;E.gasMin,E.gasMax,E.burnersAt500=state.min,state.max,state.targetsAt500
 E.cruiseReady=state.full==true
 return state
end
return E
