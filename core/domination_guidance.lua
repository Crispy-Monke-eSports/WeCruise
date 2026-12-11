-- Guidance owns local departure and en-route goal construction, not authority or actuator writes.
local A=require('domination_math');local C=require('domination_config')
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local R=require('domination_radar');local L=require('domination_arrival')
local Arrival=require('domination_arrival_guidance');local Path=require('domination_approach_path');local Environment=require('domination_environment');local Motion=require('domination_motion_policy');local G={}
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
  -- The local leg includes a final swept turn, so use the full turn
  -- margin and include climb/descent overhead in the time comparison.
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
-- Select a lower rolling-corridor altitude only from a complete, fresh radar
-- snapshot. Fixed beams are not a terrain map; the live guard remains active.
function G.dynamicAltitude(s,d)
 local dist=A.norm(d.x-s.x,d.z-s.z)
 if dist<=1 or (C.dynamicCruiseRolling==false and dist>C.dynamicCruiseDistance) or not finite(d.clearance) or not G.terrain(s) or not P.physics(s) or s.brakeUnavailable then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.up) or not finite(gaps.down) or not gaps.radius then return nil end
 -- Project the destination onto the currently observed body axes; require
 -- extra space for the entire hull/turn and a conservative braking reserve.
 -- Longer legs revalidate a rolling corridor instead of pretending that the
 -- finite scan covers the entire destination.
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
-- Plan once from a live pose to the operator's final position AND heading.
-- Execution remains a rolling, radar-checked maneuver. Never treat a path
-- through unobserved space as an obstacle-free flight clearance.
-- Altitude is a rolling profile, not a property of the horizontal path.
function G.approachHeight(s,floor,ground)
 if not ground then return nil end
 local gaps=R.clearances(s)
 if not gaps.ready or not finite(gaps.down) then return nil end
 local _,_,stop=V.stopping(s,math.huge,false,C.seaBrakeDelay+C.gasInterval)
 return math.max(s.radar.surfaceRefY+C.dynamicCruiseBuffer,
  floor+C.dynamicCruiseBuffer,s.y-gaps.down+C.dynamicCruiseBuffer)+math.max(C.approachTerrainMargin,stop)
end
-- Observed contacts can only RAISE a planned height. Sample the local
-- path, never infer clearance of unseen volumes between rays.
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
 if m.testFlight or m.avoid or m.avoidBlocked or m.arrivalReposition or m.localManeuver or m.liftHold or parked or m.siteSearch then
  if active or m.approachCurvePause then
   m.approachCurveAbortReason=m.liftHold and 'LIFT_HOLD' or (m.avoid or m.avoidBlocked) and 'DETOUR' or m.arrivalReposition and 'ARRIVAL_REPOSITION' or m.localManeuver and 'LOCAL_MANEUVER' or parked and 'PARKED' or m.siteSearch and 'SITE_SEARCH' or 'TEST_FLIGHT'
  end
  m.approachCurve=nil;m.approachCurvePause=nil;m.approachExecution=nil;return nil
 end
 if not active and (m.approachCurveFailed or m.approachCurveComplete or (m.phase~='CRUISE' and m.phase~='ALT_HOLD')) then return nil end
 local lowY=G.approachHeight(s,floor,ground)
 local capability=Motion.reserve(s,active~=nil)
 local lift=capability.lift
 local tangent=active and Path.sample(active,math.min(active.length,active.progress+C.approachCurveLookahead)).heading
 local corridor,corridorReason=G.turnDuringClimb(s,math.huge,tangent or (m.approachCurveCommitted and s.heading or nil))
 local qualificationReason=not lowY and 'TERRAIN_UNAVAILABLE' or not corridor and corridorReason or capability.mode=='BRAKE' and capability.reason or nil
 local qualified=qualificationReason==nil
 local gaps=R.clearances(s)
 local function hold(reason,soft)
  m.approachCurveAbortReason=reason
  -- A tracking error is not itself collision evidence. Service braking
  -- is sufficient unless the independent live guard requires more.
  m.approachPauseHard=m.approachPauseHard or not soft or not qualified
  m.approachCurvePause=m.approachCurvePause or s.time
  m.approachPauseY=m.approachPauseY or math.max(s.y,floor)
  m.message='Curved approach paused: '..reason
  return {x=s.x,z=s.z,heading=s.heading,y=math.max(m.approachPauseY,floor),brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,cruiseAltitudeHold=true,approachStatus='PAUSED',approachAbortReason=reason,motionConstraint='PLANNING_SERVICE_STOP'}
 end
 local function abort(reason,soft,qualificationPause)
  m.approachCurve=nil;m.approachExecution=nil;m.approachCurveReadySince=nil
  -- Pause altitude is independent of the planned transit height.
  -- Losing evidence is not proof that the geometry failed. Keep the
  -- terminal commitment and consume retries only for failed plans.
  if not qualificationPause then m.approachCurveAttempts=(m.approachCurveAttempts or 0)+1 end
  local g=hold(reason,soft)
  if (m.approachCurveAttempts or 0)>=C.approachCurveRetries or dist<C.approachCurveMinDistance then
   m.approachCurveFailed=true;m.approachCurvePause=nil;m.phase='REALIGN';m.aligned=false;m.alignSince=nil
  end
  return g
 end
 -- A reserve gap is an execution constraint, not a geometric failure.
 -- Keep the actual plan/progress and let the independent live guard
 -- grade the braking request. No hard-stop latch in navigation.
 if active then
  local execution=Motion.advance(m.approachExecution,s,capability,lowY~=nil and corridor)
  m.approachExecution=execution
  if execution.mode=='FALLBACK' then
   m.approachCurve=nil;m.approachCurvePause=nil;m.approachCurveFailed=true;m.approachCurveRecoveryPending=nil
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
    descentLimit=0,climbLimit=.35,cruiseAltitudeHold=true,approachStatus='RESOURCE_PAUSED',
    approachAbortReason=execution.reason,motionConstraint='LIFT_RESERVE'}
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
 local brake=P.brake(s)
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
  if not plan or plan.estimatedSeconds>direct+C.approachCurveTimeAllowance then return nil,plan and 'TIME_COST' or 'NO_FEASIBLE_PATH' end
  return plan
 end
 if not active then
  if not qualified or dist<C.approachCurveMinDistance or (not m.approachCurveCommitted and (dist>window
   or courseError>10 or math.abs(A.angle(m.arrivalHeading,s.heading))<30)) then return nil end
  if m.approachRejectedAt and (s.time-m.approachRejectedAt<8 or math.abs(dist-m.approachRejectedDistance)<8) then return nil end
  local plan,reason=candidate()
  if not plan then m.approachRejectedAt=s.time;m.approachRejectedDistance=dist;m.approachCurveAbortReason=reason;return nil end
  m.approachCurve=plan;active=plan;m.approachExecution=nil;m.approachCurveCommitted=true;m.approachCurveAbortReason=nil
 end
 if not qualified then return abort(qualificationReason,false,true) end
 local q=Path.track(active,s)
 local mismatch=q.crossTrack>C.approachCurveMaxError and 'CROSS_TRACK' or math.abs(A.angle(q.heading,s.heading))>35 and 'HEADING_TRACK' or nil
 local replanned=false
 if mismatch and lift.quality=='RETAINED' then return abort(mismatch,true,true) end
 if mismatch then
  -- Replan from actual position, course and speed while still moving.
  -- The new goal must pass the same corrected swept/stopping guard below.
  local replacement=dist>=C.approachCurveMinDistance and (m.approachCurveAttempts or 0)+1<C.approachCurveRetries and candidate()
  if not replacement then return abort(mismatch,true) end
  m.approachCurveAttempts=(m.approachCurveAttempts or 0)+1
  m.approachCurve= replacement;active=replacement;q=Path.track(active,s)
  m.approachCurveAbortReason='REPLANNED_'..mismatch;replanned=true
 end
 if dist<=C.approachCaptureDistance and s.speed<=.3 and math.abs(A.angle(m.arrivalHeading,s.heading))<=C.localManeuverHeading then
  m.approachCurve=nil;m.approachExecution=nil;m.approachCurveComplete=true;m.approachCurveAbortReason=nil;m.approachTransitY=nil;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=nil
  m.phase='ALIGN';m.holdY=nil;m.arrivalAligned=false;m.arrivalAlignSince=nil;m.approachCapture=true;m.approachCaptureY=s.y;m.approachCaptureSince=s.time;return nil
 end
 if q.remaining<.5 and dist>C.approachCaptureDistance then return abort('TERMINAL_TRACK',true) end
 lowY=G.approachTerrainFloor(s,active,lowY)
 local elapsed=m.approachHeightTime and A.clamp(s.time-m.approachHeightTime,0,.5) or 0
 local descentSeconds=math.max(0,s.y-lowY)/math.max(.05,C.transitSinkMax)
 local descentWindow=descentSeconds*maximum+C.approachFinalStraight+P.stopDistance(s.speed,brake,C.brakeDelay)
 local waitForDescent=not m.approachTransitY and q.remaining>descentWindow
 local y=waitForDescent and math.max(s.y,lowY) or math.max(lowY,(m.approachTransitY or lowY)-C.approachTerrainLowerRate*elapsed)
 m.approachHeightTime=s.time
 if y>C.guardY then return abort('ALTITUDE_GUARD') end
 local rising=y>s.y+.5
 if rising and (not finite(gaps.up) or gaps.up<y-s.y+10) then return abort('ROOF_FOR_ALTITUDE_CORRECTION') end
 if not waitForDescent or y>s.y+.5 then m.approachTransitY=y end
 m.approachTransitSettled=nil;m.approachTransitSettleSince=nil;m.approachPrebrake=true
 local speed=Path.speedAt(active,active.progress,maximum,yaw,brake,C.brakeDelay,P.approachMainRPM(s))
 -- Correct drift while there is still room, before the tracking abort band.
 speed=speed*A.clamp(1-math.max(0,q.crossTrack-2)/C.approachCurveMaxError,.4,1)
 if q.remaining<C.approachCurveLookahead then speed=math.min(speed,P.stopSpeed(dist,brake,C.brakeDelay)) end
 local retained=lift.quality=='RETAINED'
 local lowReserve=lift.headroom<P.reserveRequired(s,true)
 if rising or lowReserve then speed=math.min(speed,math.max(C.approachDescentSpeed,s.speed)) end
 local g={x=q.x,z=q.z,y=y,heading=q.heading,travel=true,alignTurn=true,curvedApproach=true,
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
  local replan=protected.safetyResult and protected.safetyResult.level=='REPLAN'
  return abort(protected.approachAbortReason or 'LIVE_SWEEP_OR_BRAKING',replan,replan)
 end
 return checked
end
-- REALIGN may be unable to turn even when the ship is stationary and
-- vertical clearance is available. Propose only a bounded vertical escape
-- through the existing live guard, never a new actuator authority.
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
   -- Keep the heading fixed; choose only an independently guarded short
   -- displacement with the best improvement in the limiting clearance.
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
-- Use the same path geometry and regulator as arrival, but join the
-- outbound bearing rather than the docking heading. This is a local
-- geometric proposal, never a clearance certificate for unseen terrain.
local function departureCurve(m,s,d,dist,course,canDepart,gas,radarOK)
 if m.localManeuver or m.testFlight or m.siteSearch or m.avoid or m.avoidBlocked or m.liftHold
  or m.departCurveComplete or dist<160 or s.poseValid~=true or s.hasPoseInterval~=true then return nil end
 local plan=m.departCurve
 local function pause(reason)
  m.departCurveStatus=reason;m.departConcurrentSince=nil;m.departCurvePausedAt=m.departCurvePausedAt or s.time
  m.departCurveStarted=nil
  local target=radarOK and math.max(s.y,m.departY) or s.y
  -- If the local exit remains blocked at settled cruise height, release the
  -- proposal and let the existing stationary-turn/REALIGN recovery decide.
  -- No retry while still moving, and never bypass the live guard.
  if s.time-m.departCurvePausedAt>=12 and math.abs(s.y-m.departY)<=P.departTolerance() and s.speed<=.2 and math.abs(s.yawRate)<=.25 then
   m.departCurve=nil;m.departCurveComplete=true;m.departCruising=nil;m.departCurveStatus='FALLBACK_REALIGN'
  end
  local g=profile(s,{x=s.x,z=s.z,y=target,heading=s.heading,brakeOnly=true,rotationBlocked=true,
   departureCurvePaused=true,verticalCoordinated=true},false)
  g.descentLimit=0;return g
 end
 if not plan then
  if math.abs(A.angle(course,s.heading))<=C.alignExit or not P.physics(s) or s.brakeUnavailable then return nil end
  if m.departCurveRetryAt and s.time<m.departCurveRetryAt then return nil end
  local h=math.rad(course);local leg=math.min(dist*.75,400,math.max(240,dist*.4))
  local endpoint={x=s.x+leg*math.sin(h),z=s.z+leg*math.cos(h),heading=course}
  local cap=math.min(C.approachDescentSpeed,P.approachSpeed(s))
  plan=Path.choose(s,endpoint,{radii={C.approachCurveRadius,64,96},leads={8},maximum=cap,
   yawRate=P.approachYawRate(s),brake=P.brake(s),delay=C.brakeDelay,mainRPM=P.approachMainRPM(s),verticalSeconds=0,finalSeconds=0})
  if not plan then m.departCurveRetryAt=s.time+8;m.departCurveStatus='NO_FEASIBLE_EXIT';return nil end
  m.departCurve=plan;m.departCurveStatus='PLANNED';m.departCurveStarted=nil;m.departCurvePausedAt=nil
 end
 local q=Path.track(plan,s)
 if q.crossTrack>C.approachCurveMaxError or math.abs(A.angle(q.heading,s.heading))>35 then
  m.departCurve=nil;m.departCurveStarted=nil;m.departCruising=nil;m.departCurveRetryAt=s.time+4
  return pause('REPLAN_TRACKING')
 end
 if q.finalStraight and math.abs(A.angle(course,s.heading))<=C.alignExit then
  m.departCurve=nil;m.departCurveStarted=nil;m.departCurvePausedAt=nil;m.departCurveComplete=true;m.departCurveStatus='JOINED'
  if math.abs(s.y-m.departY)<=P.departTolerance() and math.abs(s.vyWorld)<=.25 and m.reserveAvailable and P.lift(s) then
   m.phase='CRUISE';m.aligned=true;m.departCruising=nil;m.departBlocker=nil;m.departSettled=nil
   return profile(s,{x=d.x,z=d.z,y=P.cruise(m),heading=course,travel=true,fullCruise=true,cruiseAltitudeHold=true},false)
  end
  return nil
 end
 local lift=P.lift(s)
 local race=m.reserveReason=='LIFT_RESERVE_UNKNOWN' or m.reserveReason=='LIFT_RESERVE_RACE_PAUSED'
 local retained=race and m.departCurveStarted and s.speed>.1 and P.lift(s,true)
 retained=retained and retained.quality=='RETAINED' and retained.headroom>0 and retained or nil
 -- Accelerate in the established curve after vertical settling, not only
 -- after reaching the final straight. Hysteresis avoids cap chatter.
 if math.abs(s.y-m.departY)>3 or math.abs(s.vyWorld)>.5 then m.departCurveLevel=nil
 elseif math.abs(s.y-m.departY)<=P.departTolerance() and math.abs(s.vyWorld)<=.25 and m.reserveAvailable and lift then m.departCurveLevel=true end
 local cap=math.min(m.departCurveLevel and C.approachCurveMaxSpeed or C.approachDescentSpeed,P.approachSpeed(s))
 local qualified=(m.reserveAvailable and lift or retained) and radarOK and canDepart and gas and gas.ready and s.vyWorld>=-.10
  and G.turnDuringClimb(s,cap+.1,q.heading)
 if not qualified then return pause('WAIT_CLEARANCE_OR_RESERVE') end
 m.departConcurrentSince=m.departConcurrentSince or s.time
 if not m.departCurveStarted and s.time-m.departConcurrentSince<C.approachEntryDwell then
  m.departCurveStatus='QUALIFYING'
  local g=profile(s,{x=s.x,z=s.z,y=math.max(s.y,m.departY),heading=s.heading,brakeOnly=true,
   rotationBlocked=true,departureCurvePaused=true,verticalCoordinated=true},false)
  g.descentLimit=0;return g
 end
 local speed=Path.speedAt(plan,plan.progress,cap,P.approachYawRate(s),P.brake(s),C.brakeDelay,P.approachMainRPM(s))
 if retained then speed=math.min(speed,s.speed) end
 local goal=profile(s,{x=q.x,z=q.z,y=math.max(s.y,m.departY),heading=q.heading,travel=true,alignTurn=true,curvedApproach=true,
  departureCurve=true,climbTransit=not m.departCurveLevel or nil,curveClimb=s.y<m.departY-.5 or nil,cruiseAltitudeHold=true,verticalCoordinated=true,
  speedLimit=cap,approachSpeedTarget=speed,approachRemaining=q.remaining,approachRadius=plan.radius,approachCurvature=q.curvature,
  approachEndX=plan.endX,approachEndZ=plan.endZ,approachEndHeading=plan.endHeading,approachCrossTrack=q.crossTrack,
  approachSampleX=s.x,approachSampleZ=s.z,approachStatus='DEPARTURE_TRACKING'},false)
 goal.descentLimit=0
 local checked=V.protect(s,goal)
 if checked.radarHold then
  pause(checked.radarHoldReason or 'LIVE_GUARD');checked.departureCurvePaused=true;return checked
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
 -- Sea-floor arrival is evaluated by absolute height, not the distance to the seabed.
 -- Keep the normal radar, XY/Z, heading, rate and stability gates.
 local gap=target and s.y-target or nil
 if m.phase=='WAIT_CAPTAIN_DECISION' then
  local a=L.assess(s,d,m.arrivalHeading,s.time)
  if a.assessmentStatus~='SAFE' then return Arrival.waitDecision(m,s,a) end
  m.phase='ALIGN';m.arrivalDecisionId=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil
 end
 local parked=not m.returning and (m.arrivedAt~=nil or m.savedArrived==true)
 local centerOK,centerReason=R.arrivalEvidence(s,d.clearance,M.clearanceTolerance,seaLimited)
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
 -- Admission may precede the first fresh radar scan. Reconsider a
 -- sub-block route before committing to a full climb, not after it.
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
  elseif not m.departTurnHeading and math.abs(A.angle(m.depart.heading,s.heading))>C.alignExit then blocker='HEADING'
  elseif s.speed>0.3 then blocker='HORIZONTAL_SPEED'
  elseif not gas or not gas.ready then blocker='GAS'
  end
  -- Physical settling and reserve qualification are independent evidence.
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
   and G.resumeCorridor(s,d,course) and s.speed<=C.approachDescentSpeed+.1
  if concurrent then m.departConcurrentSince=m.departConcurrentSince or s.time else m.departConcurrentSince=nil end
  local concurrentReady=concurrent and (m.departCruising or s.time-m.departConcurrentSince>=C.approachEntryDwell)
  if m.departCruising and concurrent and not retained and math.abs(s.y-m.departY)<=P.departTolerance()
   and math.abs(s.vyWorld)<=.25 then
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
   -- Start turning while still climbing, only after the swept hull has
   -- room, healthy gas/physics and usable stabilization reserve.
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
    -- Do not turn back toward the old heading on a transient lost corridor.
    m.departTurnHeading=s.heading;g.heading=s.heading;g.rotationBlocked=true
   end
   if concurrentReady and (m.departCruising or s.y<m.departY-P.departTolerance()) then
    m.departCruising=true;m.departTurnHeading=course
    g.x,g.z,g.heading=d.x,d.z,course;g.travel=true;g.fullCruise=false
    g.alignTurn=false;g.brakeOnly=false;g.rotationBlocked=nil;g.departureTurn=nil
    g.climbTransit=true;g.speedLimit=retained and math.min(C.approachDescentSpeed,s.speed) or C.approachDescentSpeed
    m.message='Climbing and advancing in verified corridor'
   elseif m.departCruising then
    m.departCruising=nil;m.depart.x,m.depart.z=s.x,s.z
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.brakeOnly=true;g.rotationBlocked=true;g.alignTurn=false;g.departureTurn=nil
   end
   g.departureSettling=radarOK and canDepart and math.abs(s.y-m.departY)<=P.departTolerance()
   g.preferGas500=false;return profile(s,g,false)
  end
 end
 -- REALIGN is departure/reacquisition, distinct from arrival ALIGN.
 local course=dist>0.1 and math.deg(math.atan2(d.x-s.x,d.z-s.z)) or s.heading
 local courseError=math.abs(A.angle(course,s.heading))
 if m.localManeuver and (m.phase=='ALT_HOLD' or m.phase=='CRUISE') then
  if dist<=1 and s.speed<.3 then
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil
  elseif dist>C.localManeuverDistance then
   -- Drift outside the certified local maneuver: reacquire normally.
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
 local curved=curvedApproach(m,s,d,dist,courseError,ground,floor,parked)
 if curved then return curved end
 -- Capture an almost-complete approach in the terminal body frame, not
 -- by turning toward the noisy geographic bearing and back again.
 if m.approachCapture and dist>1 and dist<=C.approachCaptureDistance and s.time-(m.approachCaptureSince or s.time)<C.approachCaptureTimeout then
  local localGoal={x=d.x,z=d.z,y=math.max(floor,m.approachCaptureY or s.y),heading=m.arrivalHeading,localManeuver=true,localTranslation=true,
   speedLimit=C.localManeuverSpeed,precisionDriveLimit=C.localManeuverRPM,cruiseAltitudeHold=true,descentLimit=0,climbLimit=.35,approachStatus='CAPTURE'}
  if s.speed<=C.localManeuverSpeed+.1 and not V.protect(s,localGoal).radarHold then m.phase='ALIGN';return localGoal end
  -- Stabilize final heading before retrying translation, not a new route.
  if G.turnDuringClimb(s,.45) and math.abs(A.angle(m.arrivalHeading,s.heading))>C.localManeuverHeading then
   return {x=s.x,z=s.z,y=s.y,heading=m.arrivalHeading,alignTurn=true,brakeOnly=true,climbLimit=.35,descentLimit=0,cruiseAltitudeHold=true,approachStatus='CAPTURE_ALIGN'}
  end
  return {x=s.x,z=s.z,y=math.max(floor,m.approachCaptureY or s.y),heading=s.heading,brakeOnly=true,rotationBlocked=true,climbLimit=.35,descentLimit=0,cruiseAltitudeHold=true,approachStatus='CAPTURE_SETTLE'}
 end
 if m.approachCapture then m.approachCapture=nil;m.approachCaptureY=nil;m.approachCaptureSince=nil end
 -- For a short overshoot behind the bow at cruise height, preserve heading
 -- rather than starting a 180-degree turn. If the fast guard loses permission,
 -- it brakes; the next planner iteration can fall back to ordinary reapproach.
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
  -- If reverse is unsuitable at cruise altitude and the destination is
  -- behind us, use the normal guarded turn/reapproach rather than stalling
  -- with an unreachable backwards setpoint. Never do this at landing height.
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
   -- Already aligned departure can start without an unnecessary stationary dwell.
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
   -- The curve is now planned at cruise speed, before any braking.
   -- Begin a conservative transit descent before final docking alignment.
   -- This is never landing authorization: stop above a 30-block buffer.
   local lowY=G.approachHeight(s,floor,ground)
    local approachReady=not parked and not m.testFlight and not m.arrivalReposition and not m.avoid and not m.avoidBlocked and not m.liftHold
     and lowY and (m.approachPrebrake or m.approachTransitY or dist<=P.approachWindow(s,s.y-lowY)) and courseError<=5 and G.turnDuringClimb(s,math.huge)
   -- A committed transit altitude is not itself a descent request. Keep
   -- the altitude through a radar interruption, but release the transit
   -- speed cap after a qualified vertical settle. Wider re-entry bands
   -- prevent small altitude/velocity noise from rearming the descent.
   if not m.approachTransitY then
    m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
   end
   if approachReady and m.approachTransitY then
    -- Never lower a committed straight transit altitude on a new ray.
    m.approachTransitY=math.min(P.cruise(m),math.max(lowY,m.approachTransitY))
   end
   if m.approachTransitY then
    local error=math.abs(s.y-m.approachTransitY)
    local vertical=math.abs(s.vyWorld)
    if error>.5 or vertical>.25 then
     m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
    elseif not m.approachTransitSettled then
     if approachReady and error<=.2 and vertical<=.1 then
      if not m.approachTransitSettleSince or s.time<m.approachTransitSettleSince then m.approachTransitSettleSince=s.time end
      if s.time-m.approachTransitSettleSince>=C.approachEntryDwell then m.approachTransitSettled=true end
     else m.approachTransitSettleSince=nil end
    end
   end
   if approachReady and not m.approachTransitSettled and (lowY<approachY-1 or m.approachTransitY) then
    m.approachPrebrake=true
    local remaining=math.max(0,dist-C.approachDescentDistance)
    local a=math.min(P.brake(s),C.approachComfortDecel)
    g.speedLimit=math.max(C.approachDescentSpeed,math.sqrt(C.approachDescentSpeed^2+2*a*remaining)-a*C.brakeDelay)
    if s.speed<=C.approachDescentSpeed+.1 then
     m.approachTransitY=m.approachTransitY or math.min(P.cruise(m),lowY)
     g.y=m.approachTransitY;g.transitDescent=true;g.speedLimit=C.approachDescentSpeed
     m.message='Cruise approach - descending within observed clearance'
    end
   elseif not m.approachTransitY or m.approachTransitSettled then m.approachPrebrake=nil end
   if m.approachTransitY and not g.transitDescent then
    -- With no qualified descent, keep the target and forbid a new sink.
    -- The existing live radar, vertical and stopping guards still apply.
    g.y=math.max(s.y,m.approachTransitY);g.descentLimit=0
   end
   if m.arrivalReposition then g.heading=course;g.speedLimit=.35;g.precisionDriveLimit=24
   else
    -- Do not turn toward final docking heading during horizontal approach.
    -- Near the target a bearing to the target becomes noisy; hold the
    -- already achieved course until translation is settled.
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
