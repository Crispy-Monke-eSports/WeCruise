-- Extended implementation notes: docs/core-implementation-notes.md.
local A=require('domination_math');local C=require('domination_config')
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local R=require('domination_radar');local L=require('domination_arrival')
local Arrival=require('domination_arrival_guidance');local Path=require('domination_approach_path');local Environment=require('domination_environment');local Motion=P.motionPolicy;local G={}
local function profile(s,g,arrival)
 g.climbLimit,g.descentLimit=V.limits(s,g.y,arrival);g.vlimit=math.max(g.climbLimit,g.descentLimit);return g
end
function G.localAltitude(s,d,heading)
 if not s.radar or s.radar.kind~='terrain' or not finite(s.radar.surfaceRefY) then return nil end
 local dx,dz=d.x-s.x,d.z-s.z;local distance=A.norm(dx,dz)
 if distance<=1 or distance>C.localManeuverDistance then return nil end
 local headingChange=math.abs(A.angle(heading,s.heading))
 if headingChange>C.localManeuverHeading and (not P.physics(s) or s.brakeUnavailable) then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.down) or not finite(gaps.up) then return nil end
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not finite(gaps[n]) or gaps[n]<10+distance then return nil end
 end
 local y=math.max(s.y,s.radar.surfaceRefY+C.takeoffClearance+1,V.floorY(s))
 if y>=C.cruiseY or gaps.up<5+y-s.y then return nil end
 if headingChange>C.localManeuverHeading then
  if not gaps.radius then return nil end
  for _,n in ipairs({'fore','aft','port','starboard'}) do
   if gaps[n]<gaps.radius+10+distance then return nil end
  end
  local landing=L.requestedHeight(s,d.clearance,s.time)
  if not landing then return nil end
  local normal=math.max(y,C.cruiseY)
  local function verticalCost(h)
   return math.max(0,h-s.y)/C.climbSpeed+math.max(0,h-landing)/C.descentMax
  end
  if P.routeSeconds(s,d,heading,'local')+verticalCost(y)+C.alignSettle>=
   P.routeSeconds(s,d,heading,'forward')+verticalCost(normal) then return nil end
 end
 return y
end
function G.dynamicAltitude(s,d)
 local dist=A.norm(d.x-s.x,d.z-s.z)
 if dist<=1 or (C.dynamicCruiseRolling==false and dist>C.dynamicCruiseDistance) or not finite(d.clearance) or not G.terrain(s) or not P.physics(s) or s.brakeUnavailable then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.up) or not finite(gaps.down) or not gaps.radius then return nil end
 local h=math.rad(s.heading);local dx,dz=d.x-s.x,d.z-s.z
 local along=dx*math.sin(h)+dz*math.cos(h);local side=dx*math.cos(h)-dz*math.sin(h)
 local margin=gaps.radius+15
 for n,need in pairs({fore=math.max(0,along),aft=math.max(0,-along),port=math.max(0,side),starboard=math.max(0,-side)}) do
  if not finite(gaps[n]) or gaps[n]<math.min(need,C.dynamicCruiseLookahead)+margin then return nil end
 end
 local target=math.max(C.dynamicCruiseMinY,s.y,s.radar.surfaceRefY+C.dynamicCruiseBuffer,V.floorY(s)+C.dynamicCruiseBuffer)
 if target>=C.cruiseY or gaps.up<target-s.y+10 then return nil end
 local landingY=L.requestedHeight(s,d.clearance,s.time)
 if not landingY then return nil end
 local standard=math.min(C.cruiseY,s.y+gaps.up-10)
 local selected=P.cruiseChoice(s,d,d.heading or s.heading,target,math.max(target,standard),math.max(landingY,V.floorY(s)))
 if selected<C.cruiseY then return selected end
end
function G.turnDuringClimb(s,speedLimit,heading)
 local gaps=R.clearances(s)
 if not gaps.ready or not gaps.radius then return false,'RADAR_INCOMPLETE' end
 if not P.physics(s) or s.brakeUnavailable then return false,'PHYSICS_OR_BRAKE_UNAVAILABLE' end
 if s.tilt>=2 then return false,'TILT' end
 if s.speed>(speedLimit or .3) then return false,'ENTRY_SPEED' end
 if not finite(gaps.down) or gaps.down<C.maneuverMinClearance then return false,'DOWN_CLEARANCE' end
 if not finite(gaps.up) or gaps.up<10 then return false,'UP_CLEARANCE' end
 local margins=heading and R.turnRequirements(s,heading,gaps,10)
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not finite(gaps[n]) or gaps[n]<(margins and margins[n] or gaps.radius+10) then return false,'SWEEP_'..n:upper() end
 end
 return true
end
function G.resumeCorridor(s,d,course)
 if math.abs(A.angle(course,s.heading))>C.alignExit or not G.turnDuringClimb(s,math.huge) then return false end
 local checked=R.protect(s,{x=d.x,z=d.z,y=s.y,heading=course,travel=true,fullCruise=true})
 return checked and not checked.radarHold and not checked.radarClimbBlocked and finite(checked.speedLimit)
  and s.speed<=checked.speedLimit+.1
end
function G.terrain(s)
 local r=s.radar
 return r and r.kind=='terrain' and r.ready and finite(r.clearance) and finite(r.surfaceRefY) and s.tilt<8
end
function G.approachHeight(s,floor,ground)
 if not ground then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.down) then return nil end
 local _,_,stop=V.stopping(s,math.huge,false,C.seaBrakeDelay+C.gasInterval)
 return math.max(s.radar.surfaceRefY+C.dynamicCruiseBuffer,
  floor+C.dynamicCruiseBuffer,s.y-gaps.down+C.dynamicCruiseBuffer)+math.max(C.approachTerrainMargin,stop)
end
function G.approachTerrainFloor(s,plan,baseline)
 local contacts=Environment.terrainMemory(s)
 if #contacts==0 then return baseline end
 local low,_,radius=R.envelope(s)
 if not low or not radius then return baseline end
 local first=plan.progress or 0
 local last=math.min(plan.length,first+256)
 local spacing=math.max(1,(last-first)/24)
 local result=baseline
 for i=0,24 do
  local q=Path.sample(plan,math.min(last,first+i*spacing))
  for _,hit in ipairs(contacts) do
   if A.norm(q.x-hit.x,q.z-hit.z)<=radius+spacing*.5 then
    result=math.max(result,hit.y-low+C.dynamicCruiseBuffer+C.approachTerrainMargin)
   end
  end
 end
 return result
end
local function curvedApproach(m,s,d,dist,courseError,ground,floor,parked)
 local active=m.approachCurve
 if m.testFlight or m.avoid or m.avoidBlocked or m.arrivalReposition or m.localManeuver or (m.liftHold and not active) or parked or m.siteSearch then
  if active or m.approachCurvePause then
   m.approachCurveAbortReason=m.liftHold and 'LIFT_HOLD' or (m.avoid or m.avoidBlocked) and 'DETOUR' or m.arrivalReposition and 'ARRIVAL_REPOSITION' or m.localManeuver and 'LOCAL_MANEUVER' or parked and 'PARKED' or m.siteSearch and 'SITE_SEARCH' or 'TEST_FLIGHT'
  end
  Path.releaseLeg(m,'TERMINAL','MISSION_RESTRICTION');m.approachCurvePause=nil;m.approachExecution=nil;return nil
 end
 if not active and (m.approachCurveFailed or m.approachCurveComplete or (m.phase~='CRUISE' and m.phase~='ALT_HOLD')) then return nil end
 local lowY=G.approachHeight(s,floor,ground)
 local capability=Motion.reserve(s,active~=nil)
 if m.liftHold then capability={mode='BRAKE',reason='LIFT_HOLD'} end
 local lift=capability.lift
 local tangent=active and Path.sample(active,math.min(active.length,active.progress+C.approachCurveLookahead)).heading
 local corridor,corridorReason=G.turnDuringClimb(s,math.huge,tangent or (m.approachCurveCommitted and s.heading or nil))
 local uncertain=active and not m.liftHold and capability.reason~='LIFT_RESERVE_LOW' and (not lowY or not corridor or capability.mode=='BRAKE')
 if uncertain and (not corridor and corridorReason=='TILT') then uncertain=false end
 if uncertain then lowY=lowY or active.lastLowY or m.approachTransitY or s.y;corridor=true end
 local qualificationReason=not lowY and 'TERRAIN_UNAVAILABLE' or not corridor and corridorReason or not uncertain and capability.mode=='BRAKE' and capability.reason or nil
 local qualified=qualificationReason==nil
 local gaps=R.clearances(s)
 local function hold(reason,soft)
  m.approachCurveAbortReason=reason
  m.approachPauseHard=m.approachPauseHard or not soft or not qualified
  m.approachCurvePause=m.approachCurvePause or s.time
  m.approachPauseY=m.approachPauseY or math.max(s.y,floor)
  m.message='Curved approach paused: '..reason
  return {x=s.x,z=s.z,heading=s.heading,y=math.max(m.approachPauseY,floor),brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,cruiseAltitudeHold=true,approachStatus='PAUSED',approachAbortReason=reason,motionConstraint='PLANNING_SERVICE_STOP',coastHold=true}
 end
 local function abort(reason,soft,qualificationPause)
  Path.releaseLeg(m,'TERMINAL',reason);m.approachExecution=nil;m.approachCurveReadySince=nil
  if not qualificationPause then m.approachCurveAttempts=(m.approachCurveAttempts or 0)+1 end
  local g=hold(reason,soft);g.coastHold=true
  if (m.approachCurveAttempts or 0)>=C.approachCurveRetries or dist<C.approachCurveMinDistance then
   m.approachCurveFailed=true;m.approachCurvePause=nil;m.phase='REALIGN';m.aligned=false;m.alignSince=nil
  end
  return g
 end
 if active and uncertain and not (m.approachExecution and m.approachExecution.pauseSince) then
  m.approachExecution={mode='TRACK',last=s.time,reason='ADVISORY_EVIDENCE_GAP'}
 elseif active and not uncertain then
  local executionCap=capability
  if capability.mode~='BRAKE' and (not lowY or not corridor) then executionCap={mode='BRAKE',reason=qualificationReason or 'CORRIDOR_UNQUALIFIED',evidenceGap=true} end
  local execution=Motion.advance(m.approachExecution,s,executionCap,lowY~=nil and corridor)
  m.approachExecution=execution
  if execution.mode=='FALLBACK' then
   Path.releaseLeg(m,'TERMINAL','BOUNDED_FALLBACK');m.approachCurvePause=nil;m.approachCurveFailed=true;m.approachCurveRecoveryPending=nil
   m.approachCurveReadySince=nil;m.approachPauseHard=nil;m.approachPauseY=nil;m.approachTransitY=nil
   m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=nil
   m.effectiveCruiseY=math.max(P.cruise(m),s.y)
   m.approachCurveAbortReason='RESOURCE_FALLBACK';m.phase='REALIGN';m.aligned=false;m.alignSince=nil
   return {x=s.x,z=s.z,y=s.y,heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,
    cruiseAltitudeHold=true,approachStatus='RESOURCE_FALLBACK',motionConstraint='LIFT_RESERVE'}
  elseif execution.mode=='BRAKE' then
   m.approachCurveAbortReason=execution.reason
   m.message='Curve service stop: '..tostring(execution.reason)
   return {x=s.x,z=s.z,y=math.max(execution.holdY or s.y,floor),heading=s.heading,brakeOnly=true,rotationBlocked=true,
    descentLimit=0,climbLimit=.35,cruiseAltitudeHold=true,approachStatus=execution.evidenceGap and 'CORRIDOR_PAUSED' or 'RESOURCE_PAUSED',
    approachAbortReason=execution.reason,motionConstraint=execution.evidenceGap and 'CORRIDOR_EVIDENCE' or 'LIFT_RESERVE',coastHold=true}
  end
 end
 if m.approachCurvePause then
  if not qualified or s.speed>.3 or math.abs(s.yawRate or 0)>.5 then
   m.approachCurveReadySince=nil
   if s.time-m.approachCurvePause>20 then local g=hold('REACQUIRE_TIMEOUT');m.approachCurvePause=nil;m.approachCurveFailed=true;m.approachCurveRecoveryPending=true;m.phase='REALIGN';return g end
   return hold(m.approachCurveAbortReason or 'REACQUIRE',not m.approachPauseHard)
  end
  m.approachCurveReadySince=m.approachCurveReadySince or s.time
  if s.time-m.approachCurveReadySince<C.approachCurveRetryDelay then return hold(m.approachCurveAbortReason or 'REACQUIRE',not m.approachPauseHard) end
  m.approachCurvePause=nil;m.approachCurveReadySince=nil;m.approachPauseY=nil;m.approachPauseHard=nil
 end
 local maximum=P.approachSpeed(s)
 local yaw=P.approachYawRate(s)
 local brake=P.navigationBrake(s)
 local radius=C.approachCurveRadius
 local turnTarget=math.min(C.approachCurveMaxSpeed,maximum)
 local preferred=math.max(radius,turnTarget*(1+.1*turnTarget)/math.max(.005,yaw))
 local window=math.min(C.approachPlanningMax,math.max(C.approachCurveDistance,2*preferred+C.approachFinalStraight+P.stopDistance(s.speed,math.min(brake,C.approachComfortDecel),C.brakeDelay)))
 local function candidate()
  local low=math.max(lowY,m.approachTransitY or lowY)
  local landing=L.requestedHeight(s,d.clearance,s.time) or low
  local verticalSeconds=math.max(0,s.y-low)/C.transitSinkMax
  local finalSeconds=P.descentSeconds(math.max(0,low-landing),math.sqrt(P.factor(s)))
  local directCap=verticalSeconds>0 and C.approachDescentSpeed or C.referenceSpeed*math.sqrt(P.factor(s))
  local direct=P.routeSeconds(s,d,m.arrivalHeading,'forward',directCap)
  direct=math.max(direct,verticalSeconds)+finalSeconds
  local lead=math.min(dist*.35,math.max(30,P.stopDistance(s.speed,math.min(brake,C.approachComfortDecel),C.brakeDelay)))
  local plan=Path.choose(s,{x=d.x,z=d.z,heading=m.arrivalHeading},{radii={radius,48,64,96,128,preferred,preferred*1.25},
   maximum=maximum,yawRate=yaw,brake=brake,delay=C.brakeDelay,mainRPM=P.approachMainRPM(s),leads={0,lead*.5,lead},verticalSeconds=verticalSeconds,finalSeconds=finalSeconds,directSeconds=direct})
  if not plan then return nil,'NO_FEASIBLE_PATH' end
  local rollingTurn=s.speed>1 and math.abs(A.angle(m.arrivalHeading,s.heading))>=45 and plan.entrySpeed>=s.speed*.7
  if plan.estimatedSeconds>direct+C.approachCurveTimeAllowance+(rollingTurn and 90 or 0) then return nil,'TIME_COST' end
  return plan
 end
 if not active then
  if not qualified or dist<C.approachCurveMinDistance or (not m.approachCurveCommitted and (dist>window
   or courseError>10 or math.abs(A.angle(m.arrivalHeading,s.heading))<30)) then return nil end
  if m.approachRejectedAt and (s.time-m.approachRejectedAt<8 or math.abs(dist-m.approachRejectedDistance)<8) then return nil end
  local plan,reason=candidate()
  if not plan then m.approachRejectedAt=s.time;m.approachRejectedDistance=dist;m.approachCurveAbortReason=reason;return nil end
  active=Path.installLeg(m,s,'TERMINAL',plan);m.approachExecution=nil;m.approachCurveCommitted=true;m.approachCurveAbortReason=nil
 end
 if not qualified then return abort(qualificationReason,false,true) end
 local q=Path.track(active,s)
 if active.progress>=math.max(40,active.radius*.5) and q.crossTrack<C.approachCurveMaxError*.5 then m.approachCurveAttempts=0 end
 local mismatch=q.crossTrack>C.approachCurveMaxError and 'CROSS_TRACK' or math.abs(A.angle(q.heading,s.heading))>35 and 'HEADING_TRACK' or nil
 local replanned=false
 if mismatch and lift and lift.quality=='RETAINED' then return abort(mismatch,true,true) end
 if mismatch then
  local replacement=dist>=C.approachCurveMinDistance and (m.approachCurveAttempts or 0)+1<C.approachCurveRetries and candidate()
  if not replacement then
   if dist>18 and courseError<55 and s.speed>.3 and qualified then
    Path.releaseLeg(m,'TERMINAL','ROLLING_REJOIN');m.approachExecution=nil;m.approachCurveCommitted=nil;m.approachCurveAttempts=nil
    m.approachRejectedAt=s.time;m.approachRejectedDistance=dist;m.approachCurveAbortReason='ROLLING_REJOIN_'..mismatch
    local heading=math.deg(math.atan2(d.x-s.x,d.z-s.z))
    return profile(s,{x=d.x,z=d.z,y=math.max(s.y,lowY),heading=heading,travel=true,alignTurn=true,radarAdvisory=true,speedLimit=math.min(maximum,math.max(2,s.speed)),cruiseAltitudeHold=true,approachStatus='ROLLING_REJOIN'},false)
   end
   return abort(mismatch,true)
  end
  m.approachCurveAttempts=(m.approachCurveAttempts or 0)+1
  active=Path.installLeg(m,s,'TERMINAL',replacement);q=Path.track(active,s)
  m.approachCurveAbortReason='REPLANNED_'..mismatch;replanned=true
 end
 if dist<=C.approachCaptureDistance and s.speed<=.3 and math.abs(A.angle(m.arrivalHeading,s.heading))<=C.localManeuverHeading then
  Path.releaseLeg(m,'TERMINAL','CAPTURE');m.approachExecution=nil;m.approachCurveComplete=true;m.approachCurveAbortReason=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=nil
  m.phase='ALIGN';m.holdY=nil;m.arrivalAligned=false;m.arrivalAlignSince=nil;m.approachCapture=true;m.approachCaptureY=s.y;m.approachCaptureSince=s.time;return nil
 end
 if q.remaining<.5 and dist>C.approachCaptureDistance then return abort('TERMINAL_TRACK',true) end
 lowY=G.approachTerrainFloor(s,active,lowY);active.lastLowY=lowY
 local elapsed=m.approachHeightTime and A.clamp(s.time-m.approachHeightTime,0,.5) or 0
 local descentSeconds=math.max(0,s.y-lowY)/math.max(.05,C.transitSinkMax)
 local descentWindow=descentSeconds*maximum+C.approachFinalStraight+P.stopDistance(s.speed,brake,C.brakeDelay)
 local waitForDescent=not m.approachTransitY and q.remaining>descentWindow
 if m.balloonCruise=='CRUISE' and not m.approachTransitY then
  local seconds=active.eta and active.eta.seconds or active.horizontalSeconds*q.remaining/active.length
  waitForDescent=seconds>math.max(0,s.y-lowY)/.45+25
 end
 local y=waitForDescent and math.max(s.y,lowY) or math.max(lowY,(m.approachTransitY or lowY)-C.approachTerrainLowerRate*elapsed)
 m.approachHeightTime=s.time
 if y>C.guardY then return abort('ALTITUDE_GUARD') end
 local rising=y>s.y+.5
 if rising and not uncertain and (not finite(gaps.up) or gaps.up<y-s.y+10) then return abort('ROOF_FOR_ALTITUDE_CORRECTION') end
 if not waitForDescent or y>s.y+.5 and m.balloonCruise~='CRUISE' then m.approachTransitY=y end
 m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=true
 local reference=Path.reference(active,q,s,maximum,yaw,brake,C.brakeDelay,P.approachMainRPM(s))
 local speed=reference.speed
 if q.remaining<C.approachCurveLookahead then speed=math.min(speed,P.stopSpeed(dist,brake,C.brakeDelay)) end
 local retained=lift and lift.quality=='RETAINED'
 local lowReserve=lift and not P.transientLiftEstimate(s,lift) and lift.headroom<P.reserveRequired(s,true)
 if rising or lowReserve then speed=math.min(speed,math.max(C.approachDescentSpeed,s.speed)) end
 local g={x=q.x,z=q.z,y=y,heading=q.heading,travel=true,alignTurn=true,curvedApproach=true,radarAdvisory=true,
  transitDescent=s.y>y+.05 or nil,curveClimb=rising or nil,cruiseAltitudeHold=true,fullCruise=false,speedLimit=maximum,approachSpeedTarget=speed,
  approachRemaining=q.remaining,approachEndX=d.x,approachEndZ=d.z,approachEndHeading=m.arrivalHeading,
  approachCurvature=q.curvature,approachRadius=active.radius,approachCrossTrack=q.crossTrack,
  approachSampleX=s.x,approachSampleZ=s.z,approachEstimatedSeconds=active.estimatedSeconds,
  approachDirectSeconds=active.directSeconds,approachStatus=replanned and 'REPLANNED' or rising and 'ALTITUDE_CORRECTION' or lowReserve and 'LIFT_RESERVE_MANAGED' or q.finalStraight and 'FINAL_STRAIGHT' or 'TRACKING'}
 m.phase='ALT_HOLD';m.message=rising and 'Curved approach - correcting altitude' or 'Planned curved approach - coordinating heading, speed and altitude'
 local checked=profile(s,g,false)
 if retained then
  checked.approachSpeedTarget=math.min(checked.approachSpeedTarget,s.speed)
  checked.y=math.max(s.y,y);checked.transitDescent=nil;checked.descentLimit=0
  checked.climbLimit=math.min(checked.climbLimit,.35);checked.approachStatus='LIFT_RESERVE_RETAINED'
 end
 if rising then checked.descentLimit=0;checked.climbLimit=math.min(checked.climbLimit,C.climbSpeed) end
 if lowReserve and not rising and not retained then checked.descentLimit=math.min(checked.descentLimit,math.max(.18,-s.vyWorld));checked.climbLimit=math.min(checked.climbLimit,C.climbSpeed) end
 local protected=V.protect(s,checked)
 if protected.radarHold then
  local why=protected.approachAbortReason or protected.radarHoldReason or 'LIVE_SWEEP_OR_BRAKING'
  m.approachExecution=Motion.advance(m.approachExecution,s,{mode='BRAKE',reason=why,evidenceGap=true},false)
  m.approachCurveAbortReason=why
  return protected
 end
 return checked
end
local function realignEscape(m,s,g)
 if m.testFlight or m.avoid or m.avoidBlocked or m.arrivalReposition or m.liftHold or m.localManeuver or m.siteSearch then
  m.realignBlockedSince=nil;m.realignEscape=nil;return nil
 end
 local checked=V.protect(s,g)
 local blocked=checked.radarHoldReason=='SWEPT_TURN_CLEARANCE'
 local e=m.realignEscape
 if not blocked and not e then m.realignBlockedSince=nil;return nil end
 local function hold(reason)
  m.message='REALIGN: '..reason
  return {x=s.x,z=s.z,y=s.y,heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,realignEscapeStatus=reason}
 end
 local function preserveHeight()
  if m.approachTransitY then
   m.approachTransitY=math.max(m.approachTransitY,s.y)
   m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
  else m.effectiveCruiseY=math.max(P.cruise(m),s.y) end
 end
 local function stop(reason)
  if e then preserveHeight() end
  if reason:match('complete') and m.approachCurveRecoveryPending then
   m.approachCurveFailed=nil;m.approachCurveRecoveryPending=nil;m.approachRejectedAt=nil;m.approachRejectedDistance=nil
  end
  m.realignEscape=nil;m.realignBlockedSince=nil
  return hold(reason)
 end
 local gaps=R.clearances(s);local lift=P.lift(s)
 local qualified=gaps.ready and P.physics(s) and not s.brakeUnavailable and lift and lift.headroom>=P.reserveRequired(s,false)
  and s.speed<=(e and e.mode=='TRANSLATE' and C.localManeuverSpeed or .2) and math.abs(s.yawRate)<=.25 and s.tilt<2 and finite(gaps.down) and gaps.down>=C.maneuverMinClearance
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not finite(gaps[n]) or gaps[n]<10 then qualified=false end
 end
 for n,h in pairs(s.radar and s.radar.hits or {}) do
  if h.kind=='ship' and not n:match('^down_') then qualified=false end
 end
 local function translationGoal(candidate)
  return {x=candidate.x,z=candidate.z,y=candidate.y,heading=candidate.heading,localManeuver=true,
   localTranslation=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,speedLimit=.18,
   cruiseAltitudeHold=true,realignEscapeStatus='verified translation escape'}
 end
 if not e then
  if not m.realignBlockedSince or s.time<m.realignBlockedSince then m.realignBlockedSince=s.time end
  if s.time-m.realignBlockedSince<3 then return hold('waiting for turning clearance') end
  if not qualified or math.abs(s.vyWorld)>.15 then return hold('no qualified escape alternative') end
  if (m.realignEscapeAttempts or 0)>=3 then return hold('escape budget exhausted') end
  local target=s.y+8
  if target<=C.guardY and finite(gaps.up) and gaps.up>=target-s.y+10 then
   e={mode='CLIMB',y=target,started=s.time}
  else
   local h=math.rad(s.heading);local sin,cos=math.sin(h),math.cos(h)
   local dist=math.min(5,C.localManeuverDistance)
   local candidates={{name='fore',dx=sin,dz=cos,opposite='aft'},{name='aft',dx=-sin,dz=-cos,opposite='fore'},
    {name='port',dx=cos,dz=-sin,opposite='starboard'},{name='starboard',dx=-cos,dz=sin,opposite='port'}}
   local best
   for _,c in ipairs(candidates) do
    local candidate={mode='TRANSLATE',x=s.x+dist*c.dx,z=s.z+dist*c.dz,y=s.y,heading=s.heading,started=s.time}
    local protected=V.protect(s,translationGoal(candidate))
    if not protected.radarHold and protected.localTranslation and protected.reverseAuthorized then
     local improvement=math.min(300,gaps[c.name])-math.min(300,gaps[c.opposite])
     local progress=A.norm(m.dest.x-s.x,m.dest.z-s.z)-A.norm(m.dest.x-candidate.x,m.dest.z-candidate.z)
     local score=improvement+progress
     if not best or score>best then best=score;e=candidate end
    end
   end
   if not e then return hold('roof and horizontal escape blocked') end
  end
  m.realignEscape=e;m.realignEscapeAttempts=(m.realignEscapeAttempts or 0)+1
 end
 if s.time<e.started or s.time-e.started>45 then return stop('escape timeout') end
 if e.mode=='TRANSLATE' then
  if not qualified or math.abs(s.vyWorld)>.25 or math.abs(s.y-e.y)>.5 then return stop('translation escape evidence lost') end
  if A.norm(e.x-s.x,e.z-s.z)<.3 and s.speed<=.15 then return stop('translation escape complete; recheck turn') end
  local escape=translationGoal(e);local protected=V.protect(s,escape)
  if protected.radarHold or not protected.localTranslation or not protected.reverseAuthorized then return stop('translation escape rejected by live guard') end
  m.message='REALIGN: verified translation escape';return escape
 end
 if not qualified or not finite(gaps.up) or gaps.up<math.max(0,e.y-s.y)+10 then return stop('vertical escape evidence lost') end
 if s.y>=e.y-.2 and math.abs(s.vyWorld)<=.15 then return stop('vertical escape complete; recheck turn') end
 local escape=hold('verified vertical escape')
 escape.y=math.max(s.y,e.y);escape.cruiseAltitudeHold=true
 local protected=V.protect(s,escape)
 if protected.radarHold or protected.radarClimbBlocked then return stop('vertical escape rejected by live guard') end
 return escape
end
local function departureCurve(m,s,d,dist,course,canDepart,gas,radarOK)
 if m.localManeuver or m.testFlight or m.siteSearch or m.avoid or m.avoidBlocked or m.liftHold
  or m.departCurveComplete or dist<160 or s.poseValid~=true or s.hasPoseInterval~=true then return nil end
 local plan=m.departCurve;local full=m.balloonCruise=='CRUISE'
 local error=A.angle(course,s.heading)
 if full and (m.departCurveStatus=='ROLLING_JOIN' or not plan and math.abs(error)>150) then
  local turning=m.departCurveStatus=='ROLLING_JOIN'
  if math.abs(error)<=C.alignExit then
   Path.releaseLeg(m,'DEPARTURE','JOINED');m.departCurveComplete=true;m.departCurveStatus='JOINED'
   m.phase='CRUISE';m.aligned=true
   return profile(s,{x=d.x,z=d.z,y=P.cruise(m),heading=course,travel=true,fullCruise=true,cruiseAltitudeHold=true,radarAdvisory=true},false)
  end
  if turning and math.abs(error)>170 and m.departTurnHeading then
   local prior=A.angle(m.departTurnHeading,s.heading)
   if prior*error<0 and math.abs(prior)>1 then error=-error end
  end
  local heading=s.heading+A.clamp(error,-22,22)
  if s.tilt<2 and gas and gas.ready and not gas.fault and (turning or radarOK and canDepart and G.turnDuringClimb(s,math.huge,heading)) then
   if plan then Path.releaseLeg(m,'DEPARTURE','ROLLING_JOIN') end
   m.departCurveStatus='ROLLING_JOIN';m.departTurnHeading=heading;m.phase='REALIGN'
   m.message='Rolling turn towards destination'
   local a=math.rad(heading);local g=profile(s,{x=s.x+20*math.sin(a),z=s.z+20*math.cos(a),y=P.cruise(m),heading=heading,
    travel=true,alignTurn=true,curvedApproach=true,departureCurve=true,radarAdvisory=true,cruiseAltitudeHold=true,verticalCoordinated=true,
    speedLimit=3,approachSpeedTarget=1.6+1.4*(1-math.min(1,math.abs(error)/90)),approachRemaining=dist,
    approachSampleX=s.x,approachSampleZ=s.z,approachEndX=d.x,approachEndZ=d.z,approachCurvature=0,approachStatus='ROLLING_JOIN'},false)
   g.descentLimit=0;return g
  end
  return nil
 end
 local function pause(reason)
  m.departCurveStatus=reason;m.departConcurrentSince=nil;m.departCurvePausedAt=m.departCurvePausedAt or s.time
  m.departCurveStarted=nil
  local target=full and math.max(s.y,P.cruise(m)) or radarOK and math.max(s.y,m.departY) or s.y
  if s.time-m.departCurvePausedAt>=12 and math.abs(s.y-m.departY)<=P.departTolerance() and s.speed<=.2 and math.abs(s.yawRate)<=.25 then
   Path.releaseLeg(m,'DEPARTURE','FALLBACK_REALIGN');m.departCurveComplete=true;m.departCruising=nil;m.departCurveStatus='FALLBACK_REALIGN'
  end
  local g=profile(s,{x=s.x,z=s.z,y=target,heading=s.heading,brakeOnly=true,rotationBlocked=true,
   departureCurvePaused=true,departureVertical=true,verticalCoordinated=true},false)
  if reason=='WAIT_LIFT_RESERVE' and gas and gas.ready and radarOK and canDepart and s.y<target-3 then g.climbLimit=math.min(g.climbLimit,.65);g.vlimit=g.climbLimit end
  if full then g.maneuverCoast=true;g.balloonFill=true end
  g.descentLimit=0;return g
 end
 if not plan then
  if math.abs(A.angle(course,s.heading))<=C.alignExit or not P.physics(s) or s.brakeUnavailable and not full then return nil end
  if m.departCurveRetryAt and s.time<m.departCurveRetryAt then return nil end
  local endpoint=Path.joinTarget(m,s,course,dist)
  local cap=math.min((full or s.y>=m.departY-2.5) and C.approachCurveMaxSpeed or C.approachDescentSpeed,P.approachSpeed(s))
  plan=Path.choose(s,endpoint,{radii={C.approachCurveRadius,64,96},leads={8},maximum=cap,
   yawRate=P.approachYawRate(s),brake=full and P.navigationBrake(s) or P.brake(s),delay=C.brakeDelay,mainRPM=P.approachMainRPM(s),verticalSeconds=0,finalSeconds=0})
  if not plan then m.departCurveRetryAt=s.time+8;m.departCurveStatus='NO_FEASIBLE_EXIT';return nil end
  plan=Path.installLeg(m,s,'DEPARTURE',plan);m.departCurveStatus='PLANNED';m.departCurveStarted=nil;m.departCurvePausedAt=nil
 end
 local q=Path.track(plan,s)
 if q.crossTrack>C.approachCurveMaxError or math.abs(A.angle(q.heading,s.heading))>35 then
  Path.releaseLeg(m,'DEPARTURE','TRACKING_ERROR');m.departCurveStarted=nil;m.departCruising=nil;m.departCurveRetryAt=s.time+4
  if full then m.departCurveStatus='ROLLING_JOIN';return departureCurve(m,s,d,dist,course,canDepart,gas,radarOK) end
  return pause('REPLAN_TRACKING')
 end
 if (q.finalStraight or m.departCurveStarted and math.abs(A.angle(q.heading,course))<=C.alignExit)
  and math.abs(A.angle(course,s.heading))<=C.alignExit and (full and m.departCurveStarted and s.tilt<2 or G.resumeCorridor(s,d,course)) then
  Path.releaseLeg(m,'DEPARTURE','JOINED');m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveComplete=true;m.departCurveStatus='JOINED'
  if full or s.y>=m.departY-2.5 and math.abs(s.vyWorld)<=.5 and m.reserveAvailable and P.lift(s) then
   m.phase='CRUISE';m.aligned=true;m.departCruising=nil;m.departBlocker=nil;m.departSettled=nil
   return profile(s,{x=d.x,z=d.z,y=P.cruise(m),heading=course,travel=true,fullCruise=true,cruiseAltitudeHold=true,radarAdvisory=full or nil},false)
  end
  return nil
 end
 local lift=P.lift(s)
 local race=m.reserveReason=='LIFT_RESERVE_UNKNOWN' or m.reserveReason=='LIFT_RESERVE_RACE_PAUSED'
 local retained=race and m.departCurveStarted and s.speed>.1 and P.lift(s,true)
 retained=retained and retained.quality=='RETAINED' and retained.headroom>0 and retained or nil
 if full then m.departCurveLevel=true
 elseif s.y<m.departY-3 then m.departCurveLevel=nil
 elseif s.y>=m.departY-2.5 and math.abs(s.vyWorld)<=.5 and m.reserveAvailable and lift then m.departCurveLevel=true end
 local cap=math.min(m.departCurveLevel and C.approachCurveMaxSpeed or C.approachDescentSpeed,P.approachSpeed(s))
 local corridor,why=G.turnDuringClimb(s,m.departCurveStarted and math.huge or cap+.1,q.heading)
 local levelTracking=m.departCurveLevel and m.departCurveStarted and s.tilt<2 and math.abs(s.vyWorld)<=.35 and gas and gas.ready and not gas.fault
 local qualified=full and canDepart and radarOK and gas and gas.ready and not gas.fault and s.tilt<2 and (m.departCurveStarted or corridor) or levelTracking or (m.reserveAvailable and lift or retained) and radarOK and canDepart and gas and gas.ready and s.vyWorld>=(m.departCurveLevel and -.35 or -.10) and corridor
 if not qualified then
  return pause(not radarOK and 'WAIT_RADAR' or not canDepart and 'WAIT_TAKEOFF_CLEARANCE'
   or not (gas and gas.ready) and 'WAIT_GAS' or not (m.reserveAvailable and lift or retained) and 'WAIT_LIFT_RESERVE'
   or s.vyWorld<(m.departCurveLevel and -.35 or -.10) and 'WAIT_VERTICAL_SPEED' or why or 'WAIT_CORRIDOR')
 end
 m.departConcurrentSince=m.departConcurrentSince or s.time
 if not full and not m.departCurveStarted and s.time-m.departConcurrentSince<C.approachEntryDwell then
  m.departCurveStatus='QUALIFYING'
  local g=profile(s,{x=s.x,z=s.z,y=math.max(s.y,m.departY),heading=s.heading,brakeOnly=true,
   rotationBlocked=true,departureCurvePaused=true,departureVertical=true,verticalCoordinated=true},false)
  g.climbLimit=math.min(g.climbLimit,.65);g.vlimit=g.climbLimit;g.descentLimit=0;return g
 end
 local reference=Path.reference(plan,q,s,cap,P.approachYawRate(s),m.departCurveLevel and P.navigationBrake(s) or P.brake(s),C.brakeDelay,P.approachMainRPM(s))
 local speed=reference.speed
 if retained then speed=math.min(speed,s.speed) end
 local goal=profile(s,{x=q.x,z=q.z,y=full and P.cruise(m) or retained and math.max(s.y,m.departY) or m.departY,heading=q.heading,travel=true,alignTurn=true,curvedApproach=true,
  departureCurve=true,radarAdvisory=m.departCurveLevel or nil,climbTransit=not m.departCurveLevel or nil,curveClimb=s.y<m.departY-.5 or nil,cruiseAltitudeHold=true,verticalCoordinated=true,
  speedLimit=cap,approachSpeedTarget=speed,approachRemaining=q.remaining,approachRadius=plan.radius,approachCurvature=q.curvature,
  approachEndX=plan.endX,approachEndZ=plan.endZ,approachEndHeading=plan.endHeading,approachCrossTrack=q.crossTrack,
  approachSampleX=s.x,approachSampleZ=s.z,approachStatus='DEPARTURE_TRACKING'},false)
 if not m.departCurveLevel then goal.climbLimit=math.min(goal.climbLimit,.65);goal.vlimit=goal.climbLimit end
 goal.descentLimit=not full and m.departCurveLevel and not retained and math.min(.35,goal.descentLimit) or 0
 local checked=V.protect(s,goal)
 if checked.radarHold then
  if m.departCurveLevel then return checked end
  return V.protect(s,pause(checked.radarHoldReason or 'LIVE_GUARD'))
 end
 m.departCurveStarted=true;m.departCurvePausedAt=nil;m.departCruising=true;m.departTurnHeading=s.heading;m.departCurveStatus=retained and 'RETAINED' or 'TRACKING'
 m.message='Planned curved departure - climbing and joining route'
 return goal
end
function G.navigate(M,m,s,gas)
 m.departBlocker=nil;m.arrivalBlocker=nil
 if not m.dest then
  if (m.phase=='HOLD' or m.phase=='FAULT') and not m.hold then m.hold={x=s.x,y=s.y,z=s.z,heading=s.heading} end
  if m.hold then return {x=m.hold.x,z=m.hold.z,y=m.hold.y,heading=m.hold.heading,vlimit=0.3,noTranslate=m.phase=='FAULT',brakeOnly=(m.phase=='HOLD' or m.phase=='WAIT_CLEARANCE') and s.speed>0.6} end
  return nil -- initial standby: attitude and heading only, leave gas settings intact
 end
 local d=m.dest;local dist=A.norm(d.x-s.x,d.z-s.z)
 if m.arrivalReposition then m.localManeuver=nil;m.routeMode=nil end
 local g={x=d.x,z=d.z,heading=m.arrivalHeading,vlimit=C.climbSpeed,localManeuver=m.localManeuver or nil}
 local radar=s.radar;local ground=G.terrain(s)
 local floor=V.floorY(s)
 local requested=L.requestedHeight(s,d.clearance,s.time)
 local seaLimited=requested~=nil and requested<floor
 local target=requested and math.max(requested,floor) or nil
 local validTarget=target and target<=M.guard and target>=M.minY and target>=floor
 local gap=target and s.y-target or nil
 if m.phase=='WAIT_CAPTAIN_DECISION' then
  local a=L.assess(s,d,m.arrivalHeading,s.time)
  if a.assessmentStatus~='SAFE' then return Arrival.waitDecision(m,s,a) end
  m.phase='ALIGN';m.arrivalDecisionId=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 end
 local parked=not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local centerOK,centerReason=R.arrivalEvidence(s,d.clearance,M.clearanceTolerance,seaLimited)
 if parked then
  if not ground or not R.clearances(s).ready or dist>1 or math.abs(A.angle(m.arrivalHeading,s.heading))>C.arrivalPrecisionHeading then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
   m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil
   m.arrivalBlocker='PARKED_HOLD';m.message='Arrival disturbed - holding parked ship safely'
   return {x=s.x,z=s.z,heading=s.heading,y=math.max(s.y,floor,ground and target or s.y),brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
  end
  if m.phase~='ARRIVED' and m.phase~='DESCEND' then m.phase='ALIGN' end
 end
 if m.returning and m.savedArrived and dist<=C.localManeuverDistance then
  m.phase='ALIGN';m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.routeMode=nil
  local gaps=R.clearances(s)
  if dist>C.arrivalCorrectionEnter or s.speed>C.arrivalCorrectionSettleSpeed then
   local heading=math.abs(A.angle(m.arrivalHeading,s.heading))<=2 and m.arrivalHeading or s.heading
   local y=m.arrivalRecoveryY or math.max(s.y,floor,ground and radar.surfaceRefY+C.takeoffClearance+1 or s.y)
   m.arrivalRecoveryY=y
   local localGoal={x=d.x,z=d.z,y=y,heading=heading,localManeuver=true,localTranslation=true,
    speedLimit=C.localManeuverSpeed,precisionDriveLimit=C.localManeuverRPM,descentLimit=0,climbLimit=.35,vlimit=.35}
   if ground and gaps.ready and finite(gaps.down) and gaps.down>=C.minTravelClearance
    and s.y>=y-.5 and not V.protect(s,localGoal).radarHold then
    m.message='Parked position correction without route turn';m.arrivalBlocker='POSITION_CORRECTION'
    return localGoal
   end
   m.message='Parked correction - restoring local clearance';m.arrivalBlocker='MANEUVER_HEIGHT'
   return {x=s.x,z=s.z,y=y,heading=s.heading,brakeOnly=true,rotationBlocked=true,arrivalRecovery=true,climbLimit=.35,descentLimit=0,vlimit=.35}
  end
  m.arrivalRecoveryY=nil
  return Arrival.step(M,m,s,g,d,dist,radar,ground,floor,target,seaLimited,validTarget,gap,false,centerOK,centerReason)
 end
 if m.phase=='DEPART' and m.distanceTotal and m.distanceTotal<=1 and dist<=1
  and not m.testFlight and not m.departBraking and ground and R.clearances(s).ready
  and P.physics(s) and not s.brakeUnavailable and s.speed<=C.arrivalAlignSpeed then
  m.phase='ALIGN';m.effectiveCruiseY=s.y;m.liftHold=nil
 end
 if m.phase=='DEPART' then
  if m.departBraking then
   if s.speed>.3 then
    return {x=s.x,z=s.z,y=s.y,heading=s.heading,brakeOnly=true,emergencyBrake=true,rotationBlocked=true,descentLimit=0,climbLimit=.35}
   end
   m.departBraking=nil;m.depart.x=s.x;m.depart.z=s.z;m.depart.heading=s.heading
  end
  local clearance=ground and radar.clearance>=C.takeoffClearance
  local canDepart=clearance or (radar and radar.ready and radar.kind=='NO RETURN' and (s.y-m.depart.y>=C.takeoffRise or (finite(radar.range) and radar.range>=C.takeoffClearance)))
  if not C.requireRadarDeparture and s.y-m.depart.y>=C.takeoffRise then canDepart=true end
  local radarOK=not C.requireRadarDeparture or (radar and radar.ready and (ground or radar.kind=='NO RETURN'))
  if radarOK then m.departRadarHold=nil end
  if m.balloonCruise=='FILL' then
   if m.balloonReady and canDepart and s.tilt<2 then
    m.balloonCruise='CRUISE';m.effectiveCruiseY=math.min(C.guardY,math.ceil((s.y+math.max(0,s.vyWorld)*2)/2)*2);m.departY=m.effectiveCruiseY
    m.phase='CRUISE';m.liftHold=nil;m.departBraking=nil;m.aligned=true
   else
    m.departBlocker=m.balloonReady and 'CLEARANCE_OR_ATTITUDE' or 'BALLOON_FILL';m.message='Filling all balloons to capacity'
    local fill=profile(s,{x=s.x,z=s.z,y=C.guardY,heading=s.heading,balloonFill=true,brakeOnly=true,noTranslate=true,rotationBlocked=true},false)
    fill.descentLimit=0;return fill
   end
  else
  local blocker
  if not radarOK then blocker='RADAR'
  elseif not canDepart then blocker='CLEARANCE'
  elseif math.abs(s.y-m.departY)>P.departTolerance() then blocker='ALTITUDE'
  elseif math.abs(s.vyWorld)>0.25 then blocker='VERTICAL_SPEED'
  elseif s.tilt>=2 then blocker='TILT'
  elseif math.abs(s.yawRate)>0.5 then blocker='YAW_RATE'
  elseif not m.departTurnHeading and math.abs(A.angle(m.depart.heading,s.heading))>C.alignExit then blocker='HEADING'
  elseif s.speed>0.3 then blocker='HORIZONTAL_SPEED'
  elseif not gas or not gas.ready then blocker='GAS'
  end
  local physicalSettled=not blocker
  if not blocker and not m.reserveReady then blocker='LIFT_RESERVE' end
  local settled=not blocker
  local course=dist>.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading
  local exit=departureCurve(m,s,d,dist,course,canDepart,gas,radarOK)
  if exit then if m.phase=='DEPART' then m.departBlocker=blocker or m.departCurveStatus end;return exit end
  local retained=(m.reserveReason=='LIFT_RESERVE_UNKNOWN' or m.reserveReason=='LIFT_RESERVE_RACE_PAUSED') and m.departCruising and s.speed>.1 and P.lift(s,true)
  retained=retained and retained.quality=='RETAINED' and retained.headroom>0 and retained or nil
  local concurrent=not m.localManeuver and not m.testFlight and not m.liftHold
   and dist>math.max(C.localManeuverDistance,2*P.stopDistance(s.speed,P.brake(s),C.brakeDelay))
   and (m.reserveAvailable or retained or m.departCruising and P.lift(s) and P.lift(s).headroom>.5 and gas and gas.ready
    and (m.reserveReason=='NO_PROPULSION_RESERVE' or m.reserveReason=='COLLECTIVE_HIGH' or m.reserveReason=='VERTICAL_SPEED')) and radarOK and canDepart and s.vyWorld>=-.10
   and G.resumeCorridor(s,d,course) and (m.departCruising or s.speed<=C.approachDescentSpeed+.1)
  if concurrent then m.departConcurrentSince=m.departConcurrentSince or s.time else m.departConcurrentSince=nil end
  local concurrentReady=concurrent and (m.departCruising or s.time-m.departConcurrentSince>=C.approachEntryDwell)
  if concurrentReady and not retained and m.reserveAvailable and (m.departCruising or m.reserveReady)
   and math.abs(s.y-m.departY)<=math.max(P.departTolerance(),2.5) and s.vyWorld<=.5 then
   m.phase='CRUISE';m.aligned=true;m.departCruising=nil;m.departBlocker=nil;m.departSettled=nil
   return profile(s,{x=d.x,z=d.z,y=P.cruise(m),heading=course,travel=true,fullCruise=true,cruiseAltitudeHold=true},false)
  end
  m.departBlocker=blocker or 'DWELL'
  m.departSettled=physicalSettled and (m.departSettled or s.time) or nil
  if settled and m.departSettled and s.time-m.departSettled>=2 then
   m.phase=dist<=1 and 'ALIGN' or m.localManeuver and 'ALT_HOLD' or 'REALIGN';m.message='Climb complete - aligning';m.departBlocker=nil
  else
   g.x,g.z,g.heading=m.depart.x,m.depart.z,m.depart.heading
   g.y=m.departY
   if not radarOK then m.departRadarHold=m.departRadarHold or math.min(m.departY,s.y);g.y=m.departRadarHold;m.message='Waiting for downward radar'
   elseif settled then m.message='Settling at cruise altitude'
   else m.message='Climbing vertically to cruise altitude' end
   local turnQualified=not m.localManeuver and not m.testFlight and radarOK and canDepart and gas and gas.ready and not m.liftHold
    and (m.reserveReady or m.reserveReason=='DWELL' or m.reserveReason=='VERTICAL_SPEED') and G.turnDuringClimb(s)
   if turnQualified then m.departTurnSince=m.departTurnSince or s.time else m.departTurnSince=nil end
   if turnQualified and (not m.departTurnInterrupted or s.time-m.departTurnSince>=C.approachEntryDwell) then
    m.departTurnInterrupted=nil
    m.departTurnHeading=dist>1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or m.arrivalHeading
    g.heading=m.departTurnHeading;g.alignTurn=true;g.departureTurn=true;g.brakeOnly=true
    m.message='Climbing and aligning concurrently'
   elseif m.departTurnHeading then
    if not m.departCruising then m.departTurnInterrupted=true end
    m.departTurnHeading=s.heading;g.heading=s.heading;g.rotationBlocked=true
   end
   if concurrentReady and (m.departCruising or s.y<m.departY-P.departTolerance()) then
    m.departCruising=true;m.departTurnHeading=course
    g.x,g.z,g.heading=d.x,d.z,course;g.travel=true;g.fullCruise=not retained and m.reserveAvailable==true
    g.alignTurn=false;g.brakeOnly=false;g.rotationBlocked=nil;g.departureTurn=nil
    g.climbTransit=true;g.verticalCoordinated=true
    g.speedLimit=retained and math.min(C.referenceSpeed,s.speed) or m.reserveAvailable and P.departureSpeed(s) or C.approachDescentSpeed
    m.message='Climbing and advancing in verified corridor'
   elseif m.departCruising then
    m.departCruising=nil;m.depart.x,m.depart.z=s.x,s.z
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.brakeOnly=true;g.rotationBlocked=true;g.alignTurn=false;g.departureTurn=nil
   end
   g.departureSettling=radarOK and canDepart and math.abs(s.y-m.departY)<=P.departTolerance()
   g.preferGas500=false
   if radarOK and not g.travel and not g.alignTurn and g.y>s.y+.05 then
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.brakeOnly=true;g.rotationBlocked=true;g.departureVertical=true
    g=profile(s,g,false);g.descentLimit=0;return g
   end
   return profile(s,g,false)
  end
  end
 end
 local course=dist>0.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading
 local courseError=math.abs(A.angle(course,s.heading))
 if m.localManeuver and (m.phase=='ALT_HOLD' or m.phase=='CRUISE') then
  if dist<=1 and s.speed<.3 then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil
  elseif dist>C.localManeuverDistance then
   m.localManeuver=nil;g.localManeuver=nil;m.routeMode=nil;m.effectiveCruiseY=C.cruiseY
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.departY=math.min(C.guardY,math.max(s.y,C.cruiseY));m.departSettled=nil
   m.phase='DEPART';m.message='Local maneuver exceeded bounds - reacquiring route'
   g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=m.departY;g.brakeOnly=true;return profile(s,g,false)
  else
   m.phase='ALT_HOLD';m.message='Local precision maneuver';m.routeMode='local';g.localTranslation=true
   g.heading=m.depart.heading;g.y=P.cruise(m);g.travel=false;g.fullCruise=false
   g.speedLimit=C.localManeuverSpeed;g.precisionDriveLimit=C.localManeuverRPM
   return profile(s,g,false)
  end
 end
 if m.balloonCruise=='CRUISE' and not m.approachCurve and not m.departCurveComplete and (m.departCurve or m.departCurveStatus=='ROLLING_JOIN' or courseError>C.alignEnter) then
  local ready=radar and radar.ready and (ground or radar.kind=='NO RETURN')
  local exit=departureCurve(m,s,d,dist,course,ready and (not ground or radar.clearance>=C.takeoffClearance),gas,ready)
  if exit then if m.departCurve then m.phase='REALIGN' end;return exit end
 end
 local curved=curvedApproach(m,s,d,dist,courseError,ground,floor,parked)
 if curved then return curved end
 if m.approachCapture and dist>1 and dist<=C.approachCaptureDistance and s.time-(m.approachCaptureSince or s.time)<C.approachCaptureTimeout then
  local localGoal={x=d.x,z=d.z,y=math.max(floor,m.approachCaptureY or s.y),heading=m.arrivalHeading,localManeuver=true,localTranslation=true,
   speedLimit=C.localManeuverSpeed,precisionDriveLimit=C.localManeuverRPM,cruiseAltitudeHold=true,descentLimit=0,climbLimit=.35,approachStatus='CAPTURE'}
  if s.speed<=C.localManeuverSpeed+.1 and not V.protect(s,localGoal).radarHold then m.phase='ALIGN';return localGoal end
  if G.turnDuringClimb(s,.45) and math.abs(A.angle(m.arrivalHeading,s.heading))>C.localManeuverHeading then
   return {x=s.x,z=s.z,y=s.y,heading=m.arrivalHeading,alignTurn=true,brakeOnly=true,climbLimit=.35,descentLimit=0,cruiseAltitudeHold=true,approachStatus='CAPTURE_ALIGN'}
  end
  return {x=s.x,z=s.z,y=math.max(floor,m.approachCaptureY or s.y),heading=s.heading,brakeOnly=true,rotationBlocked=true,climbLimit=.35,descentLimit=0,cruiseAltitudeHold=true,approachStatus='CAPTURE_SETTLE'}
 end
 if m.approachCapture then m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil end
 if not parked and not m.liftHold and not m.arrivalReposition and not m.avoid and not m.avoidBlocked
  and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN')
  and dist>.35 and dist<=C.reverseCorrectionDistance then
  local reverseHeading=m.routeMode=='reverse' and m.reverseHeading or s.heading
  local reverseGoal={x=d.x,z=d.z,y=P.cruise(m),heading=reverseHeading,
   reverseCorrection=true,reverseCruiseY=P.cruise(m),speedLimit=C.reverseCorrectionSpeed,
   precisionDriveLimit=C.reverseCorrectionRPM}
  if R.reverseAllowed(s,reverseGoal,R.clearances(s))
   and (m.routeMode=='reverse' or P.routeSeconds(s,d,m.arrivalHeading,'reverse')+C.alignSettle<P.routeSeconds(s,d,m.arrivalHeading,'forward')) then
   m.routeMode,m.reverseHeading='reverse',reverseHeading
   m.phase='ALT_HOLD';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
   m.message='Short reverse correction at cruise altitude'
   return profile(s,reverseGoal,false)
  end
  if m.routeMode=='reverse' then
   m.routeMode,m.reverseHeading=nil,nil
   if s.speed>.1 then
    m.phase='REALIGN';m.alignSince=nil;m.aligned=false
    return profile(s,{x=s.x,z=s.z,y=P.cruise(m),heading=s.heading,brakeOnly=true,emergencyBrake=true,rotationBlocked=true},false)
   end
  end
  if dist>1 and courseError>90 and math.abs(s.y-P.cruise(m))<=C.reverseCorrectionAltitude and s.speed<=.3 then
   m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=P.cruise(m);m.alignSince=nil;m.aligned=false
  end
 end
 if dist<=.35 then m.routeMode,m.reverseHeading=nil,nil end
 if (m.phase=='CRUISE' or m.phase=='ALT_HOLD') and dist>18 and courseError>C.alignEnter then
  m.phase='REALIGN';m.alignSince=nil;m.aligned=false;m.approachHeading=nil
 end
 local approachDistance=m.arrivalReposition and .35 or 1
 local approachY=m.arrivalRepositionY or m.approachTransitY or P.cruise(m)
 if m.phase=='REALIGN' then
  if dist<=approachDistance and s.speed<0.3 then m.phase='ALIGN';m.alignSince=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil
  else
   local safe=courseError<=C.alignExit and math.abs(s.yawRate)<=0.5 and s.tilt<2
   if safe then m.alignSince=m.alignSince or s.time else m.alignSince=nil end
   if safe and (m.alignSince and s.time-m.alignSince>=C.alignSettle or (not m.aligned and courseError<0.1 and math.abs(s.yawRate)<0.1)) then
    m.phase='CRUISE';m.aligned=true;m.alignSince=nil;m.realignEscape=nil;m.realignBlockedSince=nil
    if m.approachCurveRecoveryPending then m.approachCurveFailed=nil;m.approachCurveRecoveryPending=nil end
   else
    g.heading=course;g.y=approachY;g.alignTurn=true;g.brakeOnly=true;g.preferGas500=false
    m.message='Aligning for cruise - braking translation'
    if not m.testFlight and not m.avoid and not m.avoidBlocked and not m.arrivalReposition and not m.liftHold
     and m.reserveReady and courseError>C.alignExit and courseError<=30 and s.speed<=.3 and G.turnDuringClimb(s) then
     g.overlapTurn=true;g.brakeOnly=false;g.speedLimit=math.min(.22,C.localManeuverSpeed);g.precisionDriveLimit=C.precisionMax
     m.message='Aligning with bounded forward translation'
    end
    if ground and radar.clearance<C.minTravelClearance then
     g.heading=s.heading;g.alignTurn=false;g.overlapTurn=nil;g.brakeOnly=true;g.y=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance));m.alignSince=nil
     m.message='Low clearance - climb before turning'
    end
    local escape=g.alignTurn and realignEscape(m,s,g)
    if escape then return escape end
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
   g.radarAdvisory=not (m.testFlight or m.arrivalReposition or m.avoid or m.avoidBlocked or m.siteSearch or m.localManeuver)
   local lowY=G.approachHeight(s,floor,ground)
   local glideLift=P.lift(s)
   local glideCap=glideLift and glideLift.headroom>=P.reserveRequired(s,false)+2 and P.departureSpeed(s) or C.approachDescentSpeed
   local glideWindow=lowY and math.max(0,s.y-lowY)/C.transitSinkMax*math.min(glideCap,math.max(s.speed,C.approachDescentSpeed))+C.approachDescentDistance+P.stopDistance(s.speed,P.navigationBrake(s),C.brakeDelay) or 0
    local approachReady=not parked and not m.testFlight and not m.arrivalReposition and not m.avoid and not m.avoidBlocked and not m.liftHold
     and not m.cruiseRiseTarget and lowY and not (m.balloonCruise=='CRUISE' and math.abs(A.angle(m.arrivalHeading,s.heading))>=30 and dist>C.approachDescentDistance+P.stopDistance(s.speed,P.navigationBrake(s),C.brakeDelay)) and (m.approachPrebrake or m.approachTransitY or dist<=math.max(P.approachWindow(s,s.y-lowY),glideWindow)) and courseError<=5 and G.turnDuringClimb(s,math.huge)
   if not m.approachTransitY then
    m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
   end
   if approachReady and m.approachTransitY then
    m.approachTransitY=math.min(P.cruise(m),math.max(lowY,m.approachTransitY))
   end
   if m.approachTransitY then
    local error=math.abs(s.y-m.approachTransitY)
    local vertical=math.abs(s.vyWorld)
    if error>.75 or vertical>.25 then
     m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
    elseif not m.approachTransitSettled then
     if approachReady and error<=.5 and vertical<=.15 then
      if not m.approachTransitSettleSince or s.time<m.approachTransitSettleSince then m.approachTransitSettleSince=s.time end
      if s.time-m.approachTransitSettleSince>=C.approachEntryDwell then m.approachTransitSettled=true end
     else m.approachTransitSettleSince=nil end
    end
   end
   if approachReady and not m.approachTransitSettled and (lowY<approachY-1 or m.approachTransitY) then
    m.approachPrebrake=true
    local remaining=math.max(0,dist-C.approachDescentDistance)
    local a=math.min(P.navigationBrake(s),C.approachComfortDecel)
    g.speedLimit=math.max(C.approachDescentSpeed,math.sqrt(C.approachDescentSpeed^2+2*a*remaining)-a*C.brakeDelay)
    local glide=glideCap>C.approachDescentSpeed and (s.y-(m.approachTransitY or lowY)>3 or m.approachTransitY and s.speed>C.approachDescentSpeed+.1 and s.y>m.approachTransitY+.5)
    if glide or s.speed<=C.approachDescentSpeed+.1 then
     m.approachTransitY=m.approachTransitY or math.min(P.cruise(m),lowY)
     g.y=m.approachTransitY;g.transitDescent=true;g.transitGlide=glide or nil
     g.speedLimit=glide and glideCap or C.approachDescentSpeed
     m.message='Cruise approach - descending within observed clearance'
    end
   elseif not m.approachTransitY or m.approachTransitSettled then m.approachPrebrake=nil end
   if m.approachTransitY and not g.transitDescent then
    g.y=math.max(s.y,m.approachTransitY);g.descentLimit=0
   end
   if m.arrivalReposition then g.heading=course;g.speedLimit=.35;g.precisionDriveLimit=24
   else
    if dist<=C.approachHeadingLockDistance then
     m.approachHeading=m.approachHeading or s.heading;g.heading=m.approachHeading
    else m.approachHeading=nil;g.heading=course end
   end
   if not m.arrivalReposition and not m.testFlight and not m.liftHold and not m.avoid and not m.avoidBlocked
    and m.reserveReady and ground and .3<s.speed and s.speed<=.6 and dist<=1 and math.abs(A.angle(m.arrivalHeading,s.heading))<=30
    and G.turnDuringClimb(s,.6) then
    local h=A.norm(s.vxWorld,s.vzWorld)
    local stop=P.stopDistance(h,P.brake(s),C.brakeDelay)
    if h>0 and A.norm(d.x-(s.x+stop*s.vxWorld/h),d.z-(s.z+stop*s.vzWorld/h))<=1 then
     g.heading=m.arrivalHeading;g.alignTurn=true;g.brakeOnly=true;g.travel=false;g.fullCruise=false;g.cruiseAltitudeHold=false;g.overlapBrake=true
     g.transitDescent=nil;g.y=math.max(s.y,g.y)
     m.message='Settling approach while aligning final heading'
    end
   end
   if ground and radar.clearance<C.minTravelClearance then
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.travel=false;g.fullCruise=false;g.brakeOnly=true;g.overlapBrake=nil
    g.y=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance));m.message='Low clearance - climb before travel'
   end
   local profiled=profile(s,g,false)
   if m.approachTransitY and not g.transitDescent then profiled.descentLimit=0 end
   return profiled
  end
  m.phase='ALIGN';m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=nil
 end
 return Arrival.step(M,m,s,g,d,dist,radar,ground,floor,target,seaLimited,validTarget,gap,parked,centerOK,centerReason)
end
return G
