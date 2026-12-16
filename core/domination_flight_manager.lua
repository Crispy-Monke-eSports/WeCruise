-- Flight Manager: owns mission, authority, generation and NavigationIntent.
local M=require('domination_mission')
local S=require('domination_state')
local C=require('domination_config')
local A=require('domination_math')
local V=require('domination_vertical');local X=require('domination_blackbox')
local F={};F.__index=F
local phases={STANDBY='STANDBY',WAIT_CLEARANCE='PLANNED',DEPART='DEPARTURE',
 REALIGN='CRUISE',CRUISE='CRUISE',ALT_HOLD='CRUISE',ALIGN='APPROACH',
 SEARCH_SITE='APPROACH',WAIT_CAPTAIN_DECISION='APPROACH',DESCEND='APPROACH',ARRIVED='ARRIVED',HOLD='HOLD',FAULT='HOLD'}
function F.new(restored,loadError,savedFault)
 local m=S.copy(restored or M.new())
 local f=setmetatable({store=S.new(m),generation=0,intentRevision=0,
  bootResume=restored and restored.dest~=nil or false,
  faultLatched=loadError~=nil or m.phase=='FAULT',
  faultReason=loadError and ('Blackbox unreadable: '..loadError) or savedFault},F)
 if m.flightId then m.planRevision=m.planRevision or 1 end
 if loadError then m.phase='FAULT';m.message=f.faultReason end
 f.store:publish(m)
 return f
end
function F:view() local v=self.store:view();return v end
function F:snapshot() return self.store:snapshot() end
function F:contract()
 local m,revision=self.store:view()
 return {missionPhase=phases[m.phase] or 'HOLD',subphase=m.phase,flightId=m.flightId,
  planRevision=m.planRevision,revision=revision,generation=self.generation,
  movementAuthorized=(m.dest~=nil or self.manualOverride~=nil) and not self.bootResume and not self.holdPending and not self.faultLatched,
  bootResume=self.bootResume,faultLatched=self.faultLatched}
end
function F:clearIntent()
 self.generation=self.generation+1;self.navigationIntent=nil
end
function F:dropIntent() self.navigationIntent=nil end
function F:publishIntent(goal,generation,now,sensorRevision,proposal)
 if self.manualOverride then return false end
 if generation~=self.generation or self.holdPending then return false end
 if not goal then self.navigationIntent=nil;return true end
 self.intentRevision=self.intentRevision+1
 self.navigationIntent={generation=generation,revision=self.intentRevision,sensorRevision=sensorRevision,
  producedAt=now,validUntil=now+C.goalTimeout,goal=S.copy(proposal or goal)}
 return true
end
function F:intentView(now)
 if self.manualOverride and not self.holdPending and not self.faultLatched and not self.bootResume and A.finite(now) then
  return {generation=self.generation,revision=self.intentRevision,producedAt=now,validUntil=now+C.goalTimeout,goal=S.copy(self.manualOverride)}
 end
 local i=self.navigationIntent
 if not i or i.generation~=self.generation or not A.finite(now) or now<i.producedAt or now>i.validUntil then return nil end
 return i
end
function F:intent(now) return S.copy(self:intentView(now)) end
function F:hasIntent() return self.manualOverride~=nil or self.navigationIntent~=nil end
-- Manual thrust is volatile; the approved mission and its checkpoint are unchanged.
function F:startManual(direction,pose)
 if direction~='forward' and direction~='reverse' then return false,'Invalid manual direction' end
 if self.bootResume or self.holdPending or self.faultLatched or self:view().testFlight then return false,'Manual authority unavailable' end
 self:clearIntent();self.progressWatch=nil;self.intentRevision=self.intentRevision+1
 self.manualOverride={manualOverride=direction,x=pose.x,y=pose.y,z=pose.z,heading=pose.heading,rotationBlocked=true,climbLimit=C.climbSpeed,descentLimit=C.descentNear}
 return true,'Manual override '..direction
end
function F:stopManual(pose)
 if not self.manualOverride then return false,'Manual override not active' end
 self.manualOverride=nil;self:clearIntent();self.progressWatch=nil
 local m=self.store:snapshot()
 if m.dest then M.resume(m,pose)
 elseif m.pending then m.hold={x=pose.x,y=pose.y,z=pose.z,heading=pose.heading}
 else M.hold(m,pose,'Manual override off - HOLD') end
 self.store:publish(m)
 return true,m.dest and 'Manual override off - resuming route' or 'Manual override off'
end
function F:setMessage(msg)
 local m=self.store:snapshot();if m.message~=msg then m.message=msg;self.store:publish(m) end
end
function F:plan(data,pose,id)
 if self.manualOverride then return false,'Disable manual override first' end
 if self.faultLatched then return false,'Kvittera systemfelet först' end
 local m=self.store:snapshot()
 local ok,msg=M.plan(m,data,pose,id)
 if ok then m.planRevision=1;self:clearIntent();self.store:publish(m) end
 return ok,msg
end
function F:markRecordingStarted()
 local m=self.store:snapshot()
 if not m.dest or not self:contract().movementAuthorized or m.recordingStarted~=false then return false end
 m.recordingStarted=true;self.store:publish(m);return true
end
function F:startTest(pose,id)
 if self.manualOverride then return false,'Disable manual override first' end
 local Test=require('domination_test_flight')
 if self.bootResume or self.holdPending or self.faultLatched or self:view().pending or (self:view().dest and self:view().phase~='ARRIVED') then return false,'Test requires idle authorized base' end
 if not Test.eligible(pose) then return false,'Test kräver stillastående skepp och friska sensorer' end
 local m=self.store:snapshot();local ok,msg=M.plan(m,Test.base(),pose,id);if not ok then return false,msg end
 ok,msg=M.clearance(m,id,pose);if not ok then return false,msg end
 m.testFlight=Test.newMeasurement(pose)
 if Test.atBase(pose) then
  m.localManeuver=nil;m.dynamicCruise=nil;m.effectiveCruiseY=C.cruiseY;m.departY=math.max(pose.y,C.cruiseY)
 else
  m.testFlight.stage='TRANSIT';m.message='Flyger till testbasen'
 end
 m.planRevision=1
 self:clearIntent();self.store:publish(m);return true,'Test flight authorized; automatic base return'
end
function F:setTestEvidenceSink(sink) self.testEvidenceSink=sink end
function F:captureTestEvidence(m,pose)
 if m.testFlight and self.testEvidenceSink then self.testEvidenceSink(m,pose) end
end
function F:interruptTestOverstress(pose)
 if not self:contract().movementAuthorized then return false end
 local m=self.store:snapshot()
 if not require('domination_test_flight').interruptOverstress(m,pose) then return false end
 self:captureTestEvidence(m,pose)
 self:clearIntent();self.store:publish(m);return true
end
function F:abortTest(pose,reason)
 local m=self.store:snapshot();if not m.testFlight or m.testFlight.stage=='ABORT' or m.testFlight.stage=='RETURN' then return false end
 return self:fault(pose,'Test: '..reason)
end
function F:prepareDirect(data,pose,id)
 if self.manualOverride then return nil,'Disable manual override first' end
 if self.bootResume or self.holdPending or self.faultLatched then return nil,'Flight authority unavailable' end
 local m=self.store:snapshot()
 local ok,msg=M.plan(m,data,pose,id)
 if not ok then return nil,msg end
 ok,msg=M.clearance(m,id,pose)
 if not ok then return nil,msg end
 m.planRevision=1;m.departureMode='direct'
 return m
end
function F:commitDirect(m,generation)
 if self.generation~=generation or self.holdPending or self.bootResume or self.faultLatched then return false end
 self:clearIntent();self.faultLatched=false;self.faultReason=nil;self.bootResume=false;self.store:publish(m)
 return true
end
function F:matches(data)
 local m=self:view()
 return type(data)=='table' and type(m.flightId)=='string' and data.planId==m.flightId and data.planRevision==m.planRevision
end
function F:clearance(data,pose)
 if self.manualOverride then return false,'Disable manual override first' end
 if self.faultLatched then return false,'Kvittera systemfelet först' end
 if not self:matches(data) or not self:view().pending then return false,'No matching pending flight plan revision' end
 local m=self.store:snapshot();local ok,msg=M.clearance(m,data.planId,pose)
 if ok then self:clearIntent();self.faultLatched=false;self.faultReason=nil;self.store:publish(m) end
 return ok,msg
end
function F:changeArrivalHeight(data)
 if self.manualOverride then return false,'Disable manual override first' end
 if self.bootResume or self.holdPending or self.faultLatched or not self:matches(data) then return false,'No matching authorized arrival plan' end
 local m=self.store:snapshot();local ok,msg=M.changeArrivalHeight(m,data)
 if ok then m.planRevision=m.planRevision+1;self:clearIntent();self.store:publish(m) end
 return ok,msg
end
function F:authorizeSearch(data,utc)
 if self.manualOverride then return false,'Disable manual override first' end
 if self.bootResume or self.holdPending or self.faultLatched or not self:matches(data) then return false,'No matching authorized arrival plan' end
 local m=self.store:snapshot();local ok,msg=M.authorizeSearch(m,data,utc)
 if ok then m.planRevision=m.planRevision+1;self:clearIntent();self.store:publish(m) end
 return ok,msg
end
function F:requestHold()
 self.manualOverride=nil
 self:clearIntent();self.holdPending=true
end
function F:hold(pose,reason,clearFault)
 self.manualOverride=nil
 self.progressWatch=nil;self:clearIntent();self.bootResume=false;self.holdPending=false
 if clearFault then self.faultLatched=false;self.faultReason=nil end
 local m=self.store:snapshot();M.hold(m,pose,reason);m.planRevision=nil;m.suspended=nil
 if self.faultLatched then m.phase='FAULT';m.message=self.faultReason end
 self.store:publish(m)
end
function F:ackFault(pose)
 if not self.faultLatched or self.holdPending then return false,'Inget aktuellt fel att kvittera' end
 local saved=self:view().suspended
 self:hold(pose,'Fel kvitterat - håller position',true)
 local m=self.store:snapshot();m.suspended=saved;self.store:publish(m)
 return true,'Fel kvitterat'
end
function F:fault(pose,reason)
 if self.faultLatched then return false end
 local old=self:view();local saved=old.suspended or ((old.dest or old.pending) and X.snapshot(old,true,false,nil,pose and pose.time or os.clock()))
 self.faultLatched=true;self.faultReason=reason;self:hold(pose,reason,false)
 local m=self.store:snapshot();m.suspended=saved or nil;self.store:publish(m);return true
end
function F:prepareFaultResume(pose)
 if self.manualOverride then return nil,'Disable manual override first' end
 if self.faultLatched or self.holdPending or self.bootResume or not self:view().suspended then return nil,'No acknowledged interrupted flight' end
 local m,why=X.restore(self:view().suspended)
 if not m then return nil,why end
 if m.pending then
  local ok,msg=M.clearance(m,m.flightId,pose);if not ok then return nil,msg end
  m.departureMode='direct'
 else
  m.avoidBlocked=nil;m.avoidAttempts=nil
  if m.siteSearch and m.siteSearch.stage=='EXHAUSTED' then m.siteSearch=nil;m.phase='ALIGN' end
  if m.testFlight and m.testFlight.stage=='ABORT' then require('domination_test_flight').returnHome(m,pose,m.testFlight.reason or 'INTERRUPTED') end
  M.resume(m,pose)
 end
 return m
end
function F:checkpointFailed(reason)
 self.faultReason=reason;self:setMessage(reason)
end
local function resetDwell(m)
 m.departSettled=nil;m.alignSince=nil;m.arrivalAlignSince=nil
 m.plateauSince=nil;m.reserveSince=nil;m.reserveReady=nil;m.reserveAvailable=nil;m.departCruising=nil;m.approachPrebrake=nil;m.turnDescent=nil;m.avoid=nil
 m.arrivalAligned=false;m.dwell=nil;m.holdY=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil;m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil
 if m.phase=='WAIT_CAPTAIN_DECISION' then m.phase='ALIGN';m.arrivalDecisionId=nil;m.waitHoldY=nil end
end
local function pauseProgress(self)
 if self.progressWatch then self.progressWatch.leg=nil;self.progressWatch.lastTime=nil end
end
function F:beginRecovery()
 self.manualOverride=nil
 pauseProgress(self);self:clearIntent();local m=self.store:snapshot();resetDwell(m);self.store:publish(m)
end
function F:recover(pose)
 self:clearIntent();local m=self.store:snapshot();resetDwell(m)
 if m.dest and self.bootResume then m.message='Saved flight validated - waiting for fresh radar'
 elseif m.dest then
  if m.testFlight and m.testFlight.stage~='RETURN' then require('domination_test_flight').abort(m,pose,'SENSOR_RECOVERY') end
  if m.phase=='ARRIVED' then self.bootResume=true
  elseif m.phase=='CRUISE' or m.phase=='ALT_HOLD' then m.phase=m.localManeuver and 'ALT_HOLD' or 'REALIGN';m.aligned=false
  elseif m.phase=='DESCEND' then m.phase='ALIGN' end
  m.message='Sensor data restored - revalidating flight'
 elseif m.phase=='HOLD' or m.phase=='FAULT' then m.hold={x=pose.x,y=pose.y,z=pose.z,heading=pose.heading} end
 self.store:publish(m)
end
function F:restoreHold(pose)
 local m=self.store:snapshot();m.hold={x=pose.x,y=pose.y,z=pose.z,heading=pose.heading};self.store:publish(m)
end
function F:resume(pose)
 if not self.bootResume or not self:view().dest or self.faultLatched or self.holdPending then return false,'No saved flight to resume' end
 local m=self.store:snapshot();M.resume(m,pose)
 self:captureTestEvidence(m,pose)
 self.bootResume=false;self:clearIntent();self.store:publish(m)
 return true,'Saved flight cleared to resume'
end
function F:terrainContact(s,result)
 local m=self.store:snapshot()
 if not self:contract().movementAuthorized or result.kind~='terrain' or result.source~='OBSERVED_CONTACT' or not (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN') then return false end
 if m.avoid then return true end
 if not require('domination_avoidance').begin(m,s) then return false end
 self.store:publish(m);return true
end
function F:arrivalLost()
 self:clearIntent();local m=self.store:snapshot()
 m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
 if not m.returning and (m.arrivedAt or m.savedArrived) then
  m.phase='ARRIVED';m.parkedStatus='REVALIDATING';m.message='Parked hold revalidating - descent inhibited'
 else m.phase='ALIGN';m.message='Arrival alignment lost - descent inhibited' end
 self.store:publish(m)
end
local function watchProgress(self,m,s,g)
 local phase=m.phase
 local arrival=phase=='ALIGN' or phase=='DESCEND' or m.arrivalReposition or m.arrivalRecoveryY
 local active=phase=='DEPART' or phase=='REALIGN' or phase=='CRUISE' or phase=='ALT_HOLD' or phase=='ALIGN' or phase=='DESCEND'
 local test=m.testFlight
 if not m.dest or phase=='ARRIVED' then m.arrivalNotSettled=nil;self.progressWatch=nil;return end
 local watch=self.progressWatch
 if not watch or watch.flightId~=m.flightId or watch.planRevision~=m.planRevision then
  watch={flightId=m.flightId,planRevision=m.planRevision};self.progressWatch=watch
 end
 if m.balloonCruise=='FILL' or m.avoid then pauseProgress(self);return end
 if g and g.coastHold and (s.brakeUnavailable or g.radarHoldReason=='RADAR_INCOMPLETE' or g.radarHoldReason=='PHYSICS_UNAVAILABLE') then pauseProgress(self);return end
 if not active or not g or (test and test.stage~='TRANSIT' and test.stage~='RETURN') then
  pauseProgress(self);return
 end
 local leg=arrival and 'arrival' or 'travel'
 local dt=watch.lastTime and s.time-watch.lastTime or 0
 local elapsed=watch.leg==leg and dt>0 and dt<=C.goalTimeout and dt or 0
 watch.leg=leg;watch.lastTime=s.time
 local q=watch[leg]
 local distance=A.norm(s.x-m.dest.x,s.z-m.dest.z)
 local curved=g.curvedApproach and A.finite(g.approachRemaining)
 if curved then distance=g.approachRemaining end
 local heading=arrival and m.arrivalHeading or g.heading
 local turn=A.finite(heading) and math.abs(A.angle(heading,s.heading)) or nil
 local altitude=A.finite(g.y) and math.abs(g.y-s.y) or nil
 if not q or q.elapsed==nil or dt<0 then
  watch[leg]={elapsed=0,distance=distance,curved=not not curved,turn=turn,heading=heading,altitude=altitude,targetY=g.y};return
 end
 local progress=false
 if q.curved~=not not curved then q.distance=distance;q.curved=not not curved end
 if distance<=q.distance-.50 then q.distance=distance;progress=true end
 if not turn or not A.finite(q.heading) or math.abs(A.angle(heading,q.heading))>5 then
  q.turn=turn;q.heading=heading
 elseif q.turn and turn<=q.turn-5 then q.turn=turn;progress=true end
 if not altitude or not A.finite(q.targetY) or math.abs(g.y-q.targetY)>.75 then
  q.altitude=altitude;q.targetY=g.y
 elseif q.altitude and altitude<=q.altitude-.60 then q.altitude=altitude;progress=true end
 q.elapsed=progress and 0 or q.elapsed+elapsed
 local a=m.arrivalAssessment
 local settling=phase=='DESCEND' and g.arrivalAligned and not g.radarHold
  and not g.radarDescentBlocked and not g.seaRecovery and a and a.assessmentStatus=='SAFE'
  and distance<=.35 and turn and turn<=C.arrivalHeadingTolerance
  and altitude and altitude<=.5 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
  and A.finite(s.vyWorld) and math.abs(s.vyWorld)<=C.arrivalAlignVertical and math.abs(s.yawRate or 0)<=C.arrivalYawRate
 if not settling then m.arrivalNotSettled=nil end
 if q.elapsed<(arrival and 120 or 180) then return end
 if settling then
  m.arrivalNotSettled=true;m.message='Arrival position reached - waiting for stable hover'
  if q.elapsed<C.arrivalSettleTimeout then return end
 end
 return {flightId=m.flightId,phase=phase,seconds=q.elapsed,distance=distance,
  reason=settling and 'ARRIVAL_NOT_SETTLED' or m.safetyStatus or m.arrivalBlocker or m.departBlocker or m.reserveReason or 'NO_PROGRESS'}
end
function F:step(pose,gas,diag,now,searchClock)
 if self.manualOverride then return nil end
 if self.bootResume or self.holdPending or self.faultLatched then pauseProgress(self);return nil end
 local m=self.store:snapshot()
 local previous=self:view().dest;local priorTest=self:view().testFlight
 local goal,proposal=M.step(m,pose,gas,diag,now,searchClock)
 self:captureTestEvidence(m,pose)
 local q=m.testFlight
 if priorTest and priorTest.stage~='RETURN' and q and (q.stage=='ABORT' or q.stage=='RETURN' and q.reason~='COMPLETE') then
  local reason=q.reason or 'INTERRUPTED'
  self:fault(pose,'Test: '..reason)
  return V.recoveryGoal(pose,pose.y,true),{flightId=m.flightId,phase=m.phase,test=true,stage=priorTest.stage,reason=reason}
 end
 local stalled=watchProgress(self,m,pose,goal)
 if m.dest and (m.avoidBlocked or m.siteSearch and m.siteSearch.stage=='EXHAUSTED') then
  stalled={flightId=m.flightId,phase=m.phase,reason=m.avoidReason or m.siteSearch and m.siteSearch.reason or 'DETOUR_BLOCKED'}
 end
 if stalled then
  self.store:publish(m);self:fault(pose,'Nödstopp: '..stalled.reason)
  return V.recoveryGoal(pose,pose.y),stalled
 end
 if previous and m.dest and (previous.x~=m.dest.x or previous.z~=m.dest.z) then m.planRevision=m.planRevision+1;self:clearIntent()
 elseif priorTest and m.testFlight and (priorTest.stage~=m.testFlight.stage or priorTest.yawTrial~=m.testFlight.yawTrial) then self:clearIntent() end
 self.store:publish(m);return goal,nil,proposal
end
return F

