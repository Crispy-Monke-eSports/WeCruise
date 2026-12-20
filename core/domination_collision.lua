

local A=require('domination_math');local C=require('domination_config')
local P=require('domination_performance');local E=require('domination_environment');local G=require('domination_geometry')
local L=require('domination_arrival');local Motion=P.motionPolicy;local K={}

function K.arrivalPrecision(s,g,gaps)
 if not g.arrivalPrecision or g.travel or g.alignTurn or g.avoidance or g.noTranslate or g.recovery or g.seaRecovery or g.brakeOnly then return false end
 if not A.finite(g.arrivalX) or not A.finite(g.arrivalZ) or not A.finite(g.arrivalHeading) then return false end
 local r=s.radar
 local localDown=gaps.localDown or gaps.down
 return r and r.kind=='terrain' and gaps.ready and localDown and localDown>=C.arrivalPrecisionGap
  and A.norm(g.arrivalX-s.x,g.arrivalZ-s.z)<=C.arrivalPrecisionDistance
  and math.abs(A.angle(g.arrivalHeading,s.heading))<=C.arrivalPrecisionHeading
  and math.max(s.speed,s.motionBounds and s.motionBounds.speed or 0)<=C.arrivalAlignSpeed
  and math.max(math.abs(s.vyWorld),s.motionBounds and math.max(s.motionBounds.up,s.motionBounds.down) or 0)<=C.arrivalAlignVertical
  and s.tilt<=C.arrivalTilt and math.max(math.abs(s.yawRate),s.motionBounds and s.motionBounds.yaw or 0)<=C.arrivalYawRate
end
function K.reverseAllowed(s,g,gaps)
 if not g.reverseCorrection or g.travel or g.alignTurn or g.brakeOnly
  or g.avoidance or g.noTranslate or g.recovery or g.seaRecovery or g.arrivalAligned
  or not A.finite(g.reverseCruiseY) or not A.finite(g.x) or not A.finite(g.z)
  or not A.finite(g.heading) or not A.finite(s.pressure) or s.pressure<C.pressureMin
  or not P.physics(s) or s.brakeUnavailable then return false end
 local distance=A.norm(g.x-s.x,g.z-s.z)
 local along=P.body(s,g.x-s.x,g.z-s.z)
 if distance<=.35 or distance>C.reverseCorrectionDistance or along>=-distance*math.cos(math.rad(C.reverseCorrectionCone))
  or math.abs(s.y-g.reverseCruiseY)>C.reverseCorrectionAltitude
  or math.abs(A.angle(g.heading,s.heading))>3 or math.abs(s.vyWorld)>.25 or s.tilt>=2
  or math.abs(s.yawRate)>.25 or s.speed>C.reverseCorrectionSpeed+.10 then return false end
 if not gaps.ready or not gaps.radius or not gaps.down or gaps.down<C.reverseCorrectionClearance or not gaps.up or gaps.up<6 then return false end
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not A.finite(gaps[n]) or gaps[n]<gaps.radius+10 then return false end
 end
 local forward=P.body(s,s.vxWorld or 0,s.vzWorld or 0)
 local rear=math.max(0,-forward)
 local stop=P.stopDistance(rear,P.brake(s,false,'aft'),C.brakeDelay)
 return gaps.aft>=gaps.radius+10+distance+stop
end
function K.turnRequirements(s,heading,gaps,buffer)
 local radius=gaps.radius or 80;local r=s.radar;local dynamic={}
 local signed=A.angle(heading,s.heading)
 local yaw=math.max(math.abs(s.yawRate or 0),s.motionBounds and s.motionBounds.yaw or 0)
 local rate=math.max(yaw,math.min(C.alignRate,math.abs(signed)/math.max(.1,C.alignReaction)))
 local yawStop=rate*C.alignReaction+rate*rate/(2*math.max(.1,C.alignAccel*P.factor(s)))
 local sweep=G.yawSweep(s,math.min(0,signed)-yawStop,math.max(0,signed)+yawStop)
 local observed={}
 for n in pairs(G.layout) do
  local group=G.group(n);local row=r and r.readings and r.readings[n]
  if not row or not A.finite(row.raw) or (row.kind~='terrain' and row.kind~='NO RETURN') then dynamic[group]=true
  else observed[group]=true end
 end
 local margins={}
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  margins[n]=buffer+(sweep and s.tilt<2 and observed[n] and not dynamic[n] and sweep[n] or radius)
 end
 return margins,sweep,math.min(90,math.abs(signed)+yawStop),dynamic
end
local function advisory(s,g)
 local safe={};for k,v in pairs(g) do safe[k]=v end
 safe.radarSpeedLimit=nil;safe.axisLimits=nil;safe.sweepMargins=nil;safe.sweepSpeedLimit=nil;safe.sweepSpeedLimited=nil;safe.approachAbortReason=nil
 safe.radarHoldReason=nil;safe.radarClimbBlocked=nil;safe.radarDescentBlocked=nil;safe.emergencyBrake=false
 safe.speedLimit=g.speedLimit or 1000000
 local lift=P.lift(s) or P.lift(s,true)
 if g.transitGlide and lift and lift.headroom<P.reserveRequired(s,false)+2 then
  safe.transitDescent=nil;safe.transitGlide=nil;safe.descentLimit=0;safe.y=math.max(s.y,safe.y or s.y)
 end
 local r=s.radar;local f,l=P.body(s,s.vxWorld or 0,s.vzWorld or 0)
 local velocity={fore=f,aft=-f,port=l,starboard=-l,up=s.vyWorld or 0,down=-(s.vyWorld or 0)}
 local contacts,kinds={},{};local _,_,radius=G.envelope(s)
 for n,row in pairs(r and r.readings or {}) do
  local axis=G.group(n);local src=axis=='down' and (r.downSource or r) or r
  if velocity[axis] and (row.kind=='terrain' or row.kind=='ship') and A.finite(row.raw) and A.finite(row.clearance)
   and A.finite(src.time) and s.time>=src.time and s.time-src.time<=1 and A.finite(src.x) and A.finite(src.y) and A.finite(src.z) then
   local moved=A.norm(s.x-src.x,s.y-src.y,s.z-src.z)
   local age=math.max(C.radarCacheTicks/C.simulationTicksPerSecond,row.cacheAgeBound or 0)
   local gap=row.clearance-moved-math.max(0,velocity[axis])*age
   if gap<(contacts[axis] or math.huge) then contacts[axis]=gap;kinds[axis]=row.kind end
  end
 end
 local turn=math.abs(A.angle(g.heading or s.heading,s.heading));local sweep
 if radius and turn>2 and (contacts.fore or contacts.aft or contacts.port or contacts.starboard) then
  sweep=G.yawSweep(s,math.min(0,A.angle(g.heading,s.heading)),math.max(0,A.angle(g.heading,s.heading)))
 end
 local threat,threatGap,threatStop,limited,standOff
 safe.sinkRisk=nil
 if g.cruiseClearance then
  local gaps=E.clearances(s)
  local floor=gaps.ready and gaps.down and s.y-gaps.down+C.dynamicCruiseBuffer or s.y
  if not gaps.fore or contacts.fore and contacts.fore<C.dynamicCruiseLookahead then floor=math.max(floor,s.y) end
  safe.y=math.max(safe.y,math.min(C.guardY,floor))
  if safe.y>s.y and g.y<=s.y and gaps.up and gaps.up>5 then safe.climbLimit=C.climbSpeed end
  if safe.y>=s.y then safe.descentLimit=0
  else safe.descentLimit=math.min(safe.descentLimit or 0,C.transitSinkMax) end
 end
 local caps={fore=1000000,aft=1000000,port=1000000,starboard=1000000}
 for _,axis in ipairs({'fore','aft','port','starboard','up','down'}) do
  local gap=contacts[axis]
  if gap then
   local v=math.max(0,velocity[axis]);local vertical=axis=='up' or axis=='down'
   local decel=vertical and (axis=='up' and C.climbBrake or C.descentBrake)*P.factor(s) or P.navigationBrake(s,true,axis)
   local stop=P.stopDistance(v,decel,vertical and 1 or C.brakeDelay)
   if vertical then
    local cap=P.stopSpeed(gap-2,decel,1)
    if axis=='up' then safe.climbLimit=math.min(safe.climbLimit or C.climbSpeed,cap);safe.radarClimbBlocked=cap==0 or nil;if cap==0 then safe.y=math.min(s.y,safe.y or s.y) end
    else safe.sinkRisk=v>.05 and gap<=stop+2 or nil;safe.descentLimit=math.min(safe.descentLimit or C.descentNear,cap);safe.radarDescentBlocked=cap==0 or nil;if cap==0 then safe.y=math.max(s.y,safe.y or s.y) end end
   else
    caps[axis]=P.stopSpeed(gap-5,P.navigationBrake(s,false,axis),C.brakeDelay);limited=axis
    if axis=='fore' then
     safe.radarSpeedLimit=caps.fore;safe.speedLimit=math.min(safe.speedLimit,caps.fore)
     if gap<=5 or kinds.fore=='ship' and gap<=20 then standOff=true end
    end
    if not threat and v>.05 and gap<=stop+2 then threat,threatGap,threatStop=axis,gap,stop+2 end
    if not threat and sweep and sweep[axis] and gap<=sweep[axis] and math.abs(s.yawRate or 0)>.25 then threat,threatGap,threatStop=axis,gap,sweep[axis] end
   end
  end
 end
 if limited then safe.axisLimits=caps end
 if (g.curvedApproach or g.advisoryResourceHold) and lift and lift.headroom<=0 and not P.transientLiftEstimate(s,lift) and not threat then
  safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.curvedApproach=nil;safe.transitDescent=nil;safe.climbTransit=nil;safe.advisoryHold=true;safe.advisoryResourceHold=true
  safe.brakeOnly=true;safe.coastHold=true;safe.rotationBlocked=true;safe.radarHold=true;safe.x,safe.z,safe.heading,safe.y=s.x,s.z,s.heading,s.y;safe.descentLimit=0
  safe.radarHoldReason='LIFT_RESERVE_LOW';safe.safetyResult={level='LIMITED',reason=safe.radarHoldReason,action='SERVICE_STOP_RESOURCE',source='OBSERVED_LIFT'}
  return safe
 end
 if threat then
  safe.noTranslate=nil;safe.coastHold=nil;safe.advisoryHold=true;safe.radarHold=true;safe.emergencyBrake=true;safe.brakeOnly=true;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.rotationBlocked=true;safe.curvedApproach=nil;safe.transitDescent=nil;safe.climbTransit=nil
  safe.x,safe.z,safe.heading,safe.y=s.x,s.z,s.heading,s.y;safe.descentLimit=0
  safe.radarHoldReason='CONFIRMED_CONTACT_'..threat:upper()
  safe.safetyResult={level='EMERGENCY',axis=threat,reason=safe.radarHoldReason,action='EMERGENCY_STOP',available=threatGap,required=threatStop,velocity=math.max(0,velocity[threat]),kind=kinds[threat],source='OBSERVED_CONTACT'}
 elseif standOff or g.advisoryHold then
  safe.advisoryHold=true;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.curvedApproach=nil;safe.radarHold=true;safe.brakeOnly=true;safe.coastHold=true;safe.noTranslate=true;safe.rotationBlocked=true
  safe.radarHoldReason=standOff and 'OBSERVED_CONTACT_STANDOFF' or 'CONTACT_CLEARED'
  safe.safetyResult={level='LIMITED',reason=safe.radarHoldReason,action='COAST_UNTIL_NEXT_GOAL',source='OBSERVED_CONTACT'}
 else
  safe.safetyResult={level=limited and 'LIMITED' or 'NORMAL',axis=limited,reason=limited and 'OBSERVED_CONTACT' or 'ADVISORY_TRANSIT',action=limited and 'LIMIT_AXIS' or 'FOLLOW_GOAL',source='OBSERVED_CONTACT'}
 end
 return safe
end
local function maneuverCoast(s,g,reason)
 local hold={};for k,v in pairs(g) do hold[k]=v end
 hold.maneuverCoast=true;hold.advisoryHold=true;hold.coastHold=true;hold.noTranslate=true;hold.brakeOnly=true;hold.rotationBlocked=true
 hold.travel=false;hold.arrivalAligned=false;hold.arrivalPrecision=nil;hold.arrivalSideRPM=nil;hold.reverseAuthorized=false;hold.localTranslation=nil;hold.overlapBrake=nil;hold.overlapTurn=nil;hold.descentLimit=0
 local safe=advisory(s,hold)
 local gaps=E.clearances(s);safe.radarDescentBlocked=true
 if not A.finite(gaps.up) or gaps.up<=4+P.stopDistance(math.max(0,s.vyWorld or 0,s.motionBounds and s.motionBounds.up or 0),C.climbBrake*P.factor(s),1) then
  safe.radarClimbBlocked=true;safe.climbLimit=0;safe.y=math.min(s.y,safe.y or s.y)
 end
 if not safe.emergencyBrake then safe.radarHoldReason=reason or 'MANEUVER_REVALIDATING';safe.safetyResult.reason=safe.radarHoldReason;safe.safetyResult.action='COAST_REVALIDATE' end
 return safe
end
local function headroom(s)
 local up=E.clearances(s).up
 return up and math.min(up,C.guardY-s.y)>4+P.stopDistance(math.max(0,s.vyWorld or 0,s.motionBounds and s.motionBounds.up or 0),C.climbBrake*P.factor(s),C.ceilingBrake)
end
local function protect(s,g)
 if not g then return g end
 if g.maneuverCoast then return maneuverCoast(s,g,g.radarHoldReason) end
 if g.balloonFill and not g.seaRecovery and not g.recovery and not g.arrivalAligned then
  local safe=advisory(s,g)
  safe.balloonFillBlocked=not headroom(s) or safe.radarClimbBlocked or nil
  if safe.balloonFillBlocked then safe.radarClimbBlocked=true;safe.climbLimit=0;safe.y=math.min(safe.y or s.y,s.y) end
  return safe
 end
 if g.measurementStage and (g.measurementRetry or s.brakeUnavailable or not P.physics(s) or not E.clearances(s).ready) then
  local hold={};for k,v in pairs(g) do hold[k]=v end
  hold.measurementRetry=true;hold.advisoryHold=true;hold.brakeOnly=true;hold.noTranslate=true;hold.coastHold=true;hold.rotationBlocked=true;hold.descentLimit=0
  return advisory(s,hold)
 end
 if P.advisoryTransit(g) or g.recoveryFillOnly and g.radarAdvisory and g.advisoryHold then return advisory(s,g) end
 local r=s.radar;local gaps=E.clearances(s)
 local f,p,t,u,low,b=gaps.fore,gaps.port,gaps.starboard,gaps.up,gaps.down,gaps.aft
 local safe={};for k,v in pairs(g) do safe[k]=v end
 safe.turnSideAuthorized=nil;safe.arrivalSideRPM=nil;safe.axisLimits=nil;safe.safetyResult=nil;safe.sweepSpeedLimit=nil;safe.sweepSpeedLimited=nil
 if not g.radarHold then safe.radarHoldReason=nil end
 local brake=P.stopDistance
 local motion=s.motionBounds or {}
 local speed=math.max(s.speed or 0,motion.speed or 0);local vy=s.vyWorld or 0;local yaw=math.max(math.abs(s.yawRate or 0),motion.yaw or 0)
 local upSpeed=math.max(0,vy,motion.up or 0);local downSpeed=math.max(0,-vy,motion.down or 0)
 local heading=g.heading or s.heading
 if g.travel and not g.curvedApproach and not g.avoidance and not g.brakeOnly and A.norm(g.x-s.x,g.z-s.z)>18 then heading=math.deg(math.atan2(g.x-s.x,g.z-s.z)) end
 local turn=math.abs(A.angle(heading,s.heading))>2 or g.alignTurn or yaw>.5
 local radius=gaps.radius or 80
 local limit=10+brake(speed,P.brake(s,true),C.brakeDelay)
 for n,hit in pairs(r and r.hits or {}) do
  if G.group(n)=='fore' and hit.kind=='ship' then limit=math.max(limit,radius+25+brake(speed,P.brake(s),C.brakeDelay)) end
 end
 local hullLow=G.lowest(s)
 local upLimit=4+brake(upSpeed,C.climbBrake*P.factor(s),1)
 if f then
  local a=P.brake(s)
  local allForeClear=r and r.readings~=nil
  if allForeClear then for n in pairs(G.layout) do if G.group(n)=='fore' then
   local row=r.readings[n];if not row or row.kind~='NO RETURN' then allForeClear=false;break end
  end end end
  local margin=C.avoidEnabled and g.travel and not allForeClear and radius+25 or 10
  safe.forwardStoppingMargin=margin
  local radarLimit=P.stopSpeed(f-margin,a,C.brakeDelay)
  local fullCruise=g.travel and (g.fullCruise or g.curvedApproach) and not g.avoidance and not g.brakeOnly and not g.recovery and not g.seaRecovery
  safe.speedLimit=math.min(safe.speedLimit or math.huge,radarLimit,fullCruise and math.huge or C.referenceSpeed*math.sqrt(P.factor(s)))
  safe.radarSpeedLimit=radarLimit
 end
 local turnAngle=math.abs(A.angle(heading,s.heading))
 local turnMargins,sweep,sweepAngle,dynamic
 local rotating=false
 if turn or g.curvedApproach then
  turnMargins,sweep,sweepAngle,dynamic=K.turnRequirements(s,heading,gaps,5)
  for _,n in ipairs({'fore','aft','port','starboard'}) do
   if not A.finite(gaps[n]) or gaps[n]<turnMargins[n] then rotating=true end
  end
 end
 local vx,vz=s.vxWorld or 0,s.vzWorld or 0
 local longitudinal,lateral=P.body(s,vx,vz)
 local rearward=math.max(0,-longitudinal,motion.aft or 0)
 local forward=math.max(0,longitudinal,motion.fore or 0)
 local portSpeed=math.max(0,lateral,motion.port or 0)
 local starboardSpeed=math.max(0,-lateral,motion.starboard or 0)
 local precision=K.arrivalPrecision(s,g,gaps)
 safe.reverseAuthorized=false
 local reverse=K.reverseAllowed(s,g,gaps)
 if reverse then
  safe.reverseAuthorized=true
  safe.speedLimit=math.min(safe.speedLimit or math.huge,C.reverseCorrectionSpeed)
  safe.precisionDriveLimit=C.reverseCorrectionRPM
 end
 if precision then
  safe.speedLimit=math.min(safe.speedLimit or math.huge,C.arrivalPrecisionSpeed)
  safe.precisionDriveLimit=C.arrivalPrecisionRPM
  local correctionDistance=A.norm(g.arrivalX-s.x,g.arrivalZ-s.z)
  if correctionDistance>.5 and low and low>=C.minTravelClearance and speed<C.arrivalPrecisionSpeed
   and not turn and f and p and t and b and math.min(f,p,t,b)>=10+correctionDistance then
   safe.precisionDriveLimit=math.min(C.precisionMax,C.arrivalPrecisionRPM+math.ceil((correctionDistance-.5)*24))
  end
  if g.arrivalCorrection and correctionDistance>.20 and low and low>=C.takeoffClearance and speed<C.arrivalPrecisionSpeed
   and not turn and not s.brakeUnavailable and P.physics(s) and f and p and t and b and math.min(f,p,t,b)>=10+correctionDistance then
   safe.arrivalSideRPM=128
  end
  local along=P.body(s,g.arrivalX-s.x,g.arrivalZ-s.z)
  local dist=A.norm(g.arrivalX-s.x,g.arrivalZ-s.z)
  local matches=A.finite(g.x) and A.finite(g.z) and A.norm(g.x-g.arrivalX,g.z-g.arrivalZ)<.01
  if matches and along<-.02 and b and b>=10+dist+brake(rearward,P.brake(s,false,'aft'),C.brakeDelay) then safe.reverseAuthorized=true end
 end
 local localBlocked=false
 if g.localTranslation then
  local dist=A.norm(g.x-s.x,g.z-s.z)
  local maneuverYaw=yaw;local window=s.windowAngular and s.windowAngular[2];local body=s.bodyEvidence
  if yaw>.5 and A.finite(window) and A.finite(s.poseAngularY) and math.abs(window-s.poseAngularY)<.15 and math.abs(s.yawRate-s.poseAngularY)<.15 and (not body or body.angularAgreement==true) then
   maneuverYaw=math.max(math.abs(window),math.abs(s.poseAngularY),math.abs(s.yawRate))
  end
  localBlocked=not g.localManeuver or g.travel or g.alignTurn or g.noTranslate or g.brakeOnly or not gaps.ready or not P.physics(s) or s.brakeUnavailable
   or dist>C.localManeuverDistance or speed>C.localManeuverSpeed+.10 or math.abs(A.angle(g.heading,s.heading))>C.localManeuverHeading
   or math.abs(vy)>.25 or s.tilt>=2 or maneuverYaw>.5 or not low or low<C.minTravelClearance or not u or u<upLimit
  local forward,side=P.body(s,g.x-s.x,g.z-s.z)
  local along,across=P.body(s,s.vxWorld or 0,s.vzWorld or 0)
  local needs={fore=math.max(0,forward)+brake(math.max(0,along),P.brake(s,false,'fore'),C.brakeDelay),
   aft=math.max(0,-forward)+brake(math.max(0,-along),P.brake(s,false,'aft'),C.brakeDelay),
   port=math.max(0,side)+brake(math.max(0,across),P.brake(s,false,'port'),C.brakeDelay),
   starboard=math.max(0,-side)+brake(math.max(0,-across),P.brake(s,false,'starboard'),C.brakeDelay)}
  for n,need in pairs(needs) do
   if not A.finite(gaps[n]) or gaps[n]<10+need then localBlocked=true end
  end
  if not localBlocked then
   local forwardGap=forward>=0 and f or b
   local sideGap=side>=0 and p or t
   safe.forwardManeuverSpeed=P.stopSpeed(math.min(math.abs(forward),forwardGap-10),P.brake(s),C.brakeDelay)
   safe.sideManeuverSpeed=P.stopSpeed(math.min(math.abs(side),sideGap-10),P.brake(s,false,'side'),C.brakeDelay)
   safe.reverseAuthorized=true
   if not turn and forward<=0 then limit=10+brake(math.max(0,along),P.brake(s,true),C.brakeDelay) end
   safe.speedLimit=math.min(g.speedLimit or math.huge,C.localManeuverSpeed)
   safe.precisionDriveLimit=math.min(safe.precisionDriveLimit or C.localManeuverRPM,C.localManeuverRPM)
  end
 end
 local searchBlocked=false
 if g.testOrigin then
  local o=g.testOrigin;local r=g.testRadius
  if type(o)~='table' or o.x~=433 or o.z~=63 or r~=1200 or A.norm(s.x-o.x,s.z-o.z)+brake(speed,P.brake(s),C.brakeDelay)>=r or A.norm(g.x-o.x,g.z-o.z)>r then searchBlocked=true end
 end
 if g.searchOrigin then
  local o=g.searchOrigin;local r=g.searchRadius
  if type(o)~='table' or not A.finite(o.x) or not A.finite(o.z) or not A.finite(r) or r>C.searchRadius or r<=0 or not A.finite(g.searchValidUntil) or s.time>=g.searchValidUntil or A.norm(s.x-o.x,s.z-o.z)>r or A.norm(g.x-o.x,g.z-o.z)>r then
   searchBlocked=true
  else
   local dist=A.norm(s.x-o.x,s.z-o.z)
   local outward=dist>.01 and ((s.x-o.x)*vx+(s.z-o.z)*vz)/dist or speed
   if outward>0 and dist+brake(speed,P.brake(s),C.brakeDelay)>=r then searchBlocked=true end
   safe.speedLimit=math.min(safe.speedLimit or math.huge,C.searchSpeed)
   safe.precisionDriveLimit=math.min(safe.precisionDriveLimit or C.searchRPM,C.searchRPM)
  end
  if searchBlocked then
   safe.descentLimit=0;safe.arrivalAligned=false;safe.radarDescentBlocked=true;safe.y=math.max(s.y,safe.y or s.y)
  end
 end
 if g.searchMovement then
  local origin=g.searchOrigin;local dist=A.norm(g.x-s.x,g.z-s.z)
  searchBlocked=searchBlocked or type(origin)~='table' or not A.finite(g.searchRadius) or g.searchRadius>C.searchRadius or A.norm(s.x-origin.x,s.z-origin.z)>g.searchRadius or A.norm(g.x-origin.x,g.z-origin.z)>g.searchRadius
   or not low or low<C.takeoffClearance or math.abs(A.angle(g.heading,s.heading))>C.arrivalHeadingTolerance or speed>C.searchSpeed+.1
  for _,gap in ipairs({'fore','aft','port','starboard'}) do if not A.finite(gaps[gap]) or gaps[gap]<10+dist+brake(speed,P.brake(s),C.brakeDelay) then searchBlocked=true end end
  if not searchBlocked then safe.reverseAuthorized=true;safe.speedLimit=math.min(safe.speedLimit or math.huge,C.searchSpeed);safe.precisionDriveLimit=C.searchRPM end
 end
 local concurrentBlocked=false
 local departLift=P.lift(s)
 local departRetained=g.climbTransit and speed>.1 and P.lift(s,true)
 departRetained=departRetained and departRetained.quality=='RETAINED' and departRetained.headroom>0 and departRetained or nil
 if g.departureTurn or g.transitDescent or g.climbTransit then
  concurrentBlocked=not gaps.ready or not low or low<C.maneuverMinClearance or not u or u<upLimit or s.tilt>=C.maneuverSoftTilt
  for _,n in ipairs({'fore','aft','port','starboard'}) do
   if not A.finite(gaps[n]) or gaps[n]<(g.curvedApproach and turnMargins and turnMargins[n]+5 or radius+10) then concurrentBlocked=true end
  end
  if g.transitDescent then
   local glide=g.transitGlide and not g.curvedApproach and g.travel and g.fullCruise and not g.alignTurn
    and not g.avoidance and not g.arrivalAligned and not g.testStage and turnAngle<=C.alignExit
   if glide then
    local cap=departLift and departLift.headroom>=P.reserveRequired(s,false)+2 and P.departureSpeed(s)
    safe.speedLimit=math.min(safe.speedLimit or math.huge,cap or C.approachDescentSpeed)
    if not cap then safe.transitDescent=nil;safe.transitGlide=nil;safe.descentLimit=0;safe.y=math.max(s.y,safe.y) end
   end
   local overspeed=not glide and not g.curvedApproach and speed>C.approachDescentSpeed+.15
   if overspeed and g.travel and g.fullCruise and not g.alignTurn and not g.avoidance and turnAngle<=C.alignExit then
    safe.speedLimit=math.min(safe.speedLimit or math.huge,C.approachDescentSpeed)
    safe.transitDescent=nil;safe.descentLimit=0;safe.y=math.max(s.y,safe.y);overspeed=false
   end
   concurrentBlocked=concurrentBlocked or overspeed or low and low<math.max(0,s.y-g.y)+C.maneuverMinClearance
  elseif g.climbTransit then
   concurrentBlocked=concurrentBlocked or turnAngle>(g.departureCurve and 25 or C.alignExit)
    or vy<-.10 or not (departLift and departLift.headroom>0 or departRetained)
   if not departRetained then
    safe.speedLimit=math.min(safe.speedLimit or math.huge,g.departureCurve and C.approachDescentSpeed or P.departureSpeed(s))
   end
   if departRetained then
    safe.speedLimit=math.min(safe.speedLimit or speed,s.speed)
    safe.approachSpeedTarget=math.min(safe.approachSpeedTarget or speed,s.speed)
    safe.descentLimit=0;safe.approachStatus='LIFT_RESERVE_RETAINED'
   end
  end
 end
 local overlapBlocked=false
 if g.overlapTurn or g.overlapBrake then
  local turnLimit=radius+10+brake(speed,P.brake(s),C.brakeDelay)
  overlapBlocked=not g.alignTurn or not gaps.ready or not P.physics(s) or s.brakeUnavailable or not low or low<C.maneuverMinClearance
   or not u or u<math.max(10,upLimit) or s.tilt>=2 or math.abs(vy)>.25 or yaw>.5 or turnAngle>30
   or speed>(g.overlapTurn and .35 or .6) or g.avoidance or g.searchMovement or g.recovery or g.arrivalAligned or g.noTranslate
  for _,n in ipairs({'fore','aft','port','starboard'}) do
   if not A.finite(gaps[n]) or gaps[n]<turnLimit then overlapBlocked=true end
  end
  if g.overlapTurn then
   local along=P.body(s,g.x-s.x,g.z-s.z)
   if along<=0 or longitudinal<-.05 or math.abs(lateral)>.1 or g.brakeOnly then overlapBlocked=true end
  elseif not g.brakeOnly or speed<=.02 or A.norm(g.x-(s.x+vx*brake(speed,P.brake(s),C.brakeDelay)/speed),g.z-(s.z+vz*brake(speed,P.brake(s),C.brakeDelay)/speed))>1 then
   overlapBlocked=true
  end
 end
 local curveBlocked,curveResourceBlocked=false,false
 local sweepBlocked,otherCurveBlocked=false,false
 if g.curvedApproach then
  local capability=Motion.reserve(s,true)
  local curveLift=capability.lift
  curveResourceBlocked=capability.mode=='BRAKE'
  curveBlocked=not g.travel or not g.alignTurn or g.arrivalAligned or g.avoidance or g.noTranslate or g.brakeOnly
   or not gaps.ready or not P.physics(s) or s.brakeUnavailable
   or not low or low<C.maneuverMinClearance or not u or u<math.max(10,upLimit) or s.tilt>=2
   or not A.finite(g.y) or not A.finite(g.approachRemaining) or g.approachRemaining<0 or not A.finite(g.approachCurvature)
   or not A.finite(g.approachRadius) or g.approachRadius<C.approachCurveRadius
   or math.abs(g.approachCurvature)>1/g.approachRadius+1e-8
   or not A.finite(g.approachEndX) or not A.finite(g.approachEndZ)
   or not A.finite(g.approachSampleX) or not A.finite(g.approachSampleZ)
  otherCurveBlocked=curveBlocked
  local cross=math.sin(math.rad(sweepAngle or 90))
  local mainStop=brake(math.max(forward,rearward),P.brake(s),C.brakeDelay)
  local sideStop=brake(math.max(portSpeed,starboardSpeed),P.brake(s,false,'side'),C.brakeDelay)
  local stops={fore=brake(forward,P.brake(s,false,'fore'),C.brakeDelay)+cross*sideStop,
   aft=brake(rearward,P.brake(s,false,'aft'),C.brakeDelay)+cross*sideStop,
   port=brake(portSpeed,P.brake(s,false,'port'),C.brakeDelay)+cross*mainStop,
   starboard=brake(starboardSpeed,P.brake(s,false,'starboard'),C.brakeDelay)+cross*mainStop}
  safe.sweepMargins={}
  local comfort=math.min(C.approachComfortDecel,P.brake(s))
  local sweepCap=math.huge
  for _,n in ipairs({'fore','aft','port','starboard'}) do
   local margin=turnMargins[n]+5+stops[n]
   if dynamic[n] or not sweep then margin=math.max(margin,radius+10+brake(speed,P.brake(s),C.brakeDelay)) end
   safe.sweepMargins[n]={required=margin,available=gaps[n],yawExtension=sweep and sweep[n],directionalStop=stops[n]}
   if not A.finite(gaps[n]) or gaps[n]<margin then curveBlocked=true;sweepBlocked=true;safe.approachAbortReason='SWEEP_BRAKING_MARGIN_'..string.upper(n) end
   if A.finite(gaps[n]) then
    local room=gaps[n]-turnMargins[n]-10
    if n=='fore' then
     sweepCap=math.min(sweepCap,P.stopSpeed(room-cross*sideStop,math.min(comfort,P.brake(s,false,'fore')),C.brakeDelay))
    elseif (n=='port' or n=='starboard') and cross>1e-3 then
     local sideways=n=='port' and portSpeed or starboardSpeed
     sweepCap=math.min(sweepCap,P.stopSpeed((room-brake(sideways,P.brake(s,false,n),C.brakeDelay))/cross,comfort,C.brakeDelay))
    end
    if dynamic[n] or not sweep then sweepCap=math.min(sweepCap,P.stopSpeed(gaps[n]-radius-15,comfort,C.brakeDelay)) end
   end
  end
  if A.finite(sweepCap) then
   safe.sweepSpeedLimit=sweepCap
   local requested=safe.approachSpeedTarget or safe.speedLimit or math.huge
   safe.sweepSpeedLimited=sweepCap<requested-1e-6 or nil
   safe.approachSpeedTarget=math.min(requested,sweepCap)
  end
  local terrainY=r and r.ready and r.kind=='terrain' and A.finite(r.surfaceRefY) and r.surfaceRefY+C.dynamicCruiseBuffer+C.approachTerrainMargin
  if terrainY and A.finite(safe.y) and terrainY>safe.y then safe.y=terrainY;safe.descentLimit=0 end
  if A.finite(safe.y) and safe.y>s.y+.5 then
   safe.descentLimit=0
   if not u or u<safe.y-s.y+10 then curveBlocked=true;otherCurveBlocked=true;safe.approachAbortReason='ROOF_FOR_ALTITUDE_CORRECTION' end
   safe.approachSpeedTarget=math.min(safe.approachSpeedTarget or math.huge,math.max(C.approachDescentSpeed,speed))
  end
  local arc=A.finite(g.approachCurvature) and math.abs(g.approachCurvature)>1e-8 and require('domination_approach_path').arcSpeed(1/math.abs(g.approachCurvature),P.approachYawRate(s),P.approachSpeed(s),P.approachMainRPM(s)) or P.approachSpeed(s)
  safe.approachSpeedTarget=math.min(safe.approachSpeedTarget or safe.speedLimit or math.huge,arc)
  if turnAngle>25 then safe.approachSpeedTarget=safe.approachSpeedTarget*A.clamp((45-turnAngle)/20,0,1) end
  if curveLift and curveLift.headroom<P.reserveRequired(s,true) then
   safe.approachSpeedTarget=math.min(safe.approachSpeedTarget,math.max(C.approachDescentSpeed,speed))
   safe.descentLimit=math.min(safe.descentLimit or C.transitSinkMax,math.max(.18,-vy))
  end
  if curveLift and curveLift.quality=='RETAINED' then
   safe.approachSpeedTarget=math.min(safe.approachSpeedTarget or speed,speed)
   safe.y=math.max(s.y,safe.y or s.y);safe.transitDescent=nil;safe.descentLimit=0
   safe.climbLimit=math.min(safe.climbLimit or .35,.35);safe.approachStatus='LIFT_RESERVE_RETAINED'
  end
 end
 local verticalMargin=precision and C.arrivalPrecisionGap or (g.avoidance and C.takeoffClearance or C.minTravelClearance)
 local physical={fore={available=f,required=limit,velocity=forward},aft={available=b,required=4+brake(rearward,P.brake(s,false,'aft'),C.brakeDelay),velocity=rearward},
  port={available=p,required=4+brake(portSpeed,P.brake(s,false,'port'),C.brakeDelay),velocity=portSpeed},
  starboard={available=t,required=4+brake(starboardSpeed,P.brake(s,false,'starboard'),C.brakeDelay),velocity=starboardSpeed},
  up={available=u,required=upLimit,velocity=upSpeed},
  down={available=precision and (gaps.localDown or low) or low,required=verticalMargin+brake(downSpeed,C.descentBrake*P.factor(s),1),velocity=downSpeed}}
 local axis,physicalRisk
 for _,n in ipairs({'fore','aft','port','starboard','up','down'}) do
  local row=physical[n]
  if not A.finite(row.available) or row.available<row.required then axis=n;physicalRisk=true;break end
 end
 local evidenceLoss=not gaps.ready or not P.physics(s) or s.brakeUnavailable
 local function report(level,axis,reason,action,row)
  safe.safetyResult={level=level,axis=axis,reason=reason,action=action,available=row and row.available,required=row and row.required,
   velocity=row and row.velocity,poseRevision=s.poseRevision,radarRevision=s.radarRevision or r and r.radarRevision,
   radarAge=r and A.finite(r.time) and s.time-r.time or nil,source='LIVE_RADAR'}
  if level~='NORMAL' then
   local a=P.brake(s);local lateral=P.brake(s,false,'side')
   local vertical=P.factor(s)
   local rows={fore={available=f,standOff=safe.forwardStoppingMargin or 10,velocity=forward,serviceStop=brake(forward,a,C.brakeDelay)},
    aft={available=b,standOff=4,velocity=rearward,serviceStop=brake(rearward,a,C.brakeDelay)},
    port={available=p,standOff=4,velocity=portSpeed,serviceStop=brake(portSpeed,lateral,C.brakeDelay)},
    starboard={available=t,standOff=4,velocity=starboardSpeed,serviceStop=brake(starboardSpeed,lateral,C.brakeDelay)},
    up={available=u,standOff=4,velocity=upSpeed,serviceStop=brake(upSpeed,C.climbBrake*vertical,1)},
    down={available=precision and (gaps.localDown or low) or low,standOff=verticalMargin,velocity=downSpeed,serviceStop=brake(downSpeed,C.descentBrake*vertical,1)}}
   safe.safetyResult.axisEvidence=Motion.axisEvidence(rows,not evidenceLoss)
  end
 end
 local serviceMarginLost=g.brakeOnly and g.motionConstraint and f and f<10+brake(forward,P.brake(s,false,'fore'),C.brakeDelay)
 local moving=serviceMarginLost or curveBlocked or curveResourceBlocked or overlapBlocked or concurrentBlocked or localBlocked or searchBlocked or (g.reverseCorrection and not reverse) or s.brakeUnavailable or not P.physics(s) or not f or not p or not t or not low or not u or not b or not gaps.ready or u<upLimit
  or b<4+brake(rearward,P.brake(s,false,'aft'),C.brakeDelay)
  or p<4+brake(portSpeed,P.brake(s,false,'port'),C.brakeDelay) or t<4+brake(starboardSpeed,P.brake(s,false,'starboard'),C.brakeDelay)
  or f<limit or (precision and (gaps.localDown or low) or low)<(precision and C.arrivalPrecisionGap or (g.avoidance and C.takeoffClearance or C.minTravelClearance)) or rotating
  or (g.avoidance and g.alignTurn and speed>.2)
  or (g.avoidance and g.travel and math.abs(A.angle(g.heading,s.heading))>5)
 safe.arrivalVerticalOnly=nil
 if (moving or g.arrivalVerticalOnly) and g.arrivalAligned and g.arrivalRequestedY and not g.emergencyBrake and speed<=.10 and yaw<=C.arrivalYawRate and not turn and u and u>=upLimit then
  local a=L.assess(s,{x=g.arrivalX,z=g.arrivalZ,clearance=g.arrivalClearance},g.arrivalHeading,s.time)
  if a.assessmentStatus=='SAFE' then
   local contact=advisory(s,g)
   local clear=true
   for _,n in ipairs({'fore','aft','port','starboard'}) do
    local row=physical[n]
    if row.available<C.arrivalHullClearance+.2+brake(row.velocity,P.navigationBrake(s,true,n),C.brakeDelay) then clear=false end
   end
   if contact.emergencyBrake then contact.arrivalAligned=false;contact.radarDescentBlocked=true;return contact end
   if clear then
    safe.arrivalVerticalOnly=true;safe.noTranslate=true;safe.coastHold=true;safe.rotationBlocked=true
    safe.reverseAuthorized=false;safe.arrivalSideRPM=nil;safe.radarHold=false;safe.radarHoldReason=nil;safe.emergencyBrake=false
    safe.y=math.max(g.y,a.approvedArrivalY);safe.arrivalApprovedY=a.approvedArrivalY;safe.radarDescentBlocked=nil
    report('LIMITED',nil,'ARRIVAL_VERTICAL_ONLY','VERTICAL_ONLY')
    return safe
   end
  end
 end
 if g.arrivalVerticalOnly then safe.arrivalAligned=false;safe.radarDescentBlocked=true;safe.descentLimit=0 end
 if moving then
  safe.radarHoldReason=safe.approachAbortReason or (not gaps.ready and 'RADAR_INCOMPLETE') or (s.brakeUnavailable and 'BRAKE_UNAVAILABLE') or (not P.physics(s) and 'PHYSICS_UNAVAILABLE')
   or (curveBlocked and 'CURVE_AUTHORITY') or (curveResourceBlocked and 'CURVE_RESOURCE') or (overlapBlocked and 'OVERLAP_AUTHORITY') or (concurrentBlocked and 'CONCURRENT_AUTHORITY')
   or (localBlocked and 'LOCAL_TRANSLATION_AUTHORITY') or (searchBlocked and 'SEARCH_AUTHORITY') or (g.reverseCorrection and not reverse and 'REVERSE_AUTHORITY')
   or (not u or u<upLimit) and 'ROOF_CLEARANCE' or (not low and 'DOWN_CLEARANCE') or (rotating and 'SWEPT_TURN_CLEARANCE')
   or (serviceMarginLost or not f or f<limit) and 'FORWARD_STOPPING_MARGIN' or (not b or b<4+brake(rearward,P.brake(s,false,'aft'),C.brakeDelay)) and 'AFT_STOPPING_MARGIN'
   or (not p or p<4+brake(portSpeed,P.brake(s,false,'port'),C.brakeDelay)) and 'PORT_STOPPING_MARGIN'
   or (not t or t<4+brake(starboardSpeed,P.brake(s,false,'starboard'),C.brakeDelay)) and 'STARBOARD_STOPPING_MARGIN' or 'VERTICAL_OR_MANEUVER_CLEARANCE'
  safe.precisionDriveLimit=nil;safe.arrivalSideRPM=nil;safe.reverseAuthorized=false;safe.reverseCorrection=false;safe.overlapTurn=nil;safe.overlapBrake=nil;safe.curvedApproach=nil;safe.curveClimb=nil
  safe.x,safe.z,safe.heading=s.x,s.z,s.heading;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.brakeOnly=true;safe.radarHold=true;safe.rotationBlocked=true
  local replan=not evidenceLoss and not physicalRisk and speed<=.3 and yaw<=.25 and upSpeed<=.25 and downSpeed<=.25
   and (rotating or curveBlocked) and not (overlapBlocked or concurrentBlocked or localBlocked or searchBlocked or g.reverseCorrection)
  local verticalOnly=concurrentBlocked and (g.climbTransit or g.departureTurn) and not g.transitDescent
   and not evidenceLoss and not physicalRisk and not rotating and not overlapBlocked and not localBlocked and not searchBlocked and not safe.approachAbortReason
   and s.tilt<C.maneuverSoftTilt and A.finite(g.y) and g.y>=s.y and vy>=-.10
  local serviceStop=curveResourceBlocked and not curveBlocked and not evidenceLoss and not physicalRisk and not rotating
   and not concurrentBlocked and not overlapBlocked and not localBlocked and not searchBlocked and not g.reverseCorrection
   and f>=10+brake(forward,P.brake(s,false,'fore'),C.brakeDelay)
  local sweepServiceStop=sweepBlocked and not otherCurveBlocked and not evidenceLoss and not physicalRisk and not rotating
   and not concurrentBlocked and not overlapBlocked and not localBlocked and not searchBlocked and not g.reverseCorrection
   and yaw<=.25 and turnAngle<=5 and f>=10+brake(forward,P.brake(s,false,'fore'),C.brakeDelay)
  if sweepServiceStop then
   for _,n in ipairs({'fore','aft','port','starboard'}) do if dynamic[n] or not sweep then sweepServiceStop=false;break end end
  end
  local standOffOnly=physicalRisk and not evidenceLoss and not rotating and not g.emergencyBrake
   and not (curveBlocked or curveResourceBlocked or concurrentBlocked or overlapBlocked or localBlocked or searchBlocked
    or g.travel or g.alignTurn or g.reverseCorrection or g.localTranslation or g.searchMovement or g.avoidance)
   and speed<=.05 and yaw<=.1
  if standOffOnly then
   local contact=false
   for n,row in pairs(physical) do
    if not A.finite(row.available) or row.available<=.25 then standOffOnly=false;break end
    if row.available<row.required then
     if n=='up' or n=='down' or row.velocity>.03 then standOffOnly=false;break end
     local seen=false
     for beam in pairs(G.layout) do if G.group(beam)==n then
      local reading=r and r.readings and r.readings[beam]
      if not reading or reading.kind~='terrain' and reading.kind~='NO RETURN' then standOffOnly=false;break end
      if reading.kind=='terrain' then seen=true end
     end end
     if not seen then standOffOnly=false;break end
     contact=true
    end
   end
   standOffOnly=standOffOnly and contact
  end
  local resourceHold=s.brakeUnavailable and s.braking and s.braking.quality=='UNAVAILABLE'
   and gaps.ready and P.physics(s) and not physicalRisk and not rotating and not g.emergencyBrake
   and speed<=.05 and yaw<=.1 and upSpeed<=.05 and downSpeed<=.05
  if resourceHold then
   for n,row in pairs(r and r.readings or {}) do if row.kind~='terrain' and row.kind~='NO RETURN' then resourceHold=false;break end end
  end
  local departureAscent=g.departureVertical and g.brakeOnly and g.rotationBlocked
   and not (g.travel or g.alignTurn or g.avoidance or g.searchMovement or g.reverseCorrection or g.localTranslation
    or g.arrivalAligned or g.testActuation or g.emergencyBrake)
   and not evidenceLoss and not rotating and speed<=.05 and yaw<=.1 and s.tilt<2
   and A.finite(g.y) and g.y>s.y+.05 and A.finite(low) and low>.05 and downSpeed<=.01
   and A.finite(u) and u>=upLimit
  if departureAscent then
   for n,row in pairs(physical) do
    if not A.finite(row.available) or (n~='down' and row.available<=.25) then departureAscent=false;break end
    if n~='up' and n~='down' and row.available<row.required and row.velocity>.03 then departureAscent=false;break end
   end
   for beam in pairs(G.layout) do
    local reading=r and r.readings and r.readings[beam]
    if not reading or not A.finite(reading.raw) or (reading.kind~='terrain' and reading.kind~='NO RETURN') then departureAscent=false;break end
   end
  end
  if departureAscent then
   safe.climbLimit=math.min(safe.climbLimit or C.climbSpeed,C.climbSpeed)
   safe.descentLimit=0;safe.radarHoldReason='DEPARTURE_VERTICAL_CLEARANCE'
  end
  safe.emergencyBrake=not (replan or verticalOnly or serviceStop or sweepServiceStop or standOffOnly or resourceHold or departureAscent)
  if safe.emergencyBrake and not g.arrivalAligned and not g.emergencyBrake and not (g.testStage or g.testActuation or g.measurementStage or g.avoidance or g.searchMovement or g.recovery or g.seaRecovery) and (g.overlapTurn or g.overlapBrake or g.arrivalPrecision or g.arrivalCorrection or g.arrivalAligned or g.localTranslation or g.alignTurn and not g.departureTurn) then
   return maneuverCoast(s,g,safe.radarHoldReason)
  end
  if not axis then
   for _,n in ipairs({'fore','aft','port','starboard'}) do
    local margin=safe.sweepMargins and safe.sweepMargins[n]
    if margin and A.finite(margin.available) and margin.available<margin.required then axis=n;break end
    if rotating and physical[n].available and physical[n].available<turnMargins[n] then axis=n;break end
   end
  end
  local row=axis and physical[axis]
  if not physicalRisk and axis then
   local margin=safe.sweepMargins and safe.sweepMargins[axis]
   if margin then row={available=margin.available,required=margin.required,velocity=row.velocity}
   elseif rotating then row={available=row.available,required=turnMargins[axis],velocity=row.velocity} end
  end
  report((verticalOnly or serviceStop or sweepServiceStop or standOffOnly or resourceHold or departureAscent) and 'LIMITED' or replan and 'REPLAN' or 'EMERGENCY',axis,safe.radarHoldReason,verticalOnly and 'VERTICAL_ONLY' or serviceStop and 'SERVICE_STOP_RESOURCE' or sweepServiceStop and 'SERVICE_STOP_SWEEP' or standOffOnly and 'STATIONARY_STANDOFF' or resourceHold and 'STATIONARY_RESOURCE_HOLD' or departureAscent and 'DEPARTURE_VERTICAL_ONLY' or replan and 'SERVICE_STOP_REPLAN' or 'EMERGENCY_STOP',row)
  if g.transitDescent then
   safe.transitDescent=nil;safe.radarDescentBlocked=true;safe.y=math.max(s.y,safe.y or s.y);safe.descentLimit=0
  end
  if g.climbTransit then safe.climbTransit=nil;safe.departureCurve=nil end
  if g.travel or g.alignTurn then
   if not g.arrivalRecovery and not g.departureTurn and not verticalOnly then safe.y=s.y end;safe.descentLimit=0
  end
 end
 if not moving and not turn and not g.brakeOnly and not g.noTranslate and not g.testStage
  and (g.travel or g.localTranslation or reverse or precision) then
  local a=P.brake(s);local lateralBrake=P.brake(s,false,'side')
  safe.axisLimits={
   fore=P.stopSpeed(f-(safe.forwardStoppingMargin or 10),P.brake(s,false,'fore'),C.brakeDelay),
   aft=P.stopSpeed(b-10,P.brake(s,false,'aft'),C.brakeDelay),
   port=P.stopSpeed(p-4,P.brake(s,false,'port'),C.brakeDelay),
   starboard=P.stopSpeed(t-4,P.brake(s,false,'starboard'),C.brakeDelay)
  }
  if g.localTranslation then
   safe.axisLimits.port=P.stopSpeed(p-10,lateralBrake,C.brakeDelay)
   safe.axisLimits.starboard=P.stopSpeed(t-10,lateralBrake,C.brakeDelay)
  end
 end
 if not moving and g.departureTurn and g.alignTurn and not g.travel and not g.avoidance and not g.rotationBlocked
  and not g.noTranslate and s.tilt<C.maneuverSoftTilt and speed<C.alignAssistSpeed and low>=C.maneuverMinClearance
  and u>=6 and r and A.finite(r.time) and s.time>=r.time and s.time-r.time<=1
  and math.min(f,p,t,b)>=radius+12 then
  safe.turnSideAuthorized=true
 end
 if not searchBlocked and g.arrivalAligned and g.arrivalRequestedY then
  local a=L.assess(s,{x=g.arrivalX,z=g.arrivalZ,clearance=g.arrivalClearance},g.arrivalHeading,s.time)
  if a.assessmentStatus~='SAFE' then
   safe.y=math.max(s.y,safe.y or s.y);safe.arrivalAligned=false;safe.radarDescentBlocked=true;safe.descentLimit=0
  else
   safe.y=math.max(safe.y,a.approvedArrivalY)
   safe.arrivalApprovedY=a.approvedArrivalY
  end
 elseif g.arrivalAligned and low and r and r.surfaceWorldY and hullLow and g.arrivalClearance then safe.y=math.max(safe.y,r.surfaceWorldY-hullLow+g.arrivalClearance) end
 if not P.physics(s) or not low or not r.ready or (g.arrivalAligned and (not r.ready or r.kind~='terrain')) or (not g.arrivalAligned and low< C.minTravelClearance+brake(downSpeed,C.descentBrake*P.factor(s),1)) then
  safe.y=math.max(s.y,safe.y or s.y);safe.descentLimit=0;safe.arrivalAligned=false;safe.radarDescentBlocked=true
 end
 if not u or u<upLimit then
  safe.y=math.min(s.y,safe.y or s.y);safe.climbLimit=0;safe.radarClimbBlocked=true
 end
 if not safe.safetyResult then
  local axis,reason
  if safe.radarClimbBlocked then axis='up';reason='ROOF_CLEARANCE'
  elseif safe.radarDescentBlocked then axis='down';reason='DESCENT_CLEARANCE'
  elseif safe.axisLimits then
   local caps=safe.axisLimits
   if caps.port<C.localManeuverSpeed then axis='port'
   elseif caps.starboard<C.localManeuverSpeed then axis='starboard'
   elseif caps.fore<C.referenceSpeed then axis='fore'
   elseif caps.aft<C.reverseCorrectionSpeed then axis='aft' end
   if axis then reason='AXIS_SPEED_CAP' end
  elseif safe.approachStatus=='LIFT_RESERVE_RETAINED' then axis='down';reason='LIFT_RESERVE_RETAINED' end
  if safe.radarHold and safe.emergencyBrake then
   report('EMERGENCY',axis,safe.radarHoldReason or reason,'EMERGENCY_STOP',axis and physical[axis])
  elseif g.brakeOnly and g.motionConstraint and not g.emergencyBrake then
   report('LIMITED',axis,g.motionConstraint,'SERVICE_STOP_REQUEST',axis and physical[axis])
  elseif safe.sweepSpeedLimited then
   report('LIMITED',axis,'SWEEP_SPEED_PROFILE','LIMIT_SPEED',axis and physical[axis])
  else report(axis and 'LIMITED' or 'NORMAL',axis,reason,axis and 'LIMIT_AXIS' or 'FOLLOW_GOAL',axis and physical[axis]) end
 end
 if g.arrivalAligned and safe.emergencyBrake and not g.emergencyBrake then
  local contact=maneuverCoast(s,g,safe.radarHoldReason)
  if contact.emergencyBrake then return contact end
  safe.emergencyBrake=false;safe.noTranslate=true;safe.coastHold=true;safe.descentLimit=0
  safe.safetyResult.level='LIMITED';safe.safetyResult.action='COAST_REVALIDATE'
 end
 return safe
end
function K.protect(s,g)
 local safe=protect(s,g)
 if not safe then return end
 safe.collisionLift=nil
 local r=safe.safetyResult
 local axis=r and r.axis
 local risk=safe.emergencyBrake and axis and axis~='up' and (axis~='down' or (s.vyWorld or 0)<-.05) and A.finite(r.available) and A.finite(r.required) and r.available<=r.required
 if not (risk or safe.sinkRisk or safe.terrainBrake) or g.inhibitLift or safe.radarClimbBlocked or g.testStage or g.testActuation or g.measurementStage or g.manualOverride or g.recovery or g.recoveryHold or g.arrivalAligned then return safe end
 if not headroom(s) then return safe end
 for n,hit in pairs(s.radar.hits or {}) do
  local dir=G.group(n)
  if (hit.kind=='terrain' or hit.kind=='ship') and (risk and dir==axis or safe.sinkRisk and dir=='down' or safe.terrainBrake and dir=='fore' and hit.kind=='terrain') then
   safe.collisionLift=true;safe.descentLimit=0;safe.y=math.max(s.y,safe.y or s.y)
   break
  end
 end
 return safe
end
return K
