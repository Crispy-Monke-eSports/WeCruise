local A=require('domination_math');local C=require('domination_config')
local M={guard=C.guardY,minY=C.minY,minClearance=1,maxClearance=255,clearanceTolerance=0.25}
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local D=require('domination_avoidance');local R=require('domination_radar')
local Landing=require('domination_arrival')
local Search=require('domination_site_search');local Guidance=require('domination_guidance');local Test=require('domination_test_flight');local Path=require('domination_approach_path')
local headings={north=180,south=0,west=270,east=90}
function M.new() return {phase='STANDBY',message='Attitude hold - awaiting destination'} end
function M.validate(d)
 if type(d)~='table' or not finite(d.x) or not finite(d.z) or not finite(d.clearance) then return nil,'Enter finite X Z and clearance' end
 if math.abs(d.x)>29999984 or math.abs(d.z)>29999984 then return nil,'Destination outside operating bounds' end
 if d.clearance<1 or d.clearance>255 then return nil,'Clearance must be 1..255 blocks' end
 local h=d.heading
 if type(h)=='string' then h=h:match('^%s*(.-)%s*$'):lower();h=headings[h] or tonumber(h) end
 if d.heading~=nil and not finite(h) then return nil,'Invalid heading (north/south/west/east)' end
 return {x=d.x,z=d.z,clearance=d.clearance,label=tostring(d.label or 'Destination'):sub(1,48),heading=h and h%360 or nil}
end
-- Planning and authorization are separate. A pending destination never becomes a navigation target.
local Events=require('domination_flight_events')
function M.plan(m,d,s,id)
 if type(id)~='string' or id=='' then return false,'Missing flight plan ID' end
 if m.dest and m.phase~='ARRIVED' then return false,'Flight active; use Hold before planning a new flight' end
 local dest,err=M.validate(d);if not dest then return false,err end
 local fault=m.phase=='FAULT'
 M.hold(m,s)
 m.pending=dest;m.originalTarget=M.validate(dest);m.flightId=id;m.announcements={}
 m.phase=fault and 'FAULT' or 'WAIT_CLEARANCE'
 m.message='Next destination saved - awaiting captain clearance'
 Events.emit(m,'before_departure')
 return true,'Flight planned; departure clearance required'
end
function M.clearance(m,id,s)
 if not m.pending or id~=m.flightId then return false,'No matching pending flight plan' end
 local ok,msg=M.start(m,m.pending,s)
 if not ok then return false,msg end
 m.pending=nil
 return true,'Departure cleared'
end
-- Use a local maneuver only when fresh full-direction observations already
-- establish braking/translation room. Otherwise use ordinary departure.
function M.start(m,d,s)
 local dest,err=M.validate(d);if not dest then return false,err end
 local dx,dz=dest.x-s.x,dest.z-s.z
 D.reset(m,true)
 m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalBlocker=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.parkedStatus=nil;m.arrivalCorrectionY=nil
 m.arrivalNotSettled=nil;m.departCruising=nil;m.departCurve=nil;m.departCurveStatus=nil;m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveRetryAt=nil;m.departCurveComplete=nil;m.departCurveLevel=nil;m.departConcurrentSince=nil;m.departTurnSince=nil;m.departTurnInterrupted=nil;m.approachPrebrake=nil;m.turnDescent=nil;m.turnTransitY=nil;m.approachCurve=nil;m.approachCurveFailed=nil;m.approachCurveCommitted=nil;m.approachExecution=nil;m.approachCurveRecoveryPending=nil;m.realignEscape=nil;m.realignEscapeAttempts=nil;m.realignBlockedSince=nil;m.approachCurveComplete=nil;m.approachPauseHard=nil;m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil;m.approachHeightTime=nil;m.approachCurvePause=nil;m.approachPauseY=nil;m.approachCurveReadySince=nil;m.approachCurveAttempts=nil;m.approachCurveAbortReason=nil;m.approachRejectedAt=nil;m.approachRejectedDistance=nil
 m.effectiveCruiseY=C.cruiseY;m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveReady=nil
 m.savedElapsed=nil;m.savedArrived=nil;m.returning=nil;m.originalTarget=m.originalTarget or M.validate(dest);m.dest=dest;m.hold=nil;m.distanceTotal=A.norm(dx,dz);m.started=s.time
 m.arrivalHeading=dest.heading or (m.distanceTotal>1 and math.deg(math.atan2(dx,dz)) or s.heading)
 local localY=Guidance.localAltitude(s,dest,m.arrivalHeading)
 m.routeMode,m.reverseHeading,m.etaSeconds,m.etaTime=nil,nil,nil,nil
 m.localManeuver=localY~=nil;m.dynamicCruise=nil;m.departTurnHeading=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.departBraking=nil
 if localY then m.effectiveCruiseY=localY
 else local dynamic=Guidance.dynamicAltitude(s,dest);if dynamic then m.effectiveCruiseY=dynamic;m.dynamicCruise=true end end
 m.depart={x=s.x,z=s.z,y=s.y,heading=s.heading};m.departY=math.min(C.guardY,math.max(P.cruise(m),s.y));m.departSettled=nil;m.departRadarHold=nil;m.arrivedAt=nil;m.arrivalY,m.dwell,m.holdY=nil,nil,nil;m.alignSince=nil;m.aligned=false;m.arrivalAlignSince=nil;m.arrivalAligned=false
 m.siteSearch=nil;m.recordingStarted=false;m.routeV2=nil;Path.route(m,s)
 if m.distanceTotal<=1 and Guidance.terrain(s) and R.clearances(s).ready and P.physics(s) and not s.brakeUnavailable then
  m.phase,m.message='ALIGN','Direct arrival - assessing local clearance'
  m.effectiveCruiseY=s.y
 else m.phase,m.message='DEPART','Climb before translation' end
 return true
end
function M.hold(m,s,reason)
 m.routeV2=nil
 m.testFlight=nil;m.arrivalNotSettled=nil;m.departCruising=nil;m.departCurve=nil;m.departCurveStatus=nil;m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveRetryAt=nil;m.departCurveComplete=nil;m.departCurveLevel=nil;m.reserveAvailable=nil;m.approachPrebrake=nil;m.turnDescent=nil;m.turnTransitY=nil;m.approachCurve=nil;m.approachCurveFailed=nil;m.approachCurveCommitted=nil;m.approachExecution=nil;m.approachCurveRecoveryPending=nil;m.realignEscape=nil;m.realignEscapeAttempts=nil;m.realignBlockedSince=nil;m.approachCurveComplete=nil;m.approachPauseHard=nil;m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil;m.approachHeightTime=nil;m.approachCurvePause=nil;m.approachPauseY=nil;m.approachCurveReadySince=nil;m.approachCurveAttempts=nil;m.approachCurveAbortReason=nil;m.approachRejectedAt=nil;m.approachRejectedDistance=nil
 D.reset(m,true)
 m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalBlocker=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.parkedStatus=nil;m.arrivalCorrectionY=nil
 m.effectiveCruiseY=nil;m.localManeuver=nil;m.dynamicCruise=nil;m.departTurnHeading=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.departBraking=nil;m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveReady=nil;m.performance=nil
 m.routeMode,m.reverseHeading,m.etaSeconds,m.etaTime=nil,nil,nil,nil
 m.siteSearch=nil;m.arrivalAssessment=nil;m.arrivalDecisionId=nil;m.arrivalDecisionSerial=nil;m.originalTarget=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 m.departureMode=nil;m.recordingStarted=nil;m.savedElapsed=nil;m.savedArrived=nil;m.returning=nil;m.dest=nil;m.pending=nil;m.flightId=nil;m.announcements=nil;m.started=nil;m.arrivedAt=nil;m.distanceTotal=nil;m.arrivalY=nil;m.dwell=nil;m.arrivalAlignSince=nil;m.arrivalAligned=false
 m.hold=s and {x=s.x,z=s.z,y=s.y,heading=s.heading} or nil
 m.phase,m.message='HOLD',reason or 'Flight cancelled - holding position'
end
function M.changeArrivalHeight(m,data)
 if m.phase~='WAIT_CAPTAIN_DECISION' or not m.dest or not m.arrivalDecisionId or data.arrivalDecisionId~=m.arrivalDecisionId then return false,'Stale arrival decision' end
 local d=M.validate({x=m.dest.x,z=m.dest.z,heading=m.dest.heading,label=m.dest.label,clearance=data.clearance})
 if not d then return false,'Clearance must be 1..255 blocks' end
 m.siteSearch=nil;m.originalTarget=m.originalTarget or M.validate(m.dest);m.dest=d
 m.phase='ALIGN';m.arrivalConflictSince=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.message='Captain selected arrival clearance - reassessing';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil;m.waitHoldY=nil;m.arrivalAssessment=nil;m.arrivalDecisionId=nil;m.arrivalY=nil
 return true,'Arrival clearance updated; safety reassessment required'
end
function M.authorizeSearch(m,data,utc)
 if m.phase~='WAIT_CAPTAIN_DECISION' or not m.dest or not m.arrivalDecisionId or data.arrivalDecisionId~=m.arrivalDecisionId then return false,'Stale arrival decision' end
 local q,why=Search.new(m,utc);if not q then return false,why end
 D.reset(m,true);m.siteSearch=q;m.phase='SEARCH_SITE';m.arrivalDecisionId=nil;m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
 m.localManeuver=nil;m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.message='Alternative site search authorized'
 return true,'Alternative search and arrival authorized'
end
-- Reacquire an already authorized route with a fresh pose and radar.
-- Never restore stale descent permission or rotate during a renewed climb.
function M.resume(m,s)
 if not m.dest then return end
 m.routeV2=nil;Path.route(m,s)
 local resumeTest=m.testFlight and m.testFlight.stage~='RETURN' and Test.resume(m,s)
 D.reset(m)
 local prior=m.phase;local wasReturning=m.returning==true
 if m.savedElapsed then
  m.started=s.time-m.savedElapsed
  if m.savedArrived then m.arrivedAt=s.time end
  m.savedElapsed=nil
 end
 m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveReady=nil;m.reserveSeconds=nil;m.departSettled=nil;m.departRadarHold=nil;m.departCruising=nil;m.departCurve=nil;m.departCurveStatus=nil;m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveRetryAt=nil;m.departCurveComplete=nil;m.departCurveLevel=nil;m.departConcurrentSince=nil;m.departTurnSince=nil;m.departTurnInterrupted=nil;m.approachPrebrake=nil;m.turnDescent=nil;m.turnTransitY=nil;m.approachCurve=nil;m.approachCurveFailed=nil;m.approachCurveCommitted=nil;m.approachExecution=nil;m.approachCurveRecoveryPending=nil;m.realignEscape=nil;m.realignEscapeAttempts=nil;m.realignBlockedSince=nil;m.approachCurveComplete=nil;m.approachPauseHard=nil;m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil;m.approachHeightTime=nil;m.approachCurvePause=nil;m.approachPauseY=nil;m.approachCurveReadySince=nil;m.approachCurveAttempts=nil;m.approachCurveAbortReason=nil;m.approachRejectedAt=nil;m.approachRejectedDistance=nil;m.alignSince=nil;m.aligned=false
 m.arrivalAlignSince=nil;m.arrivalAligned=false;m.dwell=nil;m.holdY=nil;m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil
 m.routeMode,m.reverseHeading,m.etaSeconds,m.etaTime=nil,nil,nil,nil
 local wasLocal=m.localManeuver;local savedApproach=m.approachTransitY;m.localManeuver=nil;m.departTurnHeading=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
 m.savedTestElapsed=nil
 if resumeTest then return end
 if m.siteSearch and m.siteSearch.stage~='COMPLETE' then
  m.phase=m.siteSearch.stage=='SELECTED' and 'ALIGN' or 'SEARCH_SITE';m.arrivalDecisionId=nil;m.message='Revalidating authorized site search';return
 end
 if prior=='WAIT_CAPTAIN_DECISION' then m.phase='ALIGN';m.message='Revalidating previous terrain assessment';m.waitHoldY=nil;m.arrivalDecisionId=nil;m.arrivalConflictSince=nil;return end
 local dist=A.norm(m.dest.x-s.x,m.dest.z-s.z)
 local landing=prior=='ARRIVED' or prior=='DESCEND' or prior=='ALIGN' or wasLocal
 if prior=='ARRIVED' or m.savedArrived then m.savedArrived=true;m.returning=true end
 if m.savedArrived then
  m.phase=wasReturning and 'ALIGN' or 'ARRIVED';m.returning=wasReturning or nil
  m.parkedStatus=wasReturning and 'CORRECTING' or 'REVALIDATING';m.arrivalDecisionId=nil
  m.message=wasReturning and 'Revalidating saved correction' or 'Revalidating parked arrival';return
 end
 local near=dist<=(m.returning and 0.35 or 1)
 if landing and near then
  m.localManeuver=wasLocal and true or nil
  m.phase='ALIGN';m.message='Revalidating saved arrival position'
 else
  local localY=Guidance.localAltitude(s,m.dest,m.arrivalHeading)
  m.localManeuver=localY~=nil
  if localY then m.effectiveCruiseY=localY;m.dynamicCruise=nil elseif wasLocal then m.effectiveCruiseY=C.cruiseY end
  if m.dynamicCruise and not localY and not Guidance.dynamicAltitude(s,m.dest) then m.effectiveCruiseY=C.cruiseY;m.dynamicCruise=nil end
  local routeY=P.cruise(m)
  local course=dist>.1 and math.deg(math.atan2(m.dest.x-s.x,m.dest.z-s.z)) or s.heading
  -- Restore a buffered transit approach only after fresh geometry proves
  -- its complete remaining vertical corridor. Never restore final descent.
  if not m.testFlight and not localY and (prior=='CRUISE' or prior=='ALT_HOLD' or prior=='REALIGN')
   and finite(savedApproach) and Guidance.terrain(s) and s.speed<=C.approachDescentSpeed+.1
   and Guidance.resumeCorridor(s,m.dest,course) then
   local gaps=R.clearances(s)
   local low=math.max(s.radar.surfaceRefY+C.dynamicCruiseBuffer,V.floorY(s)+C.dynamicCruiseBuffer,savedApproach)
   if low<=routeY and s.y>=low-P.departTolerance() and gaps.down>=math.max(0,s.y-low)+C.maneuverMinClearance then
    m.approachTransitY=low;m.approachPrebrake=true;m.phase='ALT_HOLD';m.aligned=true;m.liftHold=nil;m.departBraking=nil
    m.message='Saved buffered approach revalidated';return
   end
  end
  -- A verified en-route restart need not repeat takeoff. Lost evidence
  -- falls back to the original guarded reacquisition.
  if not m.testFlight and not localY and (prior=='CRUISE' or prior=='ALT_HOLD' or prior=='REALIGN')
   and not m.avoidBlocked and math.abs(s.y-routeY)<=P.departTolerance()
   and math.abs(s.vyWorld or 0)<=.25 and s.tilt<2 and math.abs(s.yawRate or 0)<=.5
   and Guidance.resumeCorridor(s,m.dest,course) then
   m.phase='CRUISE';m.aligned=true;m.liftHold=nil;m.departBraking=nil
   m.message='Saved cruise corridor revalidated';return
  end
  m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.departY=math.min(C.guardY,routeY);m.departBraking=(s.speed or 0)>.3 or nil
  m.phase='DEPART';m.message='Reacquiring saved route - climb before rotation'
 end
end
function M.step(m,s,gas,diag,now,searchClock)
 local completed=m.dest and not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local verifiedY=completed and m.arrivalY or nil
 if completed then
  m.phase='ARRIVED';m.arrivalDecisionId=nil
  if m.avoid or m.avoidBlocked then D.reset(m,true) end
  -- Same existing one-block reapproach threshold, not a new flight.
  -- Require observed terrain, complete fresh directional gaps, live physics
  -- and clearance for the entire vertical maneuver before beginning.
  local dist=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if dist>1 and Guidance.terrain(s) and P.physics(s,now) and not s.brakeUnavailable then
   local gaps=R.clearances(s)
   local y=math.max(s.y,s.radar.surfaceRefY+C.takeoffClearance+1,V.floorY(s))
   if gaps.ready and finite(gaps.up) and gaps.up>=5+y-s.y and y<=C.guardY
    and finite(gaps.down) and s.speed<=C.arrivalAlignSpeed and s.tilt<=2 then
    m.savedArrived=true;m.returning=true;m.parkedStatus='CORRECTING';m.phase='ALIGN'
    m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
    m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.localManeuver=nil
    m.arrivalRecoveryY=y;completed=false
   end
  end
 end
 local test=m.testFlight
 if Test.measuring(test) and test.stage~='TRANSIT' and test.stage~='RETURN' and test.stage~='REVALIDATE' then
  m.effectiveCruiseY=test.y
 end
 P.update(m,s,gas,diag,V.floorY(s),now)
 -- A low-route candidate is not a map. If live forward terrain blocks
 -- it, return to the original high route only through a guarded climb.
 if m.dynamicCruise and not m.approachCurve and not m.approachCurvePause and not m.testFlight and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN') then
  local gaps=R.clearances(s);local terrain=false
  for n,h in pairs(s.radar and s.radar.hits or {}) do if n:match('^fore_') and h.kind=='terrain' then terrain=true end end
  local raised=Guidance.terrain(s) and math.min(C.cruiseY,s.radar.surfaceRefY+C.dynamicCruiseBuffer) or P.cruise(m)
  local blocked=terrain and gaps.ready and finite(gaps.fore) and gaps.fore<(gaps.radius or 80)+25+P.stopDistance(s.speed,P.brake(s),C.brakeDelay)
  local nextY=blocked and C.cruiseY or raised
  if nextY>P.cruise(m)+2 and gaps.ready and finite(gaps.up) and gaps.up>nextY-s.y+10 then
   m.dynamicCruise=nextY<C.cruiseY or nil;m.approachCurve=nil;m.approachCurveFailed=nil;m.approachCurveCommitted=nil;m.approachExecution=nil;m.approachCurveRecoveryPending=nil;m.realignEscape=nil;m.realignEscapeAttempts=nil;m.realignBlockedSince=nil;m.approachCurveComplete=nil;m.approachPauseHard=nil;m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil;m.approachHeightTime=nil;m.approachCurvePause=nil;m.approachPauseY=nil;m.approachCurveReadySince=nil;m.approachCurveAttempts=nil;m.approachCurveAbortReason=nil;m.approachRejectedAt=nil;m.approachRejectedDistance=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=nil;m.departTurnHeading=nil;m.effectiveCruiseY=nextY
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.departY=math.max(s.y,nextY)
   m.departCurve=nil;m.departCurveStatus=nil;m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveRetryAt=nil;m.departCurveComplete=nil;m.departCurveLevel=nil;m.departSettled=nil;m.departBraking=true;m.phase='DEPART';m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveReady=nil;D.reset(m)
  end
 end
 local g
 if m.testFlight and m.testFlight.stage~='RETURN' and m.testFlight.stage~='TRANSIT' then g=Test.step(m,s,gas,diag,now) end
 local searchUtc
 if m.siteSearch and m.siteSearch.stage~='COMPLETE' then searchUtc=(searchClock or Search.clock)();g=Search.step(m,s,searchUtc,gas,diag) end
 if not g and not m.siteSearch and m.phase~='WAIT_CAPTAIN_DECISION' and (m.avoid or m.avoidBlocked) then g=D.step(m,s) end
 if not g then g=Guidance.navigate(M,m,s,gas);if not m.siteSearch and not m.localManeuver and not m.arrivalReposition and m.phase~='WAIT_CAPTAIN_DECISION' then g=D.step(m,s,g) or g end end
 if m.avoid or m.avoidBlocked then m.approachCurve=nil end
 if m.liftHold and g and (g.travel or g.alignTurn or m.phase=='DEPART') and not (m.testFlight and not Test.measuring(m.testFlight) and (Test.experimental(m.testFlight.stage) or m.testFlight.stage=='UP' or m.testFlight.stage=='DOWN')) then
  g.x,g.z,g.heading=s.x,s.z,s.heading;g.travel=false;g.fullCruise=false;g.alignTurn=false;g.brakeOnly=true;g.rotationBlocked=true
  m.message=m.performance or 'Lift reserve unavailable'
  if m.phase~='DEPART' then
   -- Keep horizontal motion inhibited until altitude and reserve are both
   -- ready. From above cruise height this requires a vertical way back:
   -- clamping y to the current height would make the release unreachable.
   local recoveringDown=m.reserveReady and s.speed<=.15 and not s.brakeUnavailable
    and not (g.avoidance or g.searchMovement or g.arrivalAligned or g.noTranslate or g.radarHold)
    and finite(g.y) and g.y<s.y and finite(g.descentLimit) and g.descentLimit>0
   if recoveringDown then
    -- Stay below the reserve check's 0.25 b/s settling boundary. The normal
    -- hull, sea-floor and actuator guards still have final say.
    g.descentLimit=math.min(g.descentLimit,.20)
    m.message='Lift reserve restored - descending before continuing'
   else
    g.y=math.max(s.y,g.y or s.y);g.descentLimit=0
   end
  end
 end
 if g and m.siteSearch and m.siteSearch.stage~='COMPLETE' and m.siteSearch.stage~='EXHAUSTED' then
  g.searchOrigin=m.siteSearch.origin;g.searchRadius=m.siteSearch.radius;g.searchValidUntil=s.time+math.max(0,m.siteSearch.deadline-(searchUtc or m.siteSearch.deadline))
 end
 -- Ordinary flight always shares one fast vertical reference and slow
 -- collective offload, including pauses/realignment. This flag grants no
 -- motion authority; the live guard can still revoke climb or descent.
 if g and m.dest and not m.testFlight and not m.siteSearch and not g.recovery and not g.seaRecovery
  and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN' or m.phase=='DESCEND') then
  g.verticalCoordinated=true
 end
 Path.describeRoute(m,s,g)
 local proposal=g
 local proposalPhase=m.phase
 g=V.protect(s,g)
 Path.describeRoute(m,s,g)
 if m.dest and g and (m.phase=='DESCEND' or m.phase=='ARRIVED') and not g.arrivalAligned then m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil end
 -- Only commit completion after the final actuator safety guard has accepted
 -- the goal; otherwise the blackbox could record arrived without its event.
 -- A lateral hold is not itself a failed stationary landing: a dockside
 -- obstacle may prohibit motion without invalidating the vertical clearance.
 -- Require a valid descent/arrival goal, not permission for translation.
 if m.phase=='ARRIVED' and (not g or g.radarDescentBlocked or g.seaRecovery) then
  m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
  m.arrivalBlocker='RADAR_HOLD';m.message='Arrival verification waiting for radar clearance'
 end
 if completed then
  -- Keep mission completion separate from current station-keeping health.
  -- All actuator restrictions above remain effective; no flight is relaunched.
  local settled=m.phase=='ARRIVED' and g and g.arrivalAligned and not g.radarDescentBlocked and not g.seaRecovery
  m.parkedStatus=settled and 'HOLDING' or 'REVALIDATING'
  m.phase='ARRIVED';m.returning=nil;m.arrivalY=m.arrivalY or verifiedY
 elseif m.phase=='ARRIVED' then
  m.parkedStatus='HOLDING'
 elseif m.returning then m.parkedStatus='CORRECTING'
 end
 -- A verified arrival at the test base is an intermediate waypoint.
 -- Retain the same flight ID, recording and audio ledger. No intermediate
 -- ARRIVED checkpoint/event or new operator clearance is published.
 if m.phase=='ARRIVED' and m.testFlight and m.testFlight.stage=='TRANSIT' then
  if Test.atBase(s) and not m.siteSearch then
   local started,recordingStarted=m.started,m.recordingStarted
   local prior=m.testFlight
   local ok=M.start(m,Test.base(),s)
   if ok then
    m.started=started;m.recordingStarted=recordingStarted
    m.testFlight=Test.measuring(prior) and Test.newMeasurement(s) or Test.new(s,prior.remainingOnly,prior.campaignPlan);m.localManeuver=nil;m.effectiveCruiseY=C.cruiseY
    m.departY=math.max(s.y,C.cruiseY);m.message='Testbas nådd - startar test'
    -- The prior arrival goal belongs to the old generation. Publish only
    -- a new, guarded experimental climb goal.
    g=V.protect(s,Test.step(m,s,gas,diag,now))
   else m.testFlight.stage='RETURN';m.testFlight.reason='BASE_START_FAILED' end
  else
   -- An alternate site or nonstandard arrival is not the fixed test area.
   m.testFlight.stage='RETURN';m.testFlight.reason='BASE_UNAVAILABLE'
  end
 end
 if m.phase=='ARRIVED' then m.arrivedAt=m.arrivedAt or s.time;if m.siteSearch then m.siteSearch.stage='COMPLETE' end end
 if m.avoidBlocked then m.safetyStatus='DETOUR_BLOCKED';m.message=m.avoidReason or 'Detour exhausted - holding safely'
 elseif m.avoid then m.safetyStatus='DETOUR_'..m.avoid.stage;m.message='Obstacle avoidance - '..m.avoid.stage
 elseif g and g.radarHold then m.safetyStatus='RADAR_HOLD' else m.safetyStatus=nil end
 -- This is a Core navigation estimate, not positioning authority or client math.
 local target=m.dest and Landing.requestedHeight(s,m.dest.clearance,s.time)
 if target then target=math.max(target,V.floorY(s)) end
 m.etaSeconds=P.remaining(m,s,g,m.arrivalY or target);m.etaTime=m.etaSeconds and s.time or nil
 Events.advance(m,s)
 if m.returning and m.phase=='ARRIVED' then m.returning=nil end
 local ordinary=proposal and m.phase==proposalPhase and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN')
  and not m.testFlight and not m.siteSearch and not m.avoid and not m.avoidBlocked and not m.liftHold and not m.arrivalReposition
  and not proposal.arrivalAligned and not proposal.recovery and not proposal.noTranslate
 return g,ordinary and proposal or nil
end
function M.status(m,s,radar)
 radar=radar or s.radar;local d=m.pending or m.dest;local rem=d and A.norm(d.x-s.x,d.z-s.z) or nil
 local events=Events.audioLedger(m)
 local heading=m.pending and (m.pending.heading or (rem>0.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading)) or m.arrivalHeading
 local search=m.siteSearch;local candidate=search and search.index>0 and search.stage~='COMPLETE' and d or nil
 local effective=d
 if search and search.stage~='SELECTED' and search.stage~='COMPLETE' then effective={x=search.origin.x,z=search.origin.z,label=search.origin.label,heading=search.heading,clearance=search.clearance} end
 local progress=m.distanceTotal and m.distanceTotal>0 and rem and clamp(1-rem/m.distanceTotal,0,1) or 0
 if m.phase=='ARRIVED' then progress=1 end
 return {phase=m.phase,route=m.routeV2,departureMode=m.departureMode,testFlight=m.testFlight,parkedStatus=m.parkedStatus,arrivalNotSettled=m.arrivalNotSettled,message=m.message,destination=d,originalTarget=m.originalTarget,effectiveTarget=effective,candidateTarget=candidate,arrivalAssessment=m.arrivalAssessment,arrivalDecisionId=m.arrivalDecisionId,siteSearch=m.siteSearch,searchLimits=Search.limits(),nextDestination=m.pending,departurePending=m.pending~=nil,flightId=m.flightId,announcements=events,cruiseY=P.cruise(m),requestedCruiseY=C.cruiseY,performance=m.performance,safetyStatus=m.safetyStatus,avoidanceStage=m.avoid and m.avoid.stage,avoidanceAttempt=m.avoidAttempts,avoidanceSide=m.avoid and (m.avoid.side==1 and 'port' or m.avoid.side==-1 and 'starboard' or nil),avoidanceWaypoint=m.avoid and m.avoid.waypoint,departureY=m.phase=='DEPART' and m.departY or nil,departureCurveStatus=m.phase=='DEPART' and m.departCurveStatus or nil,distanceRemaining=rem,totalDistance=m.pending and rem or m.distanceTotal,progress=progress,
 etaSeconds=m.dest and not m.pending and m.phase~='FAULT' and m.phase~='HOLD' and m.etaTime and s.time>=m.etaTime
  and s.time-m.etaTime<=C.goalTimeout and radar and radar.ready and finite(radar.time) and s.time>=radar.time and s.time-radar.time<=1
  and m.etaSeconds or nil,
 elapsed=m.started and (m.arrivedAt or s.time)-m.started or 0,arrivalHeading=heading,arrivalAligned=m.arrivalAligned,arrivalY=m.arrivalY,seaFloorY=V.floorY(s),seaLimitedArrival=m.arrivalY~=nil and math.abs(m.arrivalY-V.floorY(s))<0.0001,groundClearance=radar and radar.kind=='terrain' and radar.clearance or nil,
 radarKind=radar and radar.kind or 'NO RADAR',radarReady=radar and radar.ready or false,radarName=radar and radar.name or nil}
end
return M
