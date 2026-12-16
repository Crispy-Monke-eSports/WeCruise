-- Only Core writes propulsion and burner targets.
-- Extended implementation notes: docs/core-implementation-notes.md.
local B=require('domination_bus')
local E=require('domination_engine')
local M=require('domination_mission');local Flight=require('domination_flight_manager')
local Estimator=require('domination_estimator');local estimator=Estimator.new(function() return E.brakingEnvelope(os.clock()) end)
local Safety=require('domination_safety');local safety=Safety.new()
local Runtime=require('domination_runtime');local runtime=Runtime.new(os.clock,sleep)
local R=require('domination_radar')
local S=require('domination_sensors')
local C=require('domination_config')
local X=require('domination_blackbox');local Events=require('domination_flight_events');local Replay=require('domination_replay_context');local State=require('domination_state')
local V=require('domination_vertical');local P=require('domination_performance')
local Rec=require('domination_recorder');local A=require('domination_math')
local Test=require('domination_test_flight')
local testJournal=require('domination_test_journal').new(fs,textutils,{reserve=C.recorderStorageReserve})
local Z=require('domination_balloons')
local function recorderHardware()
 return {motors=C.motors,motorPrefix=C.motorPrefix,radars=R.layout,radarDirections=require('domination_geometry').dirs,radarRayOffset=.51,hullProfileId=require('domination_geometry').profileId,hullProfileSourceSha256=require('domination_geometry').profileSourceSha256,rotorProfileId=require('domination_geometry').rotorProfileId,rotorProfile=require('domination_geometry').rotorProfile,radarOrigin=R.origin,hull=R.hullBounds,sweepBounds=R.bounds,burnerZones=Z.zones,bearingGroups=C.bearingGroups}
end
local function startRecording(m)
 local plan=State.copy(m.dest or {});plan.departureMode=m.departureMode or 'wait';if m.testFlight then plan.testFlight=State.copy(m.testFlight) end
 return Rec.startManual(plan,C,recorderHardware(),m.flightId)
end
Rec.configureManualRecovery(C,recorderHardware())
local bootReady=false
runtime:setMode('SELF_TEST')
for _,w in ipairs({{'Health',true,C.healthInterval},{'Level',true,.05},{'Navigation',true,.1},{'Gas',true,C.gasInterval},{'Receiver',false},{'Command',true,.05},{'Reply',false,.05},{'Display',false,.5},{'Bearings',false,1},{'Pressure',false,C.pressureInterval},{'Recorder',false,C.recorderFlushInterval}})do runtime:register(w[1],w[2],w[3])end
assert(type(C.seaLevelY)=='number' and type(C.seaHullOffset)=='number' and C.seaHullOffset>=0 and C.seaClearance>=1 and C.seaBrakeDelay>=0 and C.descentBrake>0 and V.floorY()<=C.cruiseY and V.floorY()<=C.guardY,'Invalid sea-level safety configuration')
assert(C.sensorRecoveryStable>0 and C.sensorRecoveryTimeout>C.sensorRecoveryStable,'Invalid sensor recovery timers')
local saved,restored,loadError=X.load()
local flight=Flight.new(restored,loadError,saved and saved.faultReason)
pcall(testJournal.prime,testJournal,flight:view())
if loadError then runtime:setMode('FAILED') end
local announcementsEnabled=not saved or saved.announcementsEnabled
local audioRevision=0
local sessionStartedUtc=os.epoch('utc')
local audioBoot=tostring(os.getComputerID())..'-'..tostring(sessionStartedUtc)
local gateway=require('domination_communication').new(audioBoot)
local function testSource(m)
 return {sessionId=audioBoot,gitCommit=wecruise_program_commit,utc=os.epoch('utc'),recorderSession=Rec.sessionFor(m.flightId)}
end
flight:setTestEvidenceSink(function(m,s)
 local ok,err=pcall(function()testJournal:capture(m,s,testSource(m))end)
 if not ok then testJournal.error=tostring(err) end
end)
local function journalTest(s,reason)
 local m=flight:view()
 if not m.testFlight then return end
 local ok,err=pcall(function()
  local source=testSource(m)
  testJournal:observe(m,s,source)
  if reason then testJournal:interrupt(m,s,source,reason) end
 end)
 if not ok then testJournal.error=tostring(err) end
end
local _,audioSlot=pcall(function()return settings.get('wecruise.audio_slot_ms')end)
local audioSchedule=Events.newAudioSchedule(Events.loadAudioManifest(),audioSlot)
local statusSequence=0
local orderRevision=0
local orderBusy=false
local audioSkipFlightId=flight:view().flightId
local audioSkipThrough=#Events.audioLedger(flight:view())
local recovery=nil
local sample,link,radar
local resumeAltitude
local function audioStatus(st)
 statusSequence=statusSequence+1
 st.buildId=C.buildId;st.gitCommit=wecruise_program_commit;st.commandVersion=B.commandVersion;st.coreSession=audioBoot;st.sessionStartedUtc=sessionStartedUtc;st.statusSequence=statusSequence;st.statusUtc=os.epoch('utc');st.coreId=os.getComputerID()
 st.manualOverride=flight.manualOverride and flight.manualOverride.manualOverride or nil
 st.manualOverrideAvailable=bootReady and not recovery and not flight.bootResume and not flight.faultLatched and not flight.holdPending and not flight:view().testFlight
 st.orderRevision=orderRevision;st.orderBusy=orderBusy or flight.holdPending==true;st.checkpointSchema=X.version;st.restoredCheckpointSchema=saved and saved.schema
 st.recorder=Rec.status();st.testJournal=testJournal:status();st.safetyDecision=safety:view();st.safetyMode=st.safetyDecision and st.safetyDecision.mode or 'RECOVERY'
 st.systemHealth=runtime:snapshot();st.systemMode=st.systemHealth.systemMode
 st.performance=E.performanceStatus(os.clock(),flight.generation,sample,{phase=st.phase,recovering=st.recovering or st.poseValid==false,
  holdPending=flight.holdPending,faultLatched=flight.faultLatched,reserveReady=st.reserveReady,reserveReason=st.reserveReason})
 st.announcementsEnabled=announcementsEnabled
 st.audioRevision=audioRevision
 st.audioSkipFlightId=audioSkipFlightId
 st.audioSkipThrough=audioSkipThrough
 st.audioSilent=recovery~=nil or flight.bootResume or flight:view().returning==true
 st.announcementSchedule=Events.audioSchedule(audioSchedule,st)
 st.returning=flight:view().returning==true
 st.emergencyStopped=flight.faultLatched;st.resumeAvailable=not flight.faultLatched and flight:view().suspended~=nil;st.interruptedDestination=flight:view().suspended and (flight:view().suspended.destination or flight:view().suspended.pending)
 return st
end
local restoreHold=restored and not restored.dest and restored.hold~=nil
if flight.bootResume then recovery={started=os.clock(),reason='Restoring saved flight'} end
local sensorStats={interruptions=0,recoveries=0,timeouts=0,totalSeconds=0,lastSeconds=0}
local function poseFresh(s) return Estimator.fresh(s,os.clock()) end
local issues={}
local netCount,rejected=0,0

local checkpointKey=saved and X.key(saved) or nil
local checkpointError=loadError
local directPending,checkpointWriting=false,false
local function checkpoint(draft)
 while checkpointWriting do sleep(.05) end
 -- Never overwrite a staged approval with an unrelated checkpoint.
 if directPending and not draft then return true end
 if flight.holdPending and not draft then return true end -- HOLD owns the next durable state.
 if checkpointError then return false,checkpointError end
 local d
 if draft then d=X.snapshot(draft,announcementsEnabled,false,nil,os.clock())
 else d=X.snapshot(flight:view(),announcementsEnabled,recovery~=nil or flight.bootResume,flight.faultReason,os.clock()) end
 if sample then d.lastPose={x=sample.x,y=sample.y,z=sample.z,heading=sample.heading} end
 if recovery then d.recoveryReason=recovery.reason end
 local k=X.key(d)
 if k==checkpointKey then return true end
 checkpointWriting=true
 local called,ok,why,committed=pcall(X.save,d,function()return not flight.holdPending end)
 checkpointWriting=false
 if called and ok then checkpointKey=committed and k or nil;return true end
 checkpointError=(called and why or ok) or 'Blackbox write failed'
 return false,checkpointError
end

local function report(component,why)
 if issues[component]~=why then
  issues[component]=why
 end
end

local function fault(reason)
 if not flight.faultLatched then
  journalTest(sample,reason)
  Rec.event('safety.fault',{reason=reason,generation=flight.generation})
  E.controller.holdHeading=sample and sample.heading or nil;flight:fault(poseFresh(sample) and sample or nil,reason);checkpoint()
 end
end
local function persist()
 local ok,why=checkpoint()
 if not ok then
  if flight.faultLatched then flight:checkpointFailed('Blackbox unavailable: '..tostring(why)) else fault('Blackbox unavailable: '..tostring(why)) end;return false
 end
 return true
end
if not loadError then persist() end
local function hardwareReason(prefix)
 local h=E.health.issues or {};local g=E.gas.issues or {}
 local a=h[1];local b=g[1]
 return prefix..(a and (': '..a) or '')..(b and ((a and '; ' or ': ')..b) or '')
end
local function sensorBad(reason,now)
 if not recovery then
  Rec.event('safety.recovery_started',{reason=reason,time=now})
  recovery={started=now,reason=reason}
  sensorStats.interruptions=sensorStats.interruptions+1
  flight:beginRecovery();E.controller.desiredV=0;E.controller.yTrim=0
 end
 recovery.reason=reason;recovery.stableSince=nil;recovery.y=nil;resumeAltitude=nil;persist()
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
-- Acknowledgement never grants movement authority.
local function faultHealthReady(reason)
 if recovery or flight.bootResume or not poseFresh(sample) then return false,'Sensoråterhämtning pågår' end
 if flight.holdPending or directPending then return false,'HÅLL eller avgång behandlas' end
 if not hardwareReady(os.clock()) then return false,'Motorer eller brännare inte klara' end
 local motor=type(reason)=='string' and reason:match('([MST]%d): [^\n]*no kinetic drive')
 if motor then
  local h=E.health.motors and E.health.motors[motor]
  if not h or h.hasSource~=true then return false,motor..': drivning saknas' end
 end
 if not E.lastMotorOK or issues.Level then return false,'Nivåreglering inte klar' end
 return true
end
local function faultAckReady()
 if not flight.faultLatched then return false,'Inget fel att kvittera' end
 return faultHealthReady(flight.faultReason)
end
local function resumeConditions()
 local now=os.clock()
 if not sample or not P.physics(sample,now) then return false end
 local gaps=R.clearances(sample)
 for _,n in ipairs({'down','up','fore','aft','port','starboard'}) do if not A.finite(gaps[n]) then return false end end
 return not recovery and not flight.faultLatched and not checkpointError and poseFresh(sample) and hardwareReady(now)
  and radar and radar.ready and (radar.kind=='terrain' or radar.kind=='NO RETURN')
  and radar.time and now>=radar.time and now-radar.time<=1 and radar.generation==flight.generation
end
local function recoveryGood(s)
 local now=os.clock();recoveryTimeout(now)
 if not s.hasPoseInterval then return end -- first pose only establishes a new derivative reference
 recovery.stableSince=recovery.stableSince or s.time
 recovery.y=recovery.y or s.y
 if s.time-recovery.stableSince<C.sensorRecoveryStable then return end
 if flight:view().dest and not hardwareReady(now) then return end
 local duration=now-recovery.started
 sensorStats.lastSeconds=duration;sensorStats.totalSeconds=sensorStats.totalSeconds+duration
 if not flight.faultLatched and not recovery.timedOut then sensorStats.recoveries=sensorStats.recoveries+1 end
 resumeAltitude=flight.bootResume and recovery.y or nil
 Rec.event('safety.recovery_ended',{duration=duration});recovery=nil;flight:recover(s)
 E.controller.holdHeading=s.heading
 persist()
end
local liftRecovery
local function safetyContext(s,g)
 local contract=flight:contract();local m=flight:view()
 return {generation=contract.generation,movementAuthorized=contract.movementAuthorized,activeRoute=m.dest~=nil or flight.manualOverride~=nil,manualOverride=flight.manualOverride and flight.manualOverride.manualOverride,
  faultHoldY=m.hold and m.hold.y,faultContact=flight.faultReason and flight.faultReason:match('^CONFIRMED_CONTACT_'),liftRecovery=liftRecovery and liftRecovery.generation==contract.generation and liftRecovery or nil,
  bootResume=flight.bootResume,holdPending=flight.holdPending or directPending,faultLatched=flight.faultLatched,recovery=recovery,resumeAltitude=resumeAltitude,hasIntent=flight:hasIntent(),testStage=flight:view().testFlight and flight:view().testFlight.stage,health=E.healthForFlight(os.clock(),g)}
end
local function freshBrakePose(s)
 if not s then return nil end
 local braking=E.brakingEnvelope(os.clock())
 if braking==s.braking and (s.liftGeneration==nil or s.liftGeneration==flight.generation) then return s end
 local view={};for k,v in pairs(s) do view[k]=v end
 view.braking=braking;view.brakeUnavailable=P.brakeUnavailable(braking)
 if s.liftGeneration~=nil and s.liftGeneration~=flight.generation then view.liftReserve=nil;view.liftGeneration=flight.generation end
 return view
end
local function evaluateRecorded(s,intent)
 local now=os.clock();local ctx=safetyContext(s,intent and intent.goal)
 liftRecovery=Safety.liftRecovery(liftRecovery,s,intent,ctx,now);ctx.liftRecovery=liftRecovery
 local input=Replay.safety(s,intent,ctx,now)
 local goal,decision=safety:evaluate(s,intent,ctx,now)
 return goal,decision,input
end
local liftState={}
local lastMotionEventAt,lastSafetyEventKey
local function recordMotionEvidence(s,g,decision,health)
 local capture=Rec.captureId()
 if not capture then lastMotionEventAt=nil;lastSafetyEventKey=nil;return end
 local result=decision.safetyResult or {};local mode=decision.mode or ''
 local reason=decision.radarHoldReason or result.reason or ''
 local key=table.concat({capture,mode,tostring(reason),tostring(result.action),tostring(g and g.emergencyBrake),tostring(g and g.brakeOnly)},':')
 local details={phase=flight:view().phase,flightId=flight:view().flightId,pose={x=s.x,y=s.y,z=s.z,heading=s.heading,speed=s.speed,vy=s.vyWorld,tilt=s.tilt,yawRate=s.yawRate,rawDt=s.rawDt,revision=s.poseRevision,linearSource=s.linearSource,linearQuality=s.linearQuality,linearSafetyQuality=s.linearSafetyQuality,derivative={x=s.poseLinearX,y=s.poseLinearY,z=s.poseLinearZ},native={x=s.nativeLinearX,y=s.nativeLinearY,z=s.nativeLinearZ},window=s.windowLinear,bounds=s.motionBounds},
  safety={mode=mode,reason=reason,reasons=decision.reasons,action=result.action,axis=result.axis,available=result.available,required=result.required,velocity=result.velocity,emergencyBrake=g and g.emergencyBrake,brakeOnly=g and g.brakeOnly},
  goal=g and {speedLimit=g.speedLimit,approachSpeedTarget=g.approachSpeedTarget,sweepSpeedLimit=g.sweepSpeedLimit,y=g.y,heading=g.heading,approachStatus=g.approachStatus,descentLimit=g.descentLimit,climbLimit=g.climbLimit,motionConstraint=g.motionConstraint},
  braking=s.braking,lift=s.liftReserve and {quality=s.liftReserve.quality,reason=s.liftReserve.reason,headroom=s.liftReserve.headroom},health=health and {capabilityReason=health.capabilityReason,kineticStatus=health.kineticStatus}}
 if key~=lastSafetyEventKey then Rec.event('safety.motion_transition',details);lastSafetyEventKey=key end
 if not lastMotionEventAt or s.time-lastMotionEventAt>=1 then Rec.event('flight.motion_sample',details);lastMotionEventAt=s.time end
end
local function stabilize()
  while true do
  local start=os.clock()
  local ok,s=pcall(E.sample)
  E.sampleWork=os.clock()-start
  if not ok or os.clock()-s.time>C.sensorTimeout or s.discontinuity then
   local reason=not ok and ('Pose lost: '..tostring(s)) or s.discontinuity and string.format('Pose timing discontinuity (%.3fs)',s.rawDt) or 'Stale pose after sensor read'
   S.resetPose();liftState={};sample=estimator:invalidatePose(reason,os.clock());sensorBad(reason,math.min(start,sample and sample.time or start));recoveryTimeout(os.clock());report('Level',reason)
   E.lastMotorOK=false
   local _,decision=safety:evaluate(sample,nil,safetyContext(sample,nil),os.clock());Rec.record('safety',decision,true)
   local ran,good,why=pcall(E.stopDrive)
   if not ran or not good then fault('Motor stop failed: '..tostring(ran and why or good)) end
  else
   local test=flight:view().testFlight
   if test and not Test.measuring(test) then liftState={}
   else s.liftGeneration=flight.generation;s.liftReserve=P.observeLift(liftState,s,E.gas,E.health,E.diag,os.clock(),E.bearingState or {},flight.generation,E.capabilityObservation(os.clock())) end
   sample=estimator:publishPose(s,start,os.clock());s=sample;radar=s.radar
   local pose={};for k,v in pairs(s) do if k~='radar' and k~='physics' and k~='nativePosition' then pose[k]=v end end
   Rec.record('pose',pose)
   if restoreHold then
    flight:restoreHold(s);restoreHold=false;persist()
   end
   if recovery then recoveryGood(s) end
   if E.health.transientOverstress and not E.gas.fault and flight:interruptTestOverstress(s) then
    journalTest(s)
    Rec.event('test.kinetic_overstress',{issues=E.health.issues,caps=E.health.stressCaps,time=s.time});persist()
   end
   local intent=flight:intentView(os.clock())
   s=freshBrakePose(s)
   local g,decision,safetyInput=evaluateRecorded(s,intent)
   if decision.arrivalLost then
    Rec.event('safety.arrival_revoked',decision);flight:arrivalLost();persist()
    local fallback={goal=g,generation=flight.generation,revision=decision.intentRevision,validUntil=os.clock()+C.goalTimeout}
    g,decision,safetyInput=evaluateRecorded(s,fallback)
   end
   local motorStart=os.clock();local motorGen=flight.generation
   local ran,good,why,h,stale=pcall(E.update,s,g,function(out)return Safety.valid(decision,freshBrakePose(sample),flight.generation,os.clock(),E.healthForFlight(os.clock(),g),out)end,decision,motorGen)
   E.motorWork=os.clock()-motorStart
   Rec.record('safety',{replay=safetyInput,decision=decision,generation=flight.generation,goal=g,fault=flight.faultReason,recovering=recovery~=nil,health=h,radarTime=radar and radar.time,commandGeneration=motorGen,commandSuperseded=stale})
   recordMotionEvidence(s,g,decision,h)
   if ran and good and not stale and motorGen==flight.generation and g and not g.manualOverride and g.emergencyBrake and decision.safetyResult and decision.safetyResult.source=='OBSERVED_CONTACT' and flight:view().dest then if not flight:terrainContact(s,decision.safetyResult) then fault(decision.safetyResult.reason or 'Bekräftad kollisionsrisk') end end
   Rec.record('timing',{sample=E.sampleWork,motor=E.motorWork,elapsed=os.clock()-start,dt=s.rawDt,poseToMotor=os.clock()-s.time,decisionToMotor=decision.producedAt and os.clock()-decision.producedAt or nil})
   if not ran or not good then
    report('Level',tostring(ran and why or good));fault('Motor write failed - propulsion stopped: '..tostring(ran and why or good));pcall(E.stopDrive)
   elseif stale then
    report('Level','Motor command superseded - propulsion corrected')
   elseif h.gyroFault then
    report('Level','Gyro health unavailable or failed');if (flight:view().dest or flight.manualOverride) and not h.transientOverstress and (not recovery or (E.health.time and E.health.gyroFault)) then fault(hardwareReason('Gyro fault - propulsion stopped')) end
   else
    report('Level',nil)
    if not bootReady and not flight.faultLatched and not checkpointError and not recovery and hardwareReady(os.clock()) then
     bootReady=true;runtime:setMode('READY');if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end
    end
   end
   if ran and good and not stale and h.blockDrive and (flight:view().dest or flight.manualOverride) and E.health.time and ((E.health.blockDrive and not E.health.transientOverstress) or E.gas.fault or (not recovery and E.gas.time and s.time-E.gas.time>math.max(4,C.gasInterval*4))) then fault(hardwareReason('Hardware fault - propulsion stopped'));pcall(E.stopDrive) end
  end
  if recovery and flight:view().dest and ((E.health.time and not E.health.transientOverstress and (E.health.blockDrive or E.health.gyroFault)) or E.gas.fault) then fault(hardwareReason('Hardware fault during sensor recovery')) end
  E.loopWork=os.clock()-start;runtime:heartbeat('Level',start)
  local remaining=0.05-E.loopWork
  if remaining>0.005 then sleep(remaining) end
 end
end
local lastRecordedPhase,lastRecordedSearch,lastRecordedTest,lastRecordedApproach,lastRecordedArrival
local navigationOrdinal=0
local function navigate()
 while true do
  local cycleStarted=os.clock()
  local s=sample;local gen=flight.generation
  if not directPending and poseFresh(s) and s.hasPoseInterval~=false then
   local started=os.clock();local ok,result=pcall(R.sample,s);local finished=os.clock()
   local scan=ok and result or {kind='RADAR ERROR',ready=false}
   local accepted,discardReason
   if directPending then accepted=false;discardReason='APPROVAL_PENDING'
   elseif not poseFresh(sample) then accepted=false;discardReason='POSE_INVALIDATED'
   else accepted,discardReason=estimator:publishRadar(scan,s,gen,flight.generation,started,finished) end
   Rec.record('radar',{snapshot=accepted and estimator:radarView() or scan,poseTime=s.time,poseRevision=s.poseRevision,measurementStarted=started,measurementFinished=finished,generation=gen,discarded=not accepted,discardReason=not accepted and discardReason or nil,partialReason=accepted and discardReason or nil,error=not ok and tostring(result) or nil})
   if accepted then
    sample=estimator:view();local current=sample;radar=current and current.radar
    if poseFresh(current) and not recovery then
     if flight.bootResume and flight:view().dest then
      if not resumeConditions() then
       flight:dropIntent()
      else
       local called,resumed,why=pcall(flight.resume,flight,current)
       if not called or not resumed then fault('Blackbox recovery error: '..tostring(called and why or resumed)) else gen=flight.generation;resumeAltitude=nil;persist() end
      end
     end
     local passed,g=true,nil;local navigationInput,stalled,proposal
     if not flight.bootResume and not flight.manualOverride then
      local now=os.clock();local searchUtc
      local q=flight:view().siteSearch
      if q and q.stage~='COMPLETE' then searchUtc=require('domination_site_search').clock() end
      local navDiag=E.diag
      if navDiag and (navDiag.generation~=flight.generation or not A.finite(navDiag.controlTime) or now<navDiag.controlTime or now-navDiag.controlTime>C.gasControlMaxAge) then navDiag=nil end
      if E.health.transientOverstress then navDiag=State.copy(navDiag or {});navDiag.transientOverstress=true end
      navigationInput=Replay.navigation(flight,current,E.gas,navDiag,now,searchUtc)
      navigationOrdinal=navigationOrdinal+1;navigationInput.ordinal=navigationOrdinal
      passed,g,stalled,proposal=pcall(flight.step,flight,current,E.gas,navDiag,now,function()return searchUtc end);gen=flight.generation
      navigationInput.goal=State.copy(g);navigationInput.proposal=State.copy(proposal);navigationInput.afterGeneration=gen
      navigationInput.after=flight:view()
     end
     if not passed then report('Drive',tostring(g));fault('Navigation error: '..tostring(g))
     else
      journalTest(current)
      if flight.faultLatched and g then g.noTranslate=true;proposal=nil end
      if persist() then flight:publishIntent(g,gen,os.clock(),current.sensorRevision,proposal) else flight:dropIntent() end;report('Drive',nil)
      local arrivedStable=flight:view().phase=='ARRIVED' and not flight:view().returning
      if navigationInput and navigationInput.after==flight:view() then navigationInput.after=nil end
      Rec.record('navigation',{replay=navigationInput,mission=flight:view(),intent=flight:intent(os.clock()),generation=flight.generation})
      if flight:view().phase~=lastRecordedPhase then Rec.event('flight.phase_changed',{from=lastRecordedPhase,to=flight:view().phase,generation=flight.generation,flightId=flight:view().flightId});lastRecordedPhase=flight:view().phase end
      local test=flight:view().testFlight
      local testKey=test and (flight:view().flightId..':'..test.stage..':'..test.index..':'..(test.yawTrial or 0))
      if testKey~=lastRecordedTest then
       if test then Rec.event('test.stage',{flightId=flight:view().flightId,test=test,pose={x=current.x,y=current.y,z=current.z,heading=current.heading,speed=current.speed}}) end
       lastRecordedTest=testKey
      end
      local m=flight:view();local plan=m.approachCurve
      local status=g and g.approachStatus or (m.approachCurveComplete and 'CAPTURED') or (m.approachCurveAbortReason and 'NOT_TRACKING')
      local key=status and table.concat({m.flightId or '',status,m.approachCurveAttempts or 0,m.approachCurveAbortReason or ''},':') or nil
      if key~=lastRecordedApproach then
       if key then Rec.event('flight.approach_state',{flightId=m.flightId,status=status,reason=m.approachCurveAbortReason,attempt=m.approachCurveAttempts or 0,plan=plan,pose={x=current.x,y=current.y,z=current.z,heading=current.heading,speed=current.speed},goal=g}) end
       lastRecordedApproach=key
      end
      local search=flight:view().siteSearch
      local searchKey=search and table.concat({flight:view().flightId,flight:view().planRevision,search.stage,search.index,search.reason or ''},':') or nil
      if searchKey~=lastRecordedSearch then
       if search then Rec.event('arrival.search_state',{flightId=flight:view().flightId,planRevision=flight:view().planRevision,search=search,target=flight:view().dest}) end
       lastRecordedSearch=searchKey
      end
      if flight:view().phase=='SEARCH_SITE' or flight:view().phase=='ALIGN' or flight:view().phase=='DESCEND' or flight:view().phase=='ARRIVED' or flight:view().phase=='WAIT_CAPTAIN_DECISION' then Rec.record('arrival',{phase=flight:view().phase,target=flight:view().dest,originalTarget=flight:view().originalTarget,assessment=flight:view().arrivalAssessment,siteSearch=flight:view().siteSearch,decisionId=flight:view().arrivalDecisionId,arrivalY=flight:view().arrivalY,blocker=flight:view().arrivalBlocker,aligned=flight:view().arrivalAligned,centerClearance=R.centerClearance(current),hoverClearance=R.hoverClearance(current)}) end
      if stalled then
       Rec.event(stalled.test and 'test.interrupted' or 'flight.no_progress',stalled,true);Rec.event('safety.fault',{reason=flight.faultReason,generation=flight.generation})
      elseif arrivedStable and lastRecordedArrival~=flight:view().flightId then
        lastRecordedArrival=flight:view().flightId
        local outcome=test and test.stage=='RETURN' and {status=test.reason=='COMPLETE' and 'COMPLETED' or 'INTERRUPTED_RETURNED',reason=test.reason,campaign=test.campaign} or nil
        Rec.event('flight.arrival_stable',{flightId=flight:view().flightId,testOutcome=outcome})
      elseif not arrivedStable then lastRecordedArrival=nil
       end
     end
    end
   end
  end
  runtime:heartbeat('Navigation',cycleStarted);sleep(math.max(0,0.1-(os.clock()-cycleStarted)))
 end
end
local function monitorHealth()
 while true do
  local cycleStarted=os.clock()
  local mission=flight:view()
  local preferQuiet=mission.phase=='DEPART' and mission.dest~=nil and not flight.holdPending and not flight.faultLatched
  local ok,h=pcall(E.pollHealth,preferQuiet)
  if ok then Rec.record('motor_health',h);report('Hardware',#h.issues>0 and table.concat(h.issues,'; ') or h.degraded and 'Kinetic telemetry incomplete - limited cruise' or nil)
  else report('Hardware',tostring(h)) end
  runtime:heartbeat('Health',cycleStarted);sleep(math.max(0,C.healthInterval-(os.clock()-cycleStarted)))
 end
end
local function gasCycle(reconcile)
 local s=sample;local gen=flight.generation
 if not s and not recovery then return end
 local intent=flight:intentView(os.clock())
 local g=Safety.gasGoal(s,intent,safetyContext(s,intent and intent.goal),os.clock())
 local ok,gas=pcall(E.setGas,g,s,function(increasing,correcting)
  local now=os.clock();local latest=flight:intentView(now)
  local ctx=safetyContext(sample,g);ctx.liftDiagnostic=E.diag
  return gen==flight.generation and Safety.gasValid(sample,intent,latest,g,ctx,now,increasing,correcting)
 end,function()
  if gen~=flight.generation then return nil,sample end
  local now=os.clock();s=sample;intent=flight:intentView(now)
  g=Safety.gasGoal(s,intent,safetyContext(s,intent and intent.goal),now)
  return g,s
 end,reconcile,gen)
 if not ok then report('Gas',tostring(gas));E.gas.fault=true;return end
 Rec.record('balloons',{replay=gas.replay,zones=gas.zones,plan=gas.plan or E.gasPlan,time=gas.time,measuredAt=gas.measuredAt,publishedAt=gas.publishedAt,volume=gas.volume,issues=gas.issues,ready=gas.ready,full=gas.full,fault=gas.fault,degraded=gas.degraded})
 Rec.record('burners',{rows=gas.rows,time=gas.time})
 report('Gas',#gas.issues>0 and table.concat(gas.issues,'; ') or gas.degraded and 'Balloon telemetry incomplete - limited cruise' or nil)
 if not gas.fault then return gas.staleVent end
end
local function gasLoop()
 while true do
  local cycleStarted=os.clock()
  local staleVent=gasCycle()
  -- Once, without sleeping or reusing the revoked intent. A second
  if staleVent then gasCycle(staleVent) end
  runtime:heartbeat('Gas',cycleStarted);sleep(math.max(0,C.gasInterval-(os.clock()-cycleStarted)))
 end
end

local function commandUtc() return os.epoch('utc') end
local function receive()
 while true do
  local ev,a,b,c,d=os.pullEvent()
  local id,p,transport=B.decode(ev,a,b,c,d)
  if ev=='peripheral' or ev=='peripheral_detach' then link=nil end
  if transport and type(p)=='table' and p.kind=='command' and p.system=='LZ01_DOMINATION' then
   netCount=netCount+1
   local body=B.valid(p,'command') and p.body
   if B.validPeer(id) and body and p.to==os.getComputerID() then
    local accepted,urgent=gateway:admit(body,commandUtc(),id)
    if accepted and urgent then
     flight:requestHold()
     Rec.event('operator.hold_received',{id=p.body.id,source=id,orderRevision=orderRevision,generation=flight.generation})
    end
   else rejected=rejected+1 end
  end
 end
end
local function approveDirect(cmd,restoring)
 if flight.holdPending then return false,'HOLD pending' end
 local draft,msg
 if restoring then draft,msg=flight:prepareFaultResume(sample) else draft,msg=flight:prepareDirect(cmd.data,sample,cmd.id) end
 if not draft then return false,msg end
 flight:clearIntent();local generation=flight.generation
 directPending=true
 local called,ok,why=pcall(checkpoint,draft)
 directPending=false
 if not called or not ok then
  local reason=tostring(called and why or ok)
  if flight.faultLatched then flight:checkpointFailed('Blackbox unavailable: '..reason)
  else fault('Blackbox unavailable: '..reason) end
  return false,'Blackbox write failed; flight inhibited'
 end
 if recovery or not poseFresh(sample) or flight.generation~=generation or flight.holdPending
  or E.health.blockDrive or E.health.gyroFault or not E.health.time or os.clock()-E.health.time>C.healthTimeout
  or E.gas.fault or not E.gas.time or os.clock()-E.gas.time>math.max(4,C.gasInterval*4) then
  flight:hold(poseFresh(sample) and sample or nil,'Direct departure superseded',false)
  persist()
  return false,'Direct departure superseded; holding'
 end
 if not flight:commitDirect(draft,generation) then
  flight:hold(poseFresh(sample) and sample or nil,'Direct departure superseded',false);persist()
  return false,'Direct departure superseded; holding'
 end
 return true,restoring and 'Tidigare uppdrag återställt och avgång godkänd' or 'Flight planned and departure cleared'
end
local function executeCommand(cmd)
 local ok,msg,ackReason
 local hold=cmd.command=='hold'
 if cmd.command=='recording.start' or cmd.command=='recording.stop' then
  if cmd.orderRevision~=orderRevision then return false,'Order state changed; refresh status' end
  local called,accepted,message=pcall(function()
   if cmd.command=='recording.start' then return startRecording(flight:view()) end
   return Rec.stopManual()
  end)
  if not called then return false,'Recorder: '..tostring(accepted) end
  return accepted,message
 end
 if not hold and cmd.command~='ping' then
  if cmd.orderRevision~=orderRevision then
   Rec.event('operator.command',{id=cmd.id,source=cmd.source,command=cmd.command,ok=false,message='Order state changed',orderRevision=orderRevision})
   return false,'Order state changed; refresh flight plan'
  end
 end
 if cmd.command=='ping' then ok,msg=true,'Core online | '..flight:view().phase
 elseif cmd.command=='set_announcements' then
  if type(cmd.data)~='table' or type(cmd.data.enabled)~='boolean' then ok,msg=false,'Expected boolean enabled'
  else
   local enabled=cmd.data.enabled
   if enabled~=announcementsEnabled then
    announcementsEnabled=enabled;audioRevision=audioRevision+1
    audioSkipFlightId=flight:view().flightId
    audioSkipThrough=#Events.audioLedger(flight:view())
   end
   ok,msg=true,announcementsEnabled and 'Passagerarutrop PÅ' or 'Passagerarutrop AV'
  end
 elseif cmd.command=='hold' then
  journalTest(sample,'HOLD')
  E.controller.holdHeading=sample and sample.heading or nil;flight:hold(poseFresh(sample) and sample or nil,'HOLD - braking and holding',false)
  ok,msg=true,'Håller position (HOLD)'
 elseif cmd.command=='ack_fault' then
  ok,msg=faultAckReady()
  if ok and checkpointError then
   while checkpointWriting do sleep(.05) end
   checkpointWriting=true
   local m=flight:snapshot();local d=X.snapshot(m,announcementsEnabled,false,flight.faultReason,os.clock())
   ok,msg=X.repair(d,function()return not flight.holdPending end,loadError~=nil and not m.hold)
   if ok then m.suspended=d.suspended;flight.store:publish(m);checkpointError=nil;checkpointKey=nil end
   checkpointWriting=false
  end
  if ok then
   ackReason=flight.faultReason;E.controller.holdHeading=sample.heading
   ok,msg=flight:ackFault(sample)
  end
 elseif checkpointError then ok,msg=false,'Blackbox unavailable; repair file and restart'
 elseif flight.faultLatched then ok,msg=false,'Kvittera systemfelet först'
 elseif cmd.command=='resume_fault' then
  ok,msg=faultHealthReady()
  if ok then ok,msg=approveDirect(cmd,true) end
 elseif cmd.command=='manual_override' then
  local direction=cmd.data and cmd.data.direction
  if direction=='off' then
   if not poseFresh(sample) then ok,msg=false,'Fresh pose required' else ok,msg=flight:stopManual(sample) end
  elseif direction~='forward' and direction~='reverse' then ok,msg=false,'Invalid manual direction'
  else
   ok,msg=faultHealthReady()
   if ok and (not bootReady or not sample.hasPoseInterval) then ok,msg=false,'Core not ready' end
   if ok then ok,msg=flight:startManual(direction,sample) end
  end
  if ok then E.controller.holdHeading=sample.heading end
 elseif flight.manualOverride then ok,msg=false,'Disable manual override or HOLD first'
 elseif flight:view().suspended then ok,msg=false,'Välj fortsätt eller HOLD först'
 elseif cmd.command=='arrival.authorize_search' then
  if recovery or not poseFresh(sample) then ok,msg=false,'Fresh pose required' else ok,msg=flight:authorizeSearch(cmd.data,require('domination_site_search').clock()) end
 elseif cmd.command=='arrival.change_height' then
  if recovery or not poseFresh(sample) then ok,msg=false,'Fresh pose required' else ok,msg=flight:changeArrivalHeight(cmd.data) end

 elseif cmd.command~='plan' and cmd.command~='depart' and cmd.command~='plan_and_depart' and cmd.command~='test_flight' then ok,msg=false,'Unknown command'
 elseif recovery or flight.bootResume then ok,msg=false,'Sensor recovery active; wait for stable pose'
 elseif not poseFresh(sample) then ok,msg=false,'Waiting for ship pose'
 elseif cmd.command=='plan' then
  ok,msg=flight:plan(cmd.data,sample,cmd.id)
  if ok then E.controller.holdHeading=sample.heading end
 elseif cmd.command=='test_flight' then
  if E.health.blockDrive or E.health.gyroFault or E.health.degraded or not E.health.time or os.clock()-E.health.time>C.healthTimeout then ok,msg=false,'Motor health not ready'
  elseif E.gas.fault or not E.gas.ready or not E.gas.time or os.clock()-E.gas.time>4 then ok,msg=false,'Burner health not ready'
  else ok,msg=flight:startTest(sample,cmd.id) end
  if ok then E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;E.controller.precision=false;E.controller.precisionLimit=0;E.controller.episode=nil;E.controller.stressTime=0 end
 elseif cmd.command=='plan_and_depart' then
  if E.health.blockDrive or E.health.gyroFault or not E.health.time or os.clock()-E.health.time>C.healthTimeout then ok,msg=false,'Motor health not ready'
  elseif E.gas.fault or not E.gas.time or os.clock()-E.gas.time>math.max(4,C.gasInterval*4) then ok,msg=false,'Burner health not ready'
  else ok,msg=approveDirect(cmd) end
  if ok then E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;E.controller.precision=false;E.controller.precisionLimit=0;E.controller.episode=nil;E.controller.stressTime=0 end
 elseif not flight:view().pending or not flight:matches(cmd.data) then ok,msg=false,'No matching pending flight plan revision'
 elseif E.health.blockDrive or not E.health.time or os.clock()-E.health.time>C.healthTimeout then ok,msg=false,'Motor health not ready'
 elseif E.gas.fault or not E.gas.time or os.clock()-E.gas.time>math.max(4,C.gasInterval*4) then ok,msg=false,'Burner health not ready'
 else
  ok,msg=flight:clearance(cmd.data,sample)
  if ok then E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;E.controller.precision=false;E.controller.precisionLimit=0;E.controller.episode=nil;E.controller.stressTime=0 end
 end
 if ok and cmd.command~='ping' and not persist() then
  if cmd.command=='hold' then msg='HOLD applied in RAM; checkpoint unavailable; restart requires fresh clearance'
  else ok,msg=false,'Blackbox write failed; flight inhibited' end
 end
 if ok and cmd.command=='ack_fault' and not flight.holdPending then
  local ready,why=faultHealthReady(ackReason)
  if not ready then fault(ackReason or why);ok,msg=false,why end
 end
 if ok and not hold and cmd.command~='ping' and flight.holdPending then ok,msg=false,'Order superseded by HOLD' end
 Rec.event('operator.command',{id=cmd.id,source=cmd.source,command=cmd.command,data=cmd.data,ok=ok,message=msg,orderRevision=orderRevision})
 return ok,msg
end
local function commandLoop()
 while true do
  local started=os.clock();local cmd=gateway:take(commandUtc())
  if cmd then
   local changing=cmd.command~='ping' and cmd.command~='hold'
   local advances=changing and cmd.orderRevision==orderRevision
   orderBusy=true
   local called,ok,msg=pcall(executeCommand,cmd)
   if advances or cmd.command=='hold' or not called then orderRevision=orderRevision+1 end
   orderBusy=false
   if not called then
    fault('Command execution error: '..tostring(ok))
    gateway:complete(cmd,false,'Command failed; route authority revoked')
   else gateway:complete(cmd,ok,msg) end
  end
  runtime:heartbeat('Command',started);sleep(.05)
 end
end
local function replyLoop()
 while true do
  local started=os.clock();local response=gateway:nextResponse()
  if response and response.to~=nil then pcall(B.send,response.to,response.kind,response.body) end
  runtime:heartbeat('Reply',started);sleep(.05)
 end
end

local function status()
 local s=freshBrakePose(sample)
 if not s then
  if not recovery and not flight.faultLatched then return end
  return audioStatus({version='1.6.1',phase=flight.faultLatched and 'FAULT' or 'SENSOR_RECOVERY',message=flight.faultReason or (recovery and recovery.reason),faultReason=flight.faultReason,faultLatched=flight.faultLatched,faultAckReady=false,
   recovering=recovery~=nil,sensorReason=recovery and recovery.reason,sensorElapsed=recovery and os.clock()-recovery.started,sensorStable=0,sensorStableRequired=C.sensorRecoveryStable,
   sensorStats=sensorStats,poseValid=false,coreId=os.getComputerID(),leveling=false,radarKind='NO RADAR',radarReady=false,armed=false,motors=E.cmd})
 end
 local st=M.status(flight:view(),s,radar);st.testFlightAvailable=true
 st.sensorRevision=s.sensorRevision;st.poseRevision=s.poseRevision;st.radarRevision=s.radarRevision
 st.radarAge=radar and radar.time and math.max(0,os.clock()-radar.time) or nil
 st.x,st.y,st.z=s.x,s.y,s.z
 st.heading,st.speed,st.vy=s.heading,s.speed,s.vyWorld
 st.pitch,st.roll,st.tilt=s.pitch,s.roll,s.tilt
 st.leveling=E.lastMotorOK==true and not issues.Level and os.clock()-s.time<C.sensorTimeout
 st.version='1.6.1';st.yawRate,st.pitchRate,st.rollRate=s.yawRate,s.pitchRate,s.rollRate
 st.pressure,st.angularSource,st.linearSource=s.pressure,s.angularSource,s.linearSource
 st.driveLimit=E.diag and E.diag.limit;st.learnedCap=E.diag and E.diag.learnedCap;st.gyroUse=E.diag and E.diag.utilization
 st.gyroSaturated=E.diag and E.diag.saturated;st.burnersFilled=E.gas.filled;st.burnersFillKnown=E.gas.knownFill
 st.gasFull=E.gas.full;st.burnerCount=E.gas.count;st.gasVolume=E.gas.volume;st.gasZones=E.gas.zones;st.faultLatched=flight.faultLatched;st.regHz=s.rawDt>0 and 1/s.rawDt or 0
 st.collective,st.motors=E.collective,E.cmd
 st.reverseActive=E.diag and E.diag.reverseActive
 st.gasMin,st.gasMax=E.gasMin,E.gasMax
 st.burnersAt500=E.burnersAt500
 st.armed=flight:view().dest~=nil or flight.manualOverride~=nil
 st.operator,st.group,st.ship=B.operator,B.group,B.ship
 local comm=gateway:status();st.communication=comm
 st.linkRx,st.linkRednet,st.linkRejected=comm.received,netCount,rejected+comm.rejected
 st.issue=issues.Level or issues.Hardware or issues.Drive or issues.Gas or issues.Bearings or issues.Pressure or issues.Physics
 st.radarGroups=radar and radar.groups;st.radarObstacles=radar and radar.obstacles
 st.centerClearance=R.centerClearance(s);st.hoverClearance,st.hoverReferenceY,st.hoverReference=R.hoverClearance(s);st.localHullClearance=R.clearances(s).localDown;st.clearanceModel='LOCAL_PROFILE_WITH_GLOBAL_TRAVEL_ENVELOPE';st.arrivalBlocker=flight:view().arrivalBlocker;st.downReadings=radar and radar.downReadings
 local p=P.physics(s);st.mass=p and p.mass;st.centerOfMass=p and p.center;st.inertia=p and p.inertia
 st.brakeAccel=P.brake(s);st.brakeUnavailable=s.brakeUnavailable;st.reserveReady=flight:view().reserveReady;st.safetyStatus=s.brakeUnavailable and 'BRAKE_UNAVAILABLE' or st.safetyStatus or E.diag and E.diag.radarHold and 'RADAR_HOLD'
 st.reserveReason=flight:view().reserveReason;st.reserveSeconds=flight:view().reserveSeconds;st.departBlocker=flight:view().departBlocker
 st.faultReason=flight.faultReason;st.faultAckReady,st.faultAckBlocker=faultAckReady()
 if not flight.faultLatched then st.faultAckBlocker=nil end
 st.sensorStats={interruptions=sensorStats.interruptions,recoveries=sensorStats.recoveries,timeouts=sensorStats.timeouts,totalSeconds=sensorStats.totalSeconds,lastSeconds=sensorStats.lastSeconds}
 st.recovering=recovery~=nil
 st.poseAge=math.max(0,os.clock()-s.time);st.poseValid=poseFresh(s) and (not recovery or recovery.stableSince~=nil)
 if recovery then
  st.sensorReason=recovery.reason;st.sensorElapsed=os.clock()-recovery.started
  st.sensorStable=recovery.stableSince and math.max(0,os.clock()-recovery.stableSince) or 0
  st.sensorStableRequired=C.sensorRecoveryStable
  st.resumePhase=flight:view().phase;st.arrivalAligned=false;st.etaSeconds=nil
  if not flight.faultLatched then st.phase='SENSOR_RECOVERY';st.message=recovery.reason end
 end
 local contract=flight:contract();st.flightState=contract;st.planRevision=contract.planRevision
 st.movementAuthorized=contract.movementAuthorized
 if flight.bootResume and not recovery and not flight.faultLatched then
  st.phase='SENSOR_RECOVERY';st.recovering=true;st.message='Restoring saved flight - waiting for fresh radar and hardware';st.sensorReason=st.message
 end
 return audioStatus(st)
end

local function display()
 while true do
  local cycleStarted=os.clock()
  if not link then
   local ok,res=pcall(B.open)
   if ok then link=res end
   report('Link',not ok and tostring(res) or nil)
  end
  local st=status()
  term.clear()
  term.setCursorPos(1,1)
  print('Core #'..os.getComputerID()..' | '..(link or 'No modem'))
  print((st and st.phase or flight:view().phase)..' | '..(st and (st.faultReason or st.message) or flight:view().message))
  if flight:view().returning then print('Revalidating arrival') end
  if recovery then print(string.format('Sensor: %.1fs / stable %.1fs',os.clock()-recovery.started,recovery.stableSince and os.clock()-recovery.stableSince or 0)) end
  if link and not st then pcall(B.broadcast,'presence',{coreId=os.getComputerID()}) end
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
    print('Arrival gate: '..tostring(flight:view().arrivalBlocker or '--'))
    print('Dist '..B.num(st.distanceRemaining,'%.2f')..' | HE '..B.num(flight:view().arrivalHeading and math.abs(A.angle(flight:view().arrivalHeading,st.heading)),'%.2f')..' | VY '..B.num(st.vy,'%.2f'))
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
  runtime:heartbeat('Display',cycleStarted);sleep(0.5)
 end
end

local function workerFailure(name,why,critical)
 report(name,why);Rec.event('runtime.worker_failed',{worker=name,error=why,critical=critical,generation=flight.generation})
 if critical then
  if flight.faultLatched then flight:clearIntent() else fault('Critical worker '..name..': '..why) end
  if name=='Level' then
   S.resetPose();liftState={};sample=estimator:invalidatePose(why,os.clock());E.lastMotorOK=false
   local ok,stopped,err=pcall(E.stopDrive)
   if not ok or not stopped then report('Level','Emergency stop failed: '..tostring(ok and err or stopped)) end
  end
 end
end
local function retry(name,run) return runtime:wrap(name,run,workerFailure) end

local function pressure()
 while true do
  local cycleStarted=os.clock()
  local ok,why=S.pollPressure(sample)
  if ok==true then report('Pressure',nil) elseif ok==false then report('Pressure',why or 'Pressure read failed') end
  local okPhysics=S.pollPhysics();report('Physics',not okPhysics and 'Mass/inertia unavailable' or nil)
  Rec.record('physics',{physics=S.physics,pressure=S.pressure,pressureTime=S.pressureTime,braking=E.brakingEnvelope(os.clock()),flightModel=E.flightModel})
  runtime:heartbeat('Pressure',cycleStarted);sleep(math.max(0,C.pressureInterval-(os.clock()-cycleStarted)))
 end
end
local function bearings()
 while true do
  local cycleStarted=os.clock()
  local b=E.pollBearings();Rec.record('bearings',b)
  report('Bearings',b.limited and ('Sustained propeller stop - limited cruise: '..table.concat(b.stalled,', ')) or nil)
  runtime:heartbeat('Bearings',cycleStarted);sleep(math.max(0,1-(os.clock()-cycleStarted)))
 end
end
local function recorderLoop()
 while true do
  local started=os.clock();Rec.tick();testJournal:tick(started);E.flushCalibration(started)
  runtime:heartbeat('Recorder',started);sleep(C.recorderFlushInterval)
 end
end
local ok,why=pcall(parallel.waitForAny,retry('Health',monitorHealth),retry('Level',stabilize),retry('Navigation',navigate),
 retry('Gas',gasLoop),retry('Receiver',receive),retry('Command',commandLoop),retry('Reply',replyLoop),retry('Display',display),retry('Bearings',bearings),retry('Pressure',pressure),retry('Recorder',recorderLoop))
pcall(E.stopDrive) -- best effort on normal termination; S motors and gas retain last commands.
if not ok then error(why,0) end

