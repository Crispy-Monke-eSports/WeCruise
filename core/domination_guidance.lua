-- Guidance owns local departure and en-route goal construction, not authority or actuator writes.
local A=require('domination_math');local C=require('domination_config')
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local R=require('domination_radar');local L=require('domination_arrival')
local Arrival=require('domination_arrival_guidance');local G={}
local function profile(s,g,arrival)
 g.climbLimit,g.descentLimit=V.limits(s,g.y,arrival);g.vlimit=math.max(g.climbLimit,g.descentLimit);return g
end
function G.localAltitude(s,d,heading)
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
function G.terrain(s)
 local r=s.radar
 return r and r.kind=='terrain' and r.ready and finite(r.clearance) and finite(r.surfaceRefY) and s.tilt<8
end
function G.navigate(M,m,s,gas)
 m.departBlocker=nil;m.arrivalBlocker=nil
 if not m.dest then
  if (m.phase=='HOLD' or m.phase=='FAULT') and not m.hold then m.hold={x=s.x,y=s.y,z=s.z,heading=s.heading} end
  if m.hold then return {x=m.hold.x,z=m.hold.z,y=m.hold.y,heading=m.hold.heading,vlimit=0.3,noTranslate=m.phase=='FAULT',brakeOnly=(m.phase=='HOLD' or m.phase=='WAIT_CLEARANCE') and s.speed>0.6} end
  return nil -- initial standby: attitude and heading only, leave gas settings intact
 end
 local d=m.dest;local dist=A.norm(d.x-s.x,d.z-s.z)
 if m.arrivalReposition then m.localManeuver=nil end
 local g={x=d.x,z=d.z,heading=m.arrivalHeading,vlimit=C.climbSpeed,localManeuver=m.localManeuver or nil}
 local radar=s.radar;local ground=G.terrain(s)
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
  if a.assessmentStatus~='SAFE' then return Arrival.waitDecision(m,s,a) end
  m.phase='ALIGN';m.arrivalDecisionId=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 end
 local parked=C.fixedRadarLayout and not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local centerOK,centerReason=true,nil
 if C.fixedRadarLayout then centerOK,centerReason=R.arrivalEvidence(s,d.clearance,M.clearanceTolerance,seaLimited) end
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
 return Arrival.step(M,m,s,g,d,dist,radar,ground,floor,target,seaLimited,validTarget,gap,parked,centerOK,centerReason)
end
return G
