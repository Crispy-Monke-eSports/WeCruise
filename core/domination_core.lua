-- Only Core writes propulsion and burner targets.
local B=require('domination_bus')
local E=require('domination_engine')
local M=require('domination_mission')
local R=require('domination_radar')
local S=require('domination_sensors')
local C=require('domination_config')
local X=require('domination_blackbox')
local V=require('domination_vertical');local P=require('domination_performance')
local Rec=require('domination_recorder');local A=require('domination_math')
local Z=require('domination_balloons')
local function startRecording(m,resume)
 Rec.begin(m.flightId,m.dest,C,{motors=C.motors,motorPrefix=C.motorPrefix,radars=R.layout,radarOrigin=R.origin,hull=R.hullBounds,sweepBounds=R.bounds,burnerZones=Z.zones,bearingGroups=C.bearingGroups},resume)
end
local brakeState={}
local bootReady=false
assert(type(C.seaLevelY)=='number' and type(C.seaHullOffset)=='number' and C.seaHullOffset>=0 and C.seaClearance>=1 and C.seaBrakeDelay>=0 and C.descentBrake>0 and V.floorY()<=C.cruiseY and V.floorY()<=C.guardY,'Invalid sea-level safety configuration')
assert(C.sensorRecoveryStable>0 and C.sensorRecoveryTimeout>C.sensorRecoveryStable,'Invalid sensor recovery timers')
local args={...}
local captain=tonumber(args[1])
assert(captain and captain>=0 and captain==math.floor(captain),'Usage: domination_core CAPTAIN_ID')
assert(captain~=os.getComputerID(),'Captain ID must differ from Core ID')

local saved,restored,loadError=X.load()
local mission=restored or M.new()
local bootResume=restored and restored.dest~=nil or false
-- A restored route is mission information, never a new movement authorization.
local awaitingResume=bootResume
if bootResume then startRecording(mission,true) end
-- Audio preference is independent of flight authorization and sensor health.
local announcementsEnabled=not saved or saved.announcementsEnabled
local audioRevision=0
local sessionStartedUtc=os.epoch and os.epoch('utc') or nil
local audioBoot=tostring(os.getComputerID())..'-'..tostring(sessionStartedUtc or os.clock())
local commandSequence,statusSequence=0,0
local audioSkipFlightId,audioSkipEvents=mission.flightId,{}
for i,e in ipairs(mission.announcements or {}) do audioSkipEvents[i]=e end
local recovery=nil
local function audioStatus(st)
 statusSequence=statusSequence+1
 st.commandVersion=3;st.coreSession=audioBoot;st.sessionStartedUtc=sessionStartedUtc;st.statusSequence=statusSequence;st.commandSequence=commandSequence
 st.recorder=Rec.status()
 st.announcementsEnabled=announcementsEnabled
 st.audioRevision=audioRevision
 st.audioBoot=audioBoot
 st.audioSkipFlightId=audioSkipFlightId
 st.audioSkipEvents=audioSkipEvents
 st.audioSilent=recovery~=nil or bootResume or mission.returning==true
 st.returning=mission.returning==true and not awaitingResume
 return st
end
local sample,link,radar,goal,goalTime
local radarSampleTime,radarGeneration
local restoreHold=restored and not restored.dest and restored.hold~=nil
local generation=0
local faultLatched=loadError~=nil or mission.phase=='FAULT'
local faultReason=loadError and ('Blackbox unreadable: '..loadError) or (saved and saved.faultReason)
if loadError then mission.phase='FAULT';mission.message=faultReason end
if bootResume then recovery={started=os.clock(),reason='Restoring saved flight'} end
local sensorStats={interruptions=0,recoveries=0,timeouts=0,totalSeconds=0,lastSeconds=0}
local function poseFresh(s) return s and os.clock()-s.time<C.sensorTimeout end
local issues={}
local replies,history={},{}
local received,rawCount,netCount,rejected=0,0,0,0

-- Checkpoint remains independent from the asynchronous Flight Recorder.
local checkpointKey=saved and X.key(saved) or nil
local checkpointError=loadError
local function checkpoint()
 if checkpointError then return false,checkpointError end
 local d=X.snapshot(mission,announcementsEnabled,recovery~=nil or bootResume,faultReason,os.clock())
 if sample then d.lastPose={x=sample.x,y=sample.y,z=sample.z,heading=sample.heading} end
 if recovery then d.recoveryReason=recovery.reason end
 local k=X.key(d)
 if k==checkpointKey then return true end
 local ok,why=X.save(d)
 if ok then checkpointKey=k;return true end
 checkpointError=why or 'Blackbox write failed'
 return false,checkpointError
end

local function report(component,why)
 if issues[component]~=why then
  issues[component]=why
 end
end

-- All propulsion commands are written from a single loop. Slow I/O is isolated.
local function clearGoal()
 generation=generation+1;goal,goalTime=nil,nil
end
local function fault(reason)
 if not faultLatched then
  Rec.event('safety.fault',{reason=reason,generation=generation});Rec.finish('FAULT')
  faultLatched=true;faultReason=reason;clearGoal();E.controller.holdHeading=sample and sample.heading or nil;M.hold(mission,poseFresh(sample) and sample or nil,reason);mission.phase='FAULT';bootResume=false;awaitingResume=false;checkpoint()
 end
end
local function persist()
 local ok,why=checkpoint()
 if not ok then
  if faultLatched then faultReason='Blackbox unavailable: '..tostring(why);mission.message=faultReason else fault('Blackbox unavailable: '..tostring(why)) end;return false
 end
 return true
end
-- Initialize a new checkpoint before accepting orders; do not overwrite unreadable files.
if not loadError then persist() end
local function hardwareReason(prefix)
 local h=E.health.issues or {};local g=E.gas.issues or {}
 local a=h[1];local b=g[1]
 return prefix..(a and (': '..a) or '')..(b and ((a and '; ' or ': ')..b) or '')
end
-- Recovery is an overlay: preserve route, flight ID and announcement history until a real fault.
local function resetDwell()
 mission.departSettled=nil;mission.alignSince=nil;mission.arrivalAlignSince=nil
 mission.plateauSince=nil;mission.reserveSince=nil;mission.reserveReady=nil;mission.avoid=nil
 mission.arrivalAligned=false;mission.dwell=nil;mission.holdY=nil
end
local function sensorBad(reason,now)
 if not recovery then
  Rec.event('safety.recovery_started',{reason=reason,time=now})
  recovery={started=now,reason=reason}
  sensorStats.interruptions=sensorStats.interruptions+1
  clearGoal();resetDwell();E.controller.desiredV=0;E.controller.yTrim=0
 end
 recovery.reason=reason;recovery.stableSince=nil;recovery.y=nil;persist()
end
local function recoveryTimeout(now)
 if recovery and not recovery.timedOut and now-recovery.started>=C.sensorRecoveryTimeout then
  recovery.timedOut=true;sensorStats.timeouts=sensorStats.timeouts+1
  sensorStats.lastSeconds=now-recovery.started
  fault('Sensor recovery timeout: '..recovery.reason)
 end
end
local function hardwareReady(now)
 return E.health.time and now-E.health.time<=C.healthTimeout and not E.health.blockDrive and not E.health.gyroFault
  and E.gas.time and now-E.gas.time<=math.max(4,C.gasInterval*4) and not E.gas.fault
end
local function resumeConditions()
 local now=os.clock()
 return not recovery and not faultLatched and not checkpointError and poseFresh(sample) and hardwareReady(now)
  and radar and radar.ready and (radar.kind=='terrain' or radar.kind=='NO RETURN')
  and radarSampleTime and now-radarSampleTime<=1 and radarGeneration==generation
end
local function recoveryGood(s)
 local now=os.clock();recoveryTimeout(now)
 if not s.hasPoseInterval then return end -- first pose only establishes a new derivative reference
 recovery.stableSince=recovery.stableSince or s.time
 recovery.y=recovery.y or s.y
 if s.time-recovery.stableSince<C.sensorRecoveryStable then return end
 if mission.dest and not hardwareReady(now) then return end
 local duration=now-recovery.started
 sensorStats.lastSeconds=duration;sensorStats.totalSeconds=sensorStats.totalSeconds+duration
 if not faultLatched and not recovery.timedOut then sensorStats.recoveries=sensorStats.recoveries+1 end
 Rec.event('safety.recovery_ended',{duration=duration});recovery=nil;clearGoal();resetDwell()
 -- A fresh radar and fresh alignment are mandatory before renewed translation/descent.
 if mission.dest and bootResume then
  -- Navigation must first obtain a fresh radar before reconstructing a goal.
  mission.message='Saved flight validated - waiting for fresh radar'
 elseif mission.dest then
  if mission.phase=='ARRIVED' then bootResume=true
  elseif mission.phase=='CRUISE' or mission.phase=='ALT_HOLD' then mission.phase='REALIGN';mission.aligned=false
  elseif mission.phase=='DESCEND' then mission.phase='ALIGN' end
  mission.message='Sensor data restored - revalidating flight'
 elseif mission.phase=='HOLD' or mission.phase=='FAULT' then
  mission.hold={x=s.x,y=s.y,z=s.z,heading=s.heading}
 end
 E.controller.holdHeading=s.heading;E.controller.limit=0;E.controller.stable=0;E.controller.desiredV=0;E.controller.precisionLimit=0
 persist()
end
local function stabilize()
  while true do
  local start=os.clock()
  local ok,s=pcall(E.sample)
  E.sampleWork=os.clock()-start
  if not ok or os.clock()-s.time>C.sensorTimeout or s.discontinuity then
   local reason=not ok and ('Pose lost: '..tostring(s)) or s.discontinuity and string.format('Pose timing discontinuity (%.3fs)',s.rawDt) or 'Stale pose after sensor read'
   S.resetPose();sensorBad(reason,math.min(start,sample and sample.time or start));recoveryTimeout(os.clock());report('Level',reason)
   E.lastMotorOK=false
   local ran,good,why=pcall(E.stopDrive)
   if not ran or not good then fault('Motor stop failed: '..tostring(ran and why or good)) end
  else
   s.radar=radar;s.brakeFactor=brakeState.brakeFactor;s.brakeUnavailable=brakeState.brakeUnavailable
   sample=s
   local pose={};for k,v in pairs(s) do if k~='radar' and k~='physics' and k~='nativePosition' then pose[k]=v end end
   Rec.record('pose',pose)
   if restoreHold then
    -- Unclear/held routes do not seek a stale parked pose across a restart.
    mission.hold={x=s.x,y=s.y,z=s.z,heading=s.heading};restoreHold=false;persist()
   end
   if recovery then recoveryGood(s) end
   local g=goalTime and s.time-goalTime<=C.goalTimeout and goal or nil
   if recovery then
    -- With valid pose, stabilize roll/pitch and hold recovered height with lift props only.
    -- No M1/M2/T1, yaw, navigation, descent, or burner target changes during recovery.
    g={x=s.x,z=s.z,heading=s.heading,y=recovery.y or s.y,vlimit=0.35,climbLimit=0.35,descentLimit=0,noTranslate=true,recovery=true}
   elseif bootResume then g={x=s.x,z=s.z,heading=s.heading,y=s.y,vlimit=0,noTranslate=true,recovery=true}
   elseif mission.dest and not g and C.fixedRadarLayout then
    g={x=s.x,z=s.z,y=s.y,heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=0}
   elseif mission.dest and not g and goalTime then fault('Flight goal stale') end
   if faultLatched and g then g.noTranslate=true end
   -- Latch loss of arrival permission in the fast loop, not just at radar cadence.
   if g and g.arrivalAligned and not V.arrivalSafe(s,g) then
    mission.arrivalAligned=false;mission.arrivalAlignSince=nil;mission.dwell=nil
    mission.phase='ALIGN';mission.message='Arrival alignment lost - descent inhibited'
    if not persist() then g.noTranslate=true;g.recovery=true end
    g.arrivalAligned=false;g.y=math.min(C.guardY,math.max(s.y,s.y+math.max(0,-s.vyWorld)*2));g.climbLimit=0.35;g.descentLimit=0;g.vlimit=0.35
   end
   local motorStart=os.clock();local motorGen=generation
   local ran,good,why,h,stale=pcall(E.update,s,g,function()return motorGen==generation and poseFresh(sample)end)
   E.motorWork=os.clock()-motorStart
   Rec.record('safety',{generation=generation,goal=g,fault=faultReason,recovering=recovery~=nil,health=h,radarTime=radar and radar.time,commandGeneration=motorGen,commandSuperseded=stale})
   Rec.record('timing',{sample=E.sampleWork,motor=E.motorWork,elapsed=os.clock()-start,dt=s.rawDt})
   if not ran or not good then
    report('Level',tostring(ran and why or good));fault('Motor write failed - propulsion stopped: '..tostring(ran and why or good));pcall(E.stopDrive)
   elseif stale then
    report('Level','Motor command superseded - propulsion corrected')
   elseif h.gyroFault then
    report('Level','Gyro health unavailable or failed');if mission.dest and (not recovery or (E.health.time and E.health.gyroFault)) then fault(hardwareReason('Gyro fault - propulsion stopped')) end
   else
    report('Level',nil)
    if not bootReady and not faultLatched and not checkpointError and not recovery and hardwareReady(os.clock()) then
     bootReady=true;if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end
    end
   end
   if ran and good and not stale and h.blockDrive and mission.dest and E.health.time and (E.health.blockDrive or E.gas.fault or (not recovery and E.gas.time and s.time-E.gas.time>math.max(4,C.gasInterval*4))) then fault(hardwareReason('Hardware fault - propulsion stopped'));pcall(E.stopDrive) end
  end
  if recovery and mission.dest and ((E.health.time and (E.health.blockDrive or E.health.gyroFault)) or E.gas.fault) then fault(hardwareReason('Hardware fault during sensor recovery')) end
  -- Main-thread peripheral writes may already have yielded for a tick.
  -- Do not add a second mandatory tick to an iteration that already took one.
  E.loopWork=os.clock()-start
  local remaining=0.05-E.loopWork
  if remaining>0.005 then sleep(remaining) end
 end
end
local lastRecordedPhase
local function navigate()
 while true do
  local s=sample;local gen=generation
  if not recovery and poseFresh(s) then
   local ok,result=pcall(R.sample,s)
   local scan=ok and result or {kind='RADAR ERROR',ready=false}
   Rec.record('radar',{snapshot=scan,poseTime=s.time,generation=gen,discarded=not not recovery or generation~=gen,error=not ok and tostring(result) or nil})
   if not recovery and generation==gen then
    radar=scan;radarSampleTime=s.time;radarGeneration=gen
    local current=sample
    if current and os.clock()-current.time<C.sensorTimeout then
     if radar and radar.kind=='terrain' then
      local low=C.fixedRadarLayout and R.lowest(current)
      if low and radar.surfaceWorldY then radar.surfaceRefY=radar.surfaceWorldY-low end
      radar.clearance=current.y-radar.surfaceRefY
     end
     current.radar=radar
     if bootResume and mission.dest then
      if not resumeConditions() then
       goal,goalTime=nil,nil
      elseif awaitingResume then
       goal,goalTime=nil,nil;mission.message='Saved route held - new captain clearance required'
      else
       local resumed,why=pcall(M.resume,mission,current)
       if not resumed then fault('Blackbox recovery error: '..tostring(why)) else bootResume=false;persist() end
      end
     end
     local passed,g=true,nil
     if not bootResume then
      current.brakeFactor=P.observeBrake(brakeState,current,E.diag);current.brakeUnavailable=brakeState.brakeUnavailable
      passed,g=pcall(M.step,mission,current,E.gas,E.diag,os.clock())
     end
     if not passed then report('Drive',tostring(g));fault('Navigation error: '..tostring(g))
     else
      if persist() then goal,goalTime=g,os.clock() else goal,goalTime=nil,nil end;report('Drive',nil)
      if faultLatched and goal then goal.noTranslate=true end
      Rec.record('navigation',{mission=mission,goal=goal,generation=generation})
      if mission.phase~=lastRecordedPhase then Rec.event('flight.phase_changed',{from=lastRecordedPhase,to=mission.phase,generation=generation,flightId=mission.flightId});lastRecordedPhase=mission.phase end
      if mission.phase=='ALIGN' or mission.phase=='DESCEND' or mission.phase=='ARRIVED' then Rec.record('arrival',{phase=mission.phase,target=mission.dest,arrivalY=mission.arrivalY,blocker=mission.arrivalBlocker,aligned=mission.arrivalAligned,centerClearance=R.centerClearance(current)}) end
      if mission.phase=='ARRIVED' then Rec.finish('ARRIVED') else Rec.cancelFinish() end
     end
    end
   end
  end
  sleep(0.1)
 end
end
local function monitorHealth()
 while true do
  local ok,h=pcall(E.pollHealth)
  if ok then Rec.record('motor_health',h);report('Hardware',#h.issues>0 and table.concat(h.issues,'; ') or h.degraded and 'Kinetic telemetry incomplete - limited cruise' or nil)
  else report('Hardware',tostring(h)) end
  sleep(C.healthInterval)
 end
end
local function gasLoop()
 while true do
  local s=sample;local gen=generation
  if s or recovery then
   local g=not recovery and not bootResume and poseFresh(s) and not E.health.gyroFault and not E.health.blockDrive and goalTime and os.clock()-goalTime<C.goalTimeout and goal or nil
   local descentAuthorized=g and g.arrivalAligned
   local ok,gas=pcall(E.setGas,g,s,function() return not recovery and not bootResume and not E.health.gyroFault and not E.health.blockDrive and gen==generation and sample and os.clock()-sample.time<C.sensorTimeout and goalTime and os.clock()-goalTime<C.goalTimeout and (not descentAuthorized or (goal and goal.arrivalAligned and V.arrivalSafe(sample,g))) end)
   if not ok then report('Gas',tostring(gas));E.gas.fault=true
   else Rec.record('balloons',{zones=gas.zones,plan=E.gasPlan,time=gas.time,volume=gas.volume,issues=gas.issues});Rec.record('burners',{rows=gas.rows,time=gas.time});report('Gas',#gas.issues>0 and table.concat(gas.issues,'; ') or gas.degraded and 'Balloon telemetry incomplete - limited cruise' or nil) end
  end
  sleep(C.gasInterval)
 end
end

local function receive()
 while true do
  local ev,a,b,c,d=os.pullEvent()
  local id,p,transport=B.decode(ev,a,b,c,d)
  if transport and type(p)=='table' and p.kind=='command' and p.system=='LZ01_DOMINATION' then
   if transport=='RAW' then rawCount=rawCount+1 else netCount=netCount+1 end
   if id==captain and B.valid(p,'command') and type(p.body.id)=='string' and #p.body.id<=100 then
    local cmd=p.body
    local function reject(reason) return {id=cmd.id,ok=false,message=reason,state='REJECTED',commandVersion=3,coreSession=audioBoot,sequence=cmd.sequence} end
    local reply=replies[cmd.id]
    local valid,reason=B.validCommand(cmd,audioBoot)
    if not valid then reply=reject(reason)
    elseif reply and reply.sequence~=cmd.sequence then reply=reject('Request ID already used')
    elseif not reply and cmd.sequence<=commandSequence then reply=reject('Stale command sequence')
    elseif not reply and sessionStartedUtc and (not A.finite(cmd.issuedAt) or math.abs(os.epoch('utc')-cmd.issuedAt)>B.commandFreshness) then reply=reject('Expired command')
    elseif not reply then
     commandSequence=cmd.sequence
     received=received+1
     local ok,msg
     if cmd.command=='ping' then ok,msg=true,'Core online | '..mission.phase
     elseif cmd.command=='set_announcements' then
      if type(cmd.data)~='table' or type(cmd.data.enabled)~='boolean' then ok,msg=false,'Expected boolean enabled'
      else
       local enabled=cmd.data.enabled
       if enabled~=announcementsEnabled then
        announcementsEnabled=enabled;audioRevision=audioRevision+1
        -- Snapshot history at the toggle so missed muted packets cannot cause replay.
        audioSkipFlightId=mission.flightId;audioSkipEvents={}
        for i,name in ipairs(mission.announcements or {}) do audioSkipEvents[i]=name end
       end
       ok,msg=true,announcementsEnabled and 'Passagerarutrop PÅ' or 'Passagerarutrop AV'
      end
     elseif cmd.command=='stop' or cmd.command=='hold' then
      -- HOLD always revokes current authority, even when persistence is broken.
      bootResume=false;awaitingResume=false;clearGoal();if not recovery and not checkpointError then faultLatched=false;faultReason=nil end
      E.controller.holdHeading=sample and sample.heading or nil;M.hold(mission,poseFresh(sample) and sample or nil,'Captain hold - braking and holding')
      if faultLatched then mission.phase='FAULT';mission.message=faultReason end;ok,msg=true,'Flight cancelled; stabilization remains active'
     elseif checkpointError then ok,msg=false,'Blackbox unavailable; repair file and restart'
     elseif cmd.command=='resume' then
      if not awaitingResume or not bootResume or not mission.dest or type(cmd.data)~='table' or cmd.data.planId~=mission.flightId then ok,msg=false,'No matching saved flight awaiting clearance'
      elseif not resumeConditions() then ok,msg=false,'Resume blocked: fresh pose, radar and hardware required'
      else
       local resumed,why=pcall(M.resume,mission,sample)
       if not resumed then fault('Blackbox recovery error: '..tostring(why));ok,msg=false,'Resume failed'
       else awaitingResume=false;bootResume=false;clearGoal();E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;ok,msg=true,'Saved flight cleared to resume' end
      end
     elseif cmd.command~='go' and cmd.command~='plan' and cmd.command~='depart' then ok,msg=false,'Unknown command'
     elseif recovery or bootResume then ok,msg=false,'Sensor recovery active; wait for stable pose'
     elseif not poseFresh(sample) then ok,msg=false,'Waiting for ship pose'
     elseif cmd.command=='go' or cmd.command=='plan' then
      ok,msg=M.plan(mission,cmd.data,sample,cmd.id)
      if ok then clearGoal();E.controller.holdHeading=sample.heading end
     elseif type(cmd.data)~='table' or not mission.pending or cmd.data.planId~=mission.flightId then ok,msg=false,'No matching pending flight plan'
     elseif E.health.blockDrive or not E.health.time or os.clock()-E.health.time>C.healthTimeout then ok,msg=false,'Motor health not ready'
     elseif E.gas.fault or not E.gas.time or os.clock()-E.gas.time>math.max(4,C.gasInterval*4) then ok,msg=false,'Burner health not ready'
     else
      ok,msg=M.clearance(mission,cmd.data.planId,sample)
      if ok then clearGoal();faultLatched=false;faultReason=nil;E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;E.controller.precision=false;E.controller.precisionLimit=0;E.controller.episode=nil;E.controller.stressTime=0 end
     end
     if ok and cmd.command~='ping' and not persist() then
      if cmd.command=='hold' or cmd.command=='stop' then msg='HOLD applied in RAM; checkpoint unavailable; restart requires fresh clearance'
      else ok,msg=false,'Blackbox write failed; flight inhibited' end
     end
     if ok and cmd.command=='depart' then startRecording(mission,false) end
     Rec.event('operator.command',{id=cmd.id,command=cmd.command,data=cmd.data,ok=ok,message=msg})
     if ok and (cmd.command=='hold' or cmd.command=='stop') then Rec.finish('HOLD') end
     reply={id=cmd.id,ok=ok,message=msg or 'Flight accepted',state=ok and 'COMMITTED' or 'REJECTED',commandVersion=3,coreSession=audioBoot,sequence=cmd.sequence}
     replies[cmd.id]=reply
     history[#history+1]=cmd.id
     if #history>32 then replies[table.remove(history,1)]=nil end
    end
    pcall(B.send,captain,'ack',reply)
   else rejected=rejected+1 end
  end
 end
end

local function status()
 local s=sample
 if not s then
  if not recovery and not faultLatched then return end
  return audioStatus({version='1.6.1',phase=faultLatched and 'FAULT' or 'SENSOR_RECOVERY',message=faultReason or (recovery and recovery.reason),faultReason=faultReason,
   recovering=recovery~=nil,sensorReason=recovery and recovery.reason,sensorElapsed=recovery and os.clock()-recovery.started,sensorStable=0,sensorStableRequired=C.sensorRecoveryStable,
   sensorStats=sensorStats,poseValid=false,coreId=os.getComputerID(),captainId=captain,leveling=false,radarKind='NO RADAR',radarReady=false,armed=false,motors=E.cmd})
 end
 local st=M.status(mission,s,radar)
 st.x,st.y,st.z=s.x,s.y,s.z
 st.heading,st.speed,st.vy=s.heading,s.speed,s.vyWorld
 st.pitch,st.roll,st.tilt=s.pitch,s.roll,s.tilt
 st.leveling=E.lastMotorOK==true and not issues.Level and os.clock()-s.time<C.sensorTimeout
 st.version='1.6.1';st.yawRate,st.pitchRate,st.rollRate=s.yawRate,s.pitchRate,s.rollRate
 st.pressure,st.angularSource,st.linearSource=s.pressure,s.angularSource,s.linearSource
 st.driveLimit=E.diag and E.diag.limit;st.learnedCap=E.diag and E.diag.learnedCap;st.gyroUse=E.diag and E.diag.utilization
 st.gyroSaturated=E.diag and E.diag.saturated;st.burnersFilled=E.gas.filled;st.burnersFillKnown=E.gas.knownFill
 st.gasFull=E.gas.full;st.burnerCount=E.gas.count;st.gasVolume=E.gas.volume;st.gasZones=E.gas.zones;st.faultLatched=faultLatched;st.regHz=s.rawDt>0 and 1/s.rawDt or 0
 st.collective,st.motors=E.collective,E.cmd
 st.reverseActive=E.diag and E.diag.reverseActive
 st.gasMin,st.gasMax=E.gasMin,E.gasMax
 st.burnersAt500=E.burnersAt500
 st.armed=mission.dest~=nil
 st.operator,st.group,st.ship=B.operator,B.group,B.ship
 st.captainId,st.coreId=captain,os.getComputerID()
 st.linkRx,st.linkRaw,st.linkRednet,st.linkRejected=received,rawCount,netCount,rejected
 st.issue=issues.Level or issues.Hardware or issues.Drive or issues.Gas or issues.Bearings or issues.Pressure or issues.Physics
 st.radarGroups=radar and radar.groups;st.radarObstacles=radar and radar.obstacles
 st.centerClearance=R.centerClearance(s);st.arrivalBlocker=mission.arrivalBlocker;st.downReadings=radar and radar.downReadings
 local p=P.physics(s);st.mass=p and p.mass;st.centerOfMass=p and p.center;st.inertia=p and p.inertia
 st.brakeAccel=P.brake(s);st.brakeUnavailable=s.brakeUnavailable;st.reserveReady=mission.reserveReady;st.safetyStatus=s.brakeUnavailable and 'BRAKE_UNAVAILABLE' or st.safetyStatus or E.diag and E.diag.radarHold and 'RADAR_HOLD'
 st.reserveReason=mission.reserveReason;st.reserveSeconds=mission.reserveSeconds;st.departBlocker=mission.departBlocker
 st.faultReason=faultReason
 st.sensorStats={interruptions=sensorStats.interruptions,recoveries=sensorStats.recoveries,timeouts=sensorStats.timeouts,totalSeconds=sensorStats.totalSeconds,lastSeconds=sensorStats.lastSeconds}
 st.recovering=recovery~=nil
 st.poseAge=math.max(0,os.clock()-s.time);st.poseValid=poseFresh(s) and (not recovery or recovery.stableSince~=nil)
 if recovery then
  st.sensorReason=recovery.reason;st.sensorElapsed=os.clock()-recovery.started
  st.sensorStable=recovery.stableSince and math.max(0,os.clock()-recovery.stableSince) or 0
  st.sensorStableRequired=C.sensorRecoveryStable
  st.resumePhase=mission.phase;st.arrivalAligned=false;st.etaSeconds=nil;st.radarReady=false
  if not faultLatched then st.phase='SENSOR_RECOVERY';st.message=recovery.reason end
 end
 st.resumePending=awaitingResume;st.resumeReady=awaitingResume and not not resumeConditions();st.movementAuthorized=mission.dest~=nil and not awaitingResume and not faultLatched
 if bootResume and not recovery and not faultLatched then
  if awaitingResume then st.phase='HOLD';st.recovering=false;st.resumePhase=mission.phase;st.arrivalAligned=false;st.etaSeconds=nil
   st.message=st.resumeReady and 'Saved route held - new captain clearance required' or 'Saved route held - waiting for fresh sensors and hardware'
  else st.phase='SENSOR_RECOVERY';st.recovering=true;st.message='Restoring saved flight - waiting for radar';st.sensorReason=st.message end
 end
 return audioStatus(st)
end

local function display()
 while true do
  if not link then
   local ok,res=pcall(B.open)
   if ok then link=res end
   report('Link',not ok and tostring(res) or nil)
  end
  local st=status()
  term.clear()
  term.setCursorPos(1,1)
  print(B.ship..' | CORE v1.6.1')
  print('Captain #'..captain..' | '..(link or 'No modem'))
  print((st and st.phase or mission.phase)..' | '..(st and (st.faultReason or st.message) or mission.message))
  if mission.returning then print(C.fixedRadarLayout and 'Revalidating parked arrival - audio silent' or 'Returning to saved arrival - audio silent') end
  if recovery then print(string.format('Sensor: %.1fs / stable %.1fs',os.clock()-recovery.started,recovery.stableSince and os.clock()-recovery.stableSince or 0)) end
  if st then
   if link then
    local ok,why=pcall(B.broadcast,'status',st)
    if not ok then link=nil;report('Link',tostring(why)) end
   end
   if sample then
   print(string.format('Pitch %.2f  Roll %.2f  |  %s',st.pitch,st.roll,st.leveling and 'Level control on' or 'Level data delayed'))
   local motors=st.motors
   print(string.format('S1/S2/S3/S4: %s/%s/%s/%s',B.num(motors.S1,'%.0f'),B.num(motors.S2,'%.0f'),B.num(motors.S3,'%.0f'),B.num(motors.S4,'%.0f')))
   print(string.format('M1/M2: %s/%s RPM',B.num(motors.M1,'%.0f'),B.num(motors.M2,'%.0f'))..(st.reverseActive and ' | REVERSE' or ''))
   print(string.format('XYZ %.1f %.1f %.1f',st.x,st.y,st.z))
   print('Radar: '..st.radarKind..' | AGL '..B.num(st.groundClearance,'%.2f'))
   print('Burner targets (m3): '..B.num(st.gasMin,'%.0f')..' / '..B.num(st.gasMax,'%.0f'))
   print('Burners '..B.num(st.burnerCount,'%.0f')..'/'..C.burnerCount..' | Gas '..B.num(st.gasVolume,'%.0f')..'/13500')
   local z=st.gasZones or {};local fore,ma,mb,aft=z.FORE or {},z.MID_A or {},z.MID_B or {},z.AFT or {}
   print('F/MA/MB/A: '..B.num(fore.volume,'%.0f')..'/'..B.num(ma.volume,'%.0f')..'/'..B.num(mb.volume,'%.0f')..'/'..B.num(aft.volume,'%.0f'))
   print('Drive cap '..B.num(st.driveLimit,'%.0f')..' | Gyro '..B.num(st.gyroUse and st.gyroUse*100,'%.0f')..'%')
   print('Pressure '..B.num(st.pressure,'%.3f')..' | Loop '..B.num(st.regHz,'%.1f')..' Hz')
   if st.phase=='ALIGN' or st.phase=='DESCEND' or st.phase=='ARRIVED' then
    print('Arrival gate: '..tostring(mission.arrivalBlocker or '--'))
    print('Dist '..B.num(st.distanceRemaining,'%.2f')..' | HE '..B.num(mission.arrivalHeading and math.abs(A.angle(mission.arrivalHeading,st.heading)),'%.2f')..' | VY '..B.num(st.vy,'%.2f'))
    print('Center '..B.num(st.centerClearance,'%.2f')..' | Down0 '..B.num(radar and radar.down0Distance,'%.2f')..' | Limit '..tostring(radar and radar.limitingRadar or '--'))
    local ds=st.downReadings or {};local raw={};for i=0,5 do local v=ds['down_'..i];raw[#raw+1]=B.num(v and v.raw,'%.1f') end
    print('Down raw 0-5: '..table.concat(raw,'/'))
   end
   if st.phase=='DEPART' then
    print('Target Y '..B.num(st.departureY,'%.1f')..' | VY '..B.num(st.vy,'%.2f')..' | S '..B.num(st.collective,'%.1f'))
    print('Reserve '..tostring(st.reserveReason or '--')..' '..B.num(st.reserveSeconds,'%.1f')..'/'..C.liftReserveDwell..'s')
    print('Depart gate: '..tostring(st.departBlocker or '--'))
   end
   if checkpointError then print('BLACKBOX: '..tostring(checkpointError)) end
   end
  end
  for _,key in ipairs({'Level','Hardware','Drive','Gas','Bearings','Pressure','Physics','Link'}) do
   if issues[key] then print(key..': '..issues[key]) end
  end
  sleep(0.5)
 end
end

-- A failed modem/UI task must never tear down the leveling coroutine.
local function retry(name,run)
 return function()
  while true do
   local ok,why=pcall(run)
   if not ok then
    if why=='Terminated' then error(why,0) end
    report(name,tostring(why))
   end
   sleep(0.25)
  end
 end
end

local function pressure()
 while true do
  local ok,why=S.pollPressure(sample)
  if ok==true then report('Pressure',nil) elseif ok==false then report('Pressure',why or 'Pressure read failed') end
  if C.fixedRadarLayout then local okPhysics=S.pollPhysics();report('Physics',not okPhysics and 'Mass/inertia unavailable' or nil) end
  Rec.record('physics',{physics=S.physics,pressure=S.pressure,pressureTime=S.pressureTime,brake=brakeState})
  sleep(C.pressureInterval)
 end
end
local function bearings()
 while true do
  local b=E.pollBearings();Rec.record('bearings',b)
  report('Bearings',b.limited and ('Sustained propeller stop - limited cruise: '..table.concat(b.stalled,', ')) or nil)
  sleep(1)
 end
end
local ok,why=pcall(parallel.waitForAny,retry('Health',monitorHealth),retry('Level',stabilize),retry('Navigation',navigate),
 retry('Gas',gasLoop),retry('Receiver',receive),retry('Display',display),retry('Bearings',bearings),retry('Pressure',pressure),retry('Recorder',Rec.run))
pcall(E.stopDrive) -- best effort on normal termination; S motors and gas retain last commands.
if not ok then error(why,0) end
