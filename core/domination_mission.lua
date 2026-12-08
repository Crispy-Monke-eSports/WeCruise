local A=require('domination_math');local C=require('domination_config')
local M={guard=C.guardY,minY=C.minY,minClearance=1,maxClearance=255,clearanceTolerance=0.25}
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local D=require('domination_avoidance');local R=require('domination_radar')
local L=require('domination_arrival');local Search=require('domination_site_search')
local headings={north=180,south=0,west=270,east=90}
local function profile(s,g,arrival)
 g.climbLimit,g.descentLimit=V.limits(s,g.y,arrival);g.vlimit=math.max(g.climbLimit,g.descentLimit);return g
end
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
local function announce(m,event)
 if not m.flightId then return end
 m.announcements=m.announcements or {}
 for _,name in ipairs(m.announcements) do if name==event then return end end
 m.announcements[#m.announcements+1]=event
end
function M.plan(m,d,s,id)
 if type(id)~='string' or id=='' then return false,'Missing flight plan ID' end
 if m.dest and m.phase~='ARRIVED' then return false,'Flight active; use Hold before planning a new flight' end
 local dest,err=M.validate(d);if not dest then return false,err end
 local fault=m.phase=='FAULT'
 M.hold(m,s)
 m.pending=dest;m.originalTarget=M.validate(dest);m.flightId=id;m.announcements={}
 m.phase=fault and 'FAULT' or 'WAIT_CLEARANCE'
 m.message='Next destination saved - awaiting captain clearance'
 announce(m,'before_departure')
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
local function localAltitude(s,d,heading)
 if not C.fixedRadarLayout or not s.radar or s.radar.kind~='terrain' or not finite(s.radar.surfaceRefY) then return nil end
 local dx,dz=d.x-s.x,d.z-s.z;local distance=A.norm(dx,dz)
 if distance<=1 or distance>C.localManeuverDistance or math.abs(A.angle(heading,s.heading))>C.localManeuverHeading then return nil end
 if math.abs(A.angle(math.deg(math.atan2(dx,dz)),s.heading))>C.localManeuverCone then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.down) or not finite(gaps.up) then return nil end
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not finite(gaps[n]) or gaps[n]<10+distance then return nil end
 end
 local y=math.max(s.y,s.radar.surfaceRefY+C.takeoffClearance+1,V.floorY(s))
 if y>=C.cruiseY or gaps.up<5+y-s.y then return nil end
 return y
end
function M.start(m,d,s)
 local dest,err=M.validate(d);if not dest then return false,err end
 local dx,dz=dest.x-s.x,dest.z-s.z
 D.reset(m,true)
 m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalBlocker=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.parkedStatus=nil;m.arrivalCorrectionY=nil
 m.effectiveCruiseY=C.cruiseY;m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reserveReady=nil
 m.savedElapsed=nil;m.savedArrived=nil;m.returning=nil;m.originalTarget=m.originalTarget or M.validate(dest);m.dest=dest;m.hold=nil;m.distanceTotal=A.norm(dx,dz);m.started=s.time
 m.arrivalHeading=dest.heading or (m.distanceTotal>0.1 and math.deg(math.atan2(dx,dz)) or s.heading)
 local localY=localAltitude(s,dest,m.arrivalHeading)
 m.localManeuver=localY~=nil;if localY then m.effectiveCruiseY=localY end
 m.depart={x=s.x,z=s.z,y=s.y,heading=s.heading};m.departY=math.min(C.guardY,math.max(P.cruise(m),s.y));m.departSettled=nil;m.departRadarHold=nil;m.arrivedAt=nil;m.arrivalY,m.dwell,m.holdY=nil,nil,nil;m.alignSince=nil;m.aligned=false;m.arrivalAlignSince=nil;m.arrivalAligned=false
 m.siteSearch=nil;m.recordingStarted=false
 m.phase,m.message='DEPART','Climb before translation';return true
end
function M.hold(m,s,reason)
 D.reset(m,true)
 m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalBlocker=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.parkedStatus=nil;m.arrivalCorrectionY=nil
 m.effectiveCruiseY=nil;m.localManeuver=nil;m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reserveReady=nil;m.performance=nil
 m.siteSearch=nil;m.arrivalAssessment=nil;m.arrivalDecisionId=nil;m.arrivalDecisionSerial=nil;m.originalTarget=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 m.recordingStarted=nil;m.savedElapsed=nil;m.savedArrived=nil;m.returning=nil;m.dest=nil;m.pending=nil;m.flightId=nil;m.announcements=nil;m.started=nil;m.arrivedAt=nil;m.distanceTotal=nil;m.arrivalY=nil;m.dwell=nil;m.arrivalAlignSince=nil;m.arrivalAligned=false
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
 if not C.fixedRadarLayout or m.phase~='WAIT_CAPTAIN_DECISION' or not m.dest or not m.arrivalDecisionId or data.arrivalDecisionId~=m.arrivalDecisionId then return false,'Stale arrival decision' end
 local q,why=Search.new(m,utc);if not q then return false,why end
 D.reset(m,true);m.siteSearch=q;m.phase='SEARCH_SITE';m.arrivalDecisionId=nil;m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
 m.localManeuver=nil;m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.message='Alternative site search authorized'
 return true,'Alternative search and arrival authorized'
end
local function waitDecision(m,s,a)
 if a.requiresCaptain then
  local radarTime=a.radarTime
  if not m.arrivalConflictRadarTime or not finite(radarTime) or radarTime<m.arrivalConflictRadarTime or radarTime-m.arrivalConflictRadarTime>1.01 then
   m.arrivalConflictSince=s.time
  end
  m.arrivalConflictSince=m.arrivalConflictSince or s.time
  m.arrivalConflictRadarTime=radarTime
 else m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil end
 local confirmed=a.requiresCaptain and finite(a.radarTime) and a.radarTime-m.arrivalConflictSince>=C.arrivalConflictDwell
 if confirmed and not m.arrivalDecisionId then
  m.arrivalDecisionSerial=(m.arrivalDecisionSerial or 0)+1
  m.arrivalDecisionId=(m.flightId or 'flight')..':'..m.arrivalDecisionSerial
 end
 if not confirmed then m.arrivalDecisionId=nil end
 m.phase=confirmed and 'WAIT_CAPTAIN_DECISION' or 'ALIGN';m.arrivalAssessment=a;m.arrivalBlocker=a.reason
 m.message=(confirmed and 'Arrival needs captain decision: ' or 'Holding for automatic arrival reassessment: ')..a.reason
 m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.arrivalY=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil
 m.waitHoldY=m.waitHoldY or math.min(C.guardY,s.y+math.max(0,-s.vyWorld)*2)
 return {x=s.x,z=s.z,y=math.max(s.y,m.waitHoldY),heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
end
local function terrain(s)
 local r=s.radar
 return r and r.kind=='terrain' and r.ready and finite(r.clearance) and finite(r.surfaceRefY) and s.tilt<8
end
local function navigate(m,s,gas)
 m.departBlocker=nil;m.arrivalBlocker=nil
 if not m.dest then
  if (m.phase=='HOLD' or m.phase=='FAULT') and not m.hold then m.hold={x=s.x,y=s.y,z=s.z,heading=s.heading} end
  if m.hold then return {x=m.hold.x,z=m.hold.z,y=m.hold.y,heading=m.hold.heading,vlimit=0.3,noTranslate=m.phase=='FAULT',brakeOnly=(m.phase=='HOLD' or m.phase=='WAIT_CLEARANCE') and s.speed>0.6} end
  return nil -- initial standby: attitude and heading only, leave gas settings intact
 end
 local d=m.dest;local dist=A.norm(d.x-s.x,d.z-s.z)
 if m.arrivalReposition then m.localManeuver=nil end
 local g={x=d.x,z=d.z,heading=m.arrivalHeading,vlimit=C.climbSpeed,localManeuver=m.localManeuver or nil}
 local radar=s.radar;local ground=terrain(s)
 local terrainTarget=ground and radar.surfaceRefY+d.clearance or nil
 local floor=V.floorY(s)
 local target=terrainTarget and math.max(terrainTarget,floor) or nil
 local seaLimited=terrainTarget and terrainTarget<=floor or false
 if C.fixedRadarLayout then
  local requested=L.requestedHeight(s,d.clearance,s.time)
  seaLimited=requested~=nil and requested<floor
  target=requested and math.max(requested,floor) or nil
 end
 local validTarget=target and target<=M.guard and target>=M.minY and target>=floor
 -- Sea-floor arrival is evaluated by absolute height, not the distance to the seabed.
 -- Keep the normal radar, XY/Z, heading, rate and stability gates.
 local gap=ground and (seaLimited and s.y-floor or radar.clearance-d.clearance) or nil
 if C.fixedRadarLayout then gap=target and s.y-target or nil end
 if m.phase=='WAIT_CAPTAIN_DECISION' then
  local a=L.assess(s,d,m.arrivalHeading,s.time)
  if a.assessmentStatus~='SAFE' then return waitDecision(m,s,a) end
  m.phase='ALIGN';m.arrivalDecisionId=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 end
 local parked=C.fixedRadarLayout and not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local centerOK,centerReason=true,nil
 if C.fixedRadarLayout then centerOK,centerReason=R.arrivalEvidence(s,d.clearance,M.clearanceTolerance,seaLimited) end
 local function atHeight(tolerance)
  return validTarget and s.y>=floor and math.abs(gap)<=tolerance
 end
 -- Small parked deviations are handled without relaunching the route.
 -- Major displacement may initiate a guarded return in M.step, using
 -- the original clearance and flight identity; no new departure approval.
 if parked then
  if not ground or not R.clearances(s).ready or dist>1 or math.abs(A.angle(m.arrivalHeading,s.heading))>C.arrivalPrecisionHeading then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
   m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil
   m.arrivalBlocker='PARKED_HOLD';m.message='Arrival disturbed - holding parked ship safely'
   return {x=s.x,z=s.z,heading=s.heading,y=math.max(s.y,floor,ground and target or s.y),brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
  end
  -- No reverse/cruise/realignment state can re-enter flight after arrival.
  if m.phase~='ARRIVED' and m.phase~='DESCEND' then m.phase='ALIGN' end
 end
 if m.phase=='DEPART' then
  local clearance=ground and radar.clearance>=C.takeoffClearance
  local canDepart=clearance or (radar and radar.ready and radar.kind=='NO RETURN' and (s.y-m.depart.y>=C.takeoffRise or (finite(radar.range) and radar.range>=C.takeoffClearance)))
  if not C.requireRadarDeparture and s.y-m.depart.y>=C.takeoffRise then canDepart=true end
  -- Hold the departure heading and XZ until the full vertical climb has settled.
  -- Small yaw corrections are stabilization, never navigation toward the destination.
  local radarOK=not C.requireRadarDeparture or (radar and radar.ready and (ground or radar.kind=='NO RETURN'))
  if radarOK then m.departRadarHold=nil end
  local blocker
  if not radarOK then blocker='RADAR'
  elseif not canDepart then blocker='CLEARANCE'
  elseif math.abs(s.y-m.departY)>P.departTolerance() then blocker='ALTITUDE'
  elseif math.abs(s.vyWorld)>0.25 then blocker='VERTICAL_SPEED'
  elseif s.tilt>=2 then blocker='TILT'
  elseif math.abs(s.yawRate)>0.5 then blocker='YAW_RATE'
  elseif math.abs(A.angle(m.depart.heading,s.heading))>C.alignExit then blocker='HEADING'
  elseif s.speed>0.3 then blocker='HORIZONTAL_SPEED'
  elseif not gas or not gas.ready then blocker='GAS'
  elseif C.fixedRadarLayout and not m.reserveReady then blocker='LIFT_RESERVE' end
  local settled=not blocker
  m.departBlocker=blocker or 'DWELL'
  m.departSettled=settled and (m.departSettled or s.time) or nil
  if m.departSettled and s.time-m.departSettled>=2 then
   m.phase=dist<=1 and 'ALIGN' or m.localManeuver and 'ALT_HOLD' or 'REALIGN';m.message='Climb complete - aligning';m.departBlocker=nil
  else
   g.x,g.z,g.heading=m.depart.x,m.depart.z,m.depart.heading
   g.y=m.departY
   if not radarOK then m.departRadarHold=m.departRadarHold or math.min(m.departY,s.y);g.y=m.departRadarHold;m.message='Waiting for downward radar'
   elseif settled then m.message='Settling at cruise altitude'
   else m.message='Climbing vertically to cruise altitude' end
   g.departureSettling=C.fixedRadarLayout and radarOK and canDepart and math.abs(s.y-m.departY)<=P.departTolerance()
   g.preferGas500=false;return profile(s,g,false)
  end
 end
 -- REALIGN is departure/reacquisition, distinct from arrival ALIGN.
 local course=dist>0.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading
 local courseError=math.abs(A.angle(course,s.heading))
 if m.localManeuver and (m.phase=='ALT_HOLD' or m.phase=='CRUISE') then
  local h=math.rad(m.depart.heading)
  local along=(d.x-s.x)*math.sin(h)+(d.z-s.z)*math.cos(h)
  if dist<=1 and s.speed<.3 then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil
  elseif dist>C.localManeuverDistance or (dist>1 and along<-.35) then
   -- Drift outside the certified forward maneuver: reacquire normally.
   m.localManeuver=nil;g.localManeuver=nil;m.effectiveCruiseY=C.cruiseY
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.departY=math.min(C.guardY,math.max(s.y,C.cruiseY));m.departSettled=nil
   m.phase='DEPART';m.message='Local maneuver exceeded bounds - reacquiring route'
   g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=m.departY;g.brakeOnly=true;return profile(s,g,false)
  else
   m.phase='ALT_HOLD';m.message='Local forward/lateral maneuver'
   g.heading=m.depart.heading;g.y=P.cruise(m);g.travel=false;g.fullCruise=false
   g.speedLimit=C.localManeuverSpeed;g.precisionDriveLimit=C.localManeuverRPM
   return profile(s,g,false)
  end
 end
 -- For a short overshoot behind the bow at cruise height, preserve heading
 -- rather than starting a 180-degree turn. If the fast guard loses permission,
 -- it brakes; the next planner iteration can fall back to ordinary reapproach.
 if C.fixedRadarLayout and not parked and not m.liftHold and not m.arrivalReposition and not m.avoid and not m.avoidBlocked
  and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN')
  and dist>.35 and dist<=C.reverseCorrectionDistance then
  local reverseGoal={x=d.x,z=d.z,y=P.cruise(m),heading=m.arrivalHeading,
   reverseCorrection=true,reverseCruiseY=P.cruise(m),speedLimit=C.reverseCorrectionSpeed,
   precisionDriveLimit=C.reverseCorrectionRPM}
  if R.reverseAllowed(s,reverseGoal,R.clearances(s)) then
   m.phase='ALT_HOLD';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
   m.message='Short reverse correction at cruise altitude'
   return profile(s,reverseGoal,false)
  end
  -- If reverse is unsuitable at cruise altitude and the destination is
  -- behind us, use the normal guarded turn/reapproach rather than stalling
  -- with an unreachable backwards setpoint. Never do this at landing height.
  if dist>1 and courseError>90 and math.abs(s.y-P.cruise(m))<=C.reverseCorrectionAltitude and s.speed<=.3 then
   m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=P.cruise(m);m.alignSince=nil;m.aligned=false
  end
 end
 if (m.phase=='CRUISE' or m.phase=='ALT_HOLD') and dist>18 and courseError>C.alignEnter then
  m.phase='REALIGN';m.alignSince=nil;m.aligned=false;m.approachHeading=nil
 end
 local approachDistance=m.arrivalReposition and .35 or 1
 local approachY=m.arrivalRepositionY or P.cruise(m)
 if m.phase=='REALIGN' then
  if dist<=approachDistance and s.speed<0.3 then m.phase='ALIGN';m.alignSince=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil
  else
   local safe=courseError<=C.alignExit and math.abs(s.yawRate)<=0.5 and s.tilt<2
   -- Already aligned departure can start without an unnecessary stationary dwell.
   if safe then m.alignSince=m.alignSince or s.time else m.alignSince=nil end
   if safe and (m.alignSince and s.time-m.alignSince>=C.alignSettle or (not m.aligned and courseError<0.1 and math.abs(s.yawRate)<0.1)) then
    m.phase='CRUISE';m.aligned=true;m.alignSince=nil
   else
    g.heading=course;g.y=approachY;g.alignTurn=true;g.brakeOnly=true;g.preferGas500=false
    m.message='Aligning for cruise - braking translation'
    if ground and radar.clearance<C.minTravelClearance then
     g.heading=s.heading;g.alignTurn=false;g.y=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance));m.alignSince=nil
     m.message='Low clearance - climb before turning'
    end
    return profile(s,g,false)
   end
  end
 end
 if m.phase=='CRUISE' or m.phase=='ALT_HOLD' then
  if dist>approachDistance or s.speed>0.3 then
   local approachingCeiling=s.y+math.max(0,s.vyWorld)*C.ceilingBrake>=approachY-1
   m.phase=approachingCeiling and 'ALT_HOLD' or 'CRUISE'
   m.message=approachingCeiling and 'Cruise with altitude control' or 'Adaptive cruise'
   g.y=approachY;g.travel=true;g.fullCruise=not m.arrivalReposition;g.cruiseAltitudeHold=not m.arrivalReposition;g.preferGas500=false
   if m.arrivalReposition then g.heading=course;g.speedLimit=.35;g.precisionDriveLimit=24
   elseif C.fixedRadarLayout then
    -- Do not turn toward final docking heading during horizontal approach.
    -- Near the target a bearing to the target becomes noisy; hold the
    -- already achieved course until translation is settled.
    if dist<=C.approachHeadingLockDistance then
     m.approachHeading=m.approachHeading or s.heading;g.heading=m.approachHeading
    else m.approachHeading=nil;g.heading=course end
   end
   if ground and radar.clearance<C.minTravelClearance then
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.travel=false;g.fullCruise=false;g.brakeOnly=true
    g.y=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance));m.message='Low clearance - climb before travel'
   end
   return profile(s,g,false)
  end
  m.phase='ALIGN';m.arrivalReposition=nil;m.arrivalRepositionY=nil
 end
 g.arrivalX,g.arrivalZ,g.arrivalHeading=d.x,d.z,m.arrivalHeading
 local headingError=math.abs(A.angle(m.arrivalHeading,s.heading))
 local headingOK=math.abs(A.angle(m.arrivalHeading,s.heading))<=C.arrivalHeadingTolerance and math.abs(s.yawRate)<=C.arrivalYawRate
 local poseOK=validTarget and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
 -- Small final corrections can be made near the ground; substantial movement
 -- or a target behind the ship needs a vertical-only climb and reapproach.
 if C.fixedRadarLayout and not parked then
  local gaps=R.clearances(s)
  -- Sub-block error behind the bow is a precision correction, not a
  -- reason to climb and turn the entire ship through 180 degrees.
  local reposition=dist>C.arrivalPrecisionDistance
  local large=reposition or headingError>C.arrivalPrecisionHeading
  if m.arrivalRecoveryY or (ground and gaps.ready and gaps.down and gaps.down<C.takeoffClearance and large) then
   if not m.arrivalRecoveryY then m.arrivalRecoveryY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1)) end
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
   if ground and gaps.ready and gaps.down and gaps.down>=C.takeoffClearance and math.abs(s.vyWorld)<=C.arrivalAlignVertical then
    m.arrivalRecoveryY=nil
    if reposition then m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1));m.alignSince=nil;m.aligned=false end
   else
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=math.max(s.y,m.arrivalRecoveryY);g.brakeOnly=true;g.rotationBlocked=true;g.arrivalRecovery=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
    m.arrivalBlocker='MANEUVER_HEIGHT';m.message='Climbing vertically for safe arrival corrections';return g
   end
   if m.arrivalReposition then
    g.heading=s.heading;g.x,g.z=s.x,s.z;g.y=math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1);g.brakeOnly=true;g.rotationBlocked=true;g.arrivalRecovery=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
    m.message='Reapproaching arrival position';return g
   end
  elseif ground and reposition and gaps.ready and gaps.down and gaps.down>=C.takeoffClearance then
   m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1));m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.alignSince=nil;m.aligned=false
   g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=s.y;g.brakeOnly=true;g.rotationBlocked=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
   m.message='Reapproaching arrival position';return g
  end
 end
 if C.fixedRadarLayout and headingOK and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2 then
  local a=L.assess(s,d,m.arrivalHeading,s.time);m.arrivalAssessment=a
  if a.assessmentStatus~='SAFE' then
   if parked then
    -- A completed flight is historical fact, not a new clearance request.
    -- Inhibit descent and revalidate the existing hold without a captain dialog.
    m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
    m.arrivalBlocker=a.reason;m.message='Parked arrival - waiting for safe observations'
    m.arrivalDecisionId=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil
    return {x=s.x,z=s.z,y=math.max(s.y,floor),heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
   end
   return waitDecision(m,s,a)
  end
  m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil;m.waitHoldY=nil;m.arrivalDecisionId=nil
  -- The recorded stationary terrain produced a .86-block oscillating
  -- arrival target during descent. Raise immediately on new terrain evidence;
  -- permit lowering only at a bounded rate, never below the live safe bound.
  local rawY=a.approvedArrivalY
  local dt=m.arrivalCommandTime and clamp(s.time-m.arrivalCommandTime,0,1) or 0
  target=math.max(rawY,(m.arrivalCommandY or rawY)-C.arrivalTargetLowerRate*dt)
  m.arrivalCommandY=target;m.arrivalCommandTime=s.time
  a.commandedArrivalY=target;a.commandedCenterClearance=d.clearance+target-a.requestedArrivalY
  seaLimited=a.seaLimited==true
  gap=s.y-target;validTarget=target<=M.guard and target>=floor
  poseOK=validTarget and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
  centerOK,centerReason=R.arrivalEvidence(s,a.commandedCenterClearance,M.clearanceTolerance,false)
 else m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil end
 if C.fixedRadarLayout then g.arrivalPrecision=ground and dist<=C.arrivalPrecisionDistance and headingError<=C.arrivalPrecisionHeading end
 -- Pause the sink at a fixed height while correcting the sub-block error.
 -- Hysteresis prevents a correction/descent cycle at the dwell boundary.
 if C.fixedRadarLayout and not parked and g.arrivalPrecision and headingOK and poseOK and m.arrivalAssessment and m.arrivalAssessment.assessmentStatus=='SAFE' then
  if dist>C.arrivalCorrectionEnter and (m.arrivalAligned or m.phase=='DESCEND' or m.phase=='ALIGN') then
   m.arrivalCorrectionY=m.arrivalCorrectionY or math.max(target,s.y+math.max(0,-s.vyWorld)*2)
  end
  if m.arrivalCorrectionY and dist<=C.arrivalCorrectionExit and s.speed<=C.arrivalCorrectionSettleSpeed and math.abs(s.vyWorld)<=C.arrivalAlignVertical then m.arrivalCorrectionY=nil end
  if m.arrivalCorrectionY then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
   g.y=math.max(floor,target,m.arrivalCorrectionY);g.climbLimit=.35;g.descentLimit=0;g.vlimit=.35
   g.alignmentHold=true;g.arrivalCorrection=true;g.arrivalAligned=false
   m.arrivalBlocker='POSITION_CORRECTION';m.message='Precision correction at arrival height';return g
  end
 else m.arrivalCorrectionY=nil end
 if m.phase=='ARRIVED' and m.arrivalAligned and headingOK and poseOK and atHeight(0.6) and centerOK then
  m.arrivalY=target;g.y=target;g.vlimit=C.arrivalHoldLimit;g.climbLimit=C.arrivalHoldLimit;g.descentLimit=math.min(C.arrivalHoldLimit,C.descentFinal);g.arrivalAligned=true;g.arrivalClearance=d.clearance;if C.fixedRadarLayout then g.arrivalRequestedY=target end
  m.message=seaLimited and 'Holding arrival at sea-level limit' or 'Holding arrival position';return g
 end
 -- Gate descent on continuous final heading and stationary horizontal position. A loss
 -- of heading/radar/position invalidates the permission, including after ARRIVED.
 if not headingOK or not poseOK then m.arrivalAligned=false;m.arrivalAlignSince=nil end
 if not m.arrivalAligned and headingOK and poseOK and math.abs(s.vyWorld)<=C.arrivalAlignVertical then
  m.arrivalAlignSince=m.arrivalAlignSince or s.time
  if s.time-m.arrivalAlignSince>=C.arrivalAlignDwell then m.arrivalAligned=true end
 elseif not m.arrivalAligned then m.arrivalAlignSince=nil end
 if not m.arrivalAligned then
  m.phase='ALIGN';m.dwell=nil
  m.holdY=m.holdY or (s.y+math.max(0,-s.vyWorld)*2)
  -- Hold a fixed altitude instead of ratcheting the target upward after
  -- each bounce. A small settling correction is allowed only above a fresh,
  -- known maneuver clearance, never as an unauthorized landing descent.
  g.y=clamp(math.max(m.holdY,s.y),C.minY,C.guardY);g.vlimit=0.35;g.climbLimit=0.35;g.descentLimit=0
  if C.fixedRadarLayout then
   g.alignmentHold=true
   local gaps=R.clearances(s)
   if gaps.ready and finite(gaps.down) and s.y>m.holdY and gaps.down>=C.takeoffClearance+(s.y-m.holdY) then
    g.y=clamp(math.max(m.holdY,floor),C.minY,C.guardY);g.descentLimit=C.descentNear
   end
  end
  g.travel=false;g.alignTurn=ground and radar.clearance>=C.takeoffClearance and not g.arrivalPrecision or false
  g.arrivalAligned=false
  m.arrivalBlocker=not validTarget and 'RADAR' or not headingOK and 'HEADING/YAW' or dist>1 and 'POSITION' or s.speed>C.arrivalAlignSpeed and 'HORIZONTAL_SPEED' or s.tilt>2 and 'TILT' or math.abs(s.vyWorld)>C.arrivalAlignVertical and 'VERTICAL_SPEED' or 'ALIGN_DWELL'
  m.message=not validTarget and 'Waiting for valid terrain radar' or not headingOK and 'Aligning final heading - descent inhibited' or 'Holding for stable arrival alignment'
  return g
 end
 m.phase,m.message='DESCEND',seaLimited and 'Controlled arrival - sea-level limit' or 'Controlled arrival';m.holdY=nil;m.arrivalY=target
 g.y=target;g.arrivalAligned=true;g.arrivalClearance=d.clearance;if C.fixedRadarLayout then g.arrivalRequestedY=target end
 profile(s,g,true)
 -- Slow correction upwards when below requested arrival height.
 g.climbLimit=math.min(g.climbLimit,C.descentNear)
 g.vlimit=math.max(g.climbLimit,g.descentLimit)
 local measuredOK=finite(radar.measured) and (seaLimited and radar.measured>=d.clearance-M.clearanceTolerance or not seaLimited and math.abs(radar.measured-d.clearance)<=M.clearanceTolerance)
 if C.fixedRadarLayout then
  local localGap=m.arrivalAssessment and m.arrivalAssessment.observedHullClearance
  measuredOK=finite(localGap) and localGap>=C.arrivalHullClearance-M.clearanceTolerance
 end
 local settled=atHeight(M.clearanceTolerance) and measuredOK and centerOK
  and math.abs(s.vyWorld)<=0.06 and dist<=0.35 and s.speed<=0.10 and math.abs(A.angle(m.arrivalHeading,s.heading))<=1.5
  and math.abs(s.yawRate)<=0.25 and s.tilt<=C.arrivalTilt and math.abs(s.pitchRate)<=C.arrivalRate and math.abs(s.rollRate)<=C.arrivalRate
 m.arrivalBlocker=not atHeight(M.clearanceTolerance) and 'HEIGHT' or not measuredOK and 'RADAR_MEASURED' or not centerOK and centerReason or math.abs(s.vyWorld)>.06 and 'VERTICAL_SPEED' or dist>.35 and 'POSITION' or s.speed>.10 and 'HORIZONTAL_SPEED' or math.abs(s.yawRate)>.25 and 'YAW_RATE' or (s.tilt>C.arrivalTilt or math.abs(s.pitchRate)>C.arrivalRate or math.abs(s.rollRate)>C.arrivalRate) and 'ATTITUDE' or 'ARRIVAL_DWELL'
 m.dwell=settled and (m.dwell or s.time) or nil
 if C.fixedRadarLayout and atHeight(M.clearanceTolerance) and not centerOK then
  m.message='Arrival not confirmed - '..tostring(centerReason)
 end
 local requiredDwell=C.fixedRadarLayout and C.arrivalVerifiedDwell or C.arrivalDwell
 if m.dwell and s.time-m.dwell>=requiredDwell then m.phase,m.message='ARRIVED',seaLimited and 'Holding arrival at sea-level limit' or 'Holding arrival position' end
 return g
end
-- Reacquire an already authorized route with a fresh pose and radar.
-- Never restore stale descent permission or rotate during a renewed climb.
function M.resume(m,s)
 if not m.dest then return end
 D.reset(m)
 local prior=m.phase;local wasReturning=m.returning==true
 if m.savedElapsed then
  m.started=s.time-m.savedElapsed
  if m.savedArrived then m.arrivedAt=s.time end
  m.savedElapsed=nil
 end
 m.departSettled=nil;m.departRadarHold=nil;m.alignSince=nil;m.aligned=false
 m.arrivalAlignSince=nil;m.arrivalAligned=false;m.dwell=nil;m.holdY=nil;m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil
 m.approachHeading=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil
 local wasLocal=m.localManeuver;m.localManeuver=nil
 if m.siteSearch and m.siteSearch.stage~='COMPLETE' then
  m.phase=m.siteSearch.stage=='SELECTED' and 'ALIGN' or 'SEARCH_SITE';m.arrivalDecisionId=nil;m.message='Revalidating authorized site search';return
 end
 if prior=='WAIT_CAPTAIN_DECISION' then m.phase='ALIGN';m.message='Revalidating previous terrain assessment';m.waitHoldY=nil;m.arrivalDecisionId=nil;m.arrivalConflictSince=nil;return end
 local dist=A.norm(m.dest.x-s.x,m.dest.z-s.z)
 local landing=prior=='ARRIVED' or prior=='DESCEND' or prior=='ALIGN' or wasLocal
 if prior=='ARRIVED' or m.savedArrived then m.savedArrived=true;m.returning=true end
 if C.fixedRadarLayout and m.savedArrived then
  m.phase=wasReturning and 'ALIGN' or 'ARRIVED';m.returning=wasReturning or nil
  m.parkedStatus=wasReturning and 'CORRECTING' or 'REVALIDATING';m.arrivalDecisionId=nil
  m.message=wasReturning and 'Revalidating saved correction' or 'Revalidating parked arrival';return
 end
 local near=dist<=(m.returning and 0.35 or 1)
 local headingOK=math.abs(A.angle(m.arrivalHeading,s.heading))<=C.arrivalHeadingTolerance
 if landing and near and (headingOK or C.fixedRadarLayout) then
  m.localManeuver=wasLocal and true or nil
  m.phase='ALIGN';m.message='Revalidating saved arrival position'
 else
  local localY=localAltitude(s,m.dest,m.arrivalHeading)
  m.localManeuver=localY~=nil
  if localY then m.effectiveCruiseY=localY elseif wasLocal then m.effectiveCruiseY=C.cruiseY end
  m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.departY=math.min(C.guardY,C.fixedRadarLayout and P.cruise(m) or math.max(P.cruise(m),s.y))
  m.phase='DEPART';m.message='Reacquiring saved route - climb before rotation'
 end
end
function M.step(m,s,gas,diag,now)
 local completed=C.fixedRadarLayout and m.dest and not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local verifiedY=completed and m.arrivalY or nil
 if completed then
  m.phase='ARRIVED';m.arrivalDecisionId=nil
  if m.avoid or m.avoidBlocked then D.reset(m,true) end
  -- Same existing one-block reapproach threshold, not a new flight.
  -- Require observed terrain, complete fresh directional gaps, live physics
  -- and clearance for the entire vertical maneuver before beginning.
  local dist=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if dist>1 and terrain(s) and P.physics(s,now) and not s.brakeUnavailable then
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
 P.update(m,s,gas,diag,V.floorY(s),now)
 local g
 local searchUtc
 if m.siteSearch and m.siteSearch.stage~='COMPLETE' then searchUtc=Search.clock();g=Search.step(m,s,searchUtc,gas,diag) end
 if not g and not m.siteSearch and m.phase~='WAIT_CAPTAIN_DECISION' and (m.avoid or m.avoidBlocked) then g=D.step(m,s) end
 if not g then g=navigate(m,s,gas);if not m.siteSearch and not m.localManeuver and not m.arrivalReposition and m.phase~='WAIT_CAPTAIN_DECISION' then g=D.step(m,s,g) or g end end
 if C.fixedRadarLayout and m.liftHold and g and (g.travel or g.alignTurn or m.phase=='DEPART') then
  g.x,g.z,g.heading=s.x,s.z,s.heading;g.travel=false;g.fullCruise=false;g.alignTurn=false;g.brakeOnly=true;g.rotationBlocked=true
  if m.phase~='DEPART' then g.y=math.max(s.y,g.y or s.y);g.descentLimit=0 end
  m.message=m.performance or 'Lift reserve unavailable'
 end
 if g and m.siteSearch and m.siteSearch.stage~='COMPLETE' and m.siteSearch.stage~='EXHAUSTED' then
  g.searchOrigin=m.siteSearch.origin;g.searchRadius=m.siteSearch.radius;g.searchValidUntil=s.time+math.max(0,m.siteSearch.deadline-(searchUtc or m.siteSearch.deadline))
 end
 g=V.protect(s,g)
 if C.fixedRadarLayout and m.dest and g and (m.phase=='DESCEND' or m.phase=='ARRIVED') and not g.arrivalAligned then m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil end
 -- Only commit completion after the final actuator safety guard has accepted
 -- the goal; otherwise the blackbox could record arrived without its event.
 -- A lateral hold is not itself a failed stationary landing: a dockside
 -- obstacle may prohibit motion without invalidating the vertical clearance.
 -- Require a valid descent/arrival goal, not permission for translation.
 if m.phase=='ARRIVED' and C.fixedRadarLayout and (not g or g.radarDescentBlocked or g.seaRecovery) then
  m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
  m.arrivalBlocker='RADAR_HOLD';m.message='Arrival verification waiting for radar clearance'
 end
 if completed then
  -- Keep mission completion separate from current station-keeping health.
  -- All actuator restrictions above remain effective; no flight is relaunched.
  local settled=m.phase=='ARRIVED' and g and g.arrivalAligned and not g.radarDescentBlocked and not g.seaRecovery
  m.parkedStatus=settled and 'HOLDING' or 'REVALIDATING'
  m.phase='ARRIVED';m.returning=nil;m.arrivalY=m.arrivalY or verifiedY
 elseif C.fixedRadarLayout and m.phase=='ARRIVED' then
  m.parkedStatus='HOLDING'
 elseif C.fixedRadarLayout and m.returning then m.parkedStatus='CORRECTING'
 end
 if m.phase=='ARRIVED' then m.arrivedAt=m.arrivedAt or s.time;if m.siteSearch then m.siteSearch.stage='COMPLETE' end end
 if m.avoidBlocked then m.safetyStatus='DETOUR_BLOCKED';m.message=m.avoidReason or 'Detour exhausted - holding safely'
 elseif m.avoid then m.safetyStatus='DETOUR_'..m.avoid.stage;m.message='Obstacle avoidance - '..m.avoid.stage
 elseif C.fixedRadarLayout and g and g.radarHold then m.safetyStatus='RADAR_HOLD' else m.safetyStatus=nil end
 if m.dest and m.flightId and not m.returning and not m.savedArrived then
  -- Announce departure only once the authorized departure procedure can run.
  if m.phase~='DEPART' or not C.requireRadarDeparture or (s.radar and s.radar.ready) then announce(m,'departure') end
  local remaining=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if not m.avoid and not m.avoidBlocked and m.distanceTotal>2000 and remaining<=1000 and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN') then announce(m,'before_arrival') end
  if m.phase=='DESCEND' then announce(m,'descent') end
  if m.phase=='ARRIVED' then announce(m,'arrival') end
 end
 if m.returning and m.phase=='ARRIVED' then m.returning=nil end
 return g
end
function M.status(m,s,radar)
 radar=radar or s.radar;local d=m.pending or m.dest;local rem=d and A.norm(d.x-s.x,d.z-s.z) or nil
 local events={};for i,name in ipairs(m.announcements or {}) do events[i]=name end
 local heading=m.pending and (m.pending.heading or (rem>0.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading)) or m.arrivalHeading
 local search=m.siteSearch;local candidate=search and search.index>0 and search.stage~='COMPLETE' and d or nil
 local effective=d
 if search and search.stage~='SELECTED' and search.stage~='COMPLETE' then effective={x=search.origin.x,z=search.origin.z,label=search.origin.label,heading=search.heading,clearance=search.clearance} end
 local progress=m.distanceTotal and m.distanceTotal>0 and rem and clamp(1-rem/m.distanceTotal,0,1) or 0
 if m.phase=='ARRIVED' then progress=1 end
 return {phase=m.phase,parkedStatus=m.parkedStatus,message=m.message,destination=d,originalTarget=m.originalTarget,effectiveTarget=effective,candidateTarget=candidate,arrivalAssessment=m.arrivalAssessment,arrivalDecisionId=m.arrivalDecisionId,siteSearch=m.siteSearch,searchLimits=Search.limits(),nextDestination=m.pending,departurePending=m.pending~=nil,flightId=m.flightId,announcements=events,cruiseY=P.cruise(m),requestedCruiseY=C.cruiseY,performance=m.performance,safetyStatus=m.safetyStatus,avoidanceStage=m.avoid and m.avoid.stage,avoidanceAttempt=m.avoidAttempts,avoidanceSide=m.avoid and (m.avoid.side==1 and 'port' or m.avoid.side==-1 and 'starboard' or nil),avoidanceWaypoint=m.avoid and m.avoid.waypoint,departureY=m.phase=='DEPART' and m.departY or nil,distanceRemaining=rem,totalDistance=m.pending and rem or m.distanceTotal,progress=progress,
 etaSeconds=d and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='DEPART') and s.speed>0.5 and rem/s.speed or nil,
 elapsed=m.started and (m.arrivedAt or s.time)-m.started or 0,arrivalHeading=heading,arrivalAligned=m.arrivalAligned,arrivalY=m.arrivalY,seaFloorY=V.floorY(s),seaLimitedArrival=m.arrivalY~=nil and math.abs(m.arrivalY-V.floorY(s))<0.0001,groundClearance=radar and radar.kind=='terrain' and radar.clearance or nil,
 radarKind=radar and radar.kind or 'NO RADAR',radarReady=radar and radar.ready or false,radarName=radar and radar.name or nil}
end
return M
