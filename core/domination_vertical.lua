-- Common vertical target for mission, fast gyro and slow gas regulator.
local A=require('domination_math');local C=require('domination_config');local V={};local R=require('domination_radar');local P=require('domination_performance')
-- The floor is independent of the downward radar's terrain return.
function V.floorY(s)
 local low=s and R.lowest(s)
 return C.seaLevelY+C.seaClearance+(low and math.max(0,-low) or C.seaHullOffset)
end
-- One stopping model for sea floor, arrival and gas planning. Actual
-- acceleration is diagnostic, not permission to assume faster braking.
function V.stopping(s,gap,climbing,delay)
 local reserve=P.lift(s)
 local a=(climbing and C.climbBrake or C.descentBrake)*P.factor(s)
 if not climbing and reserve then
  -- Command headroom can constrain the old model but can never strengthen it.
  a=a*A.clamp(reserve.headroom/2,.5,1)
 end
 local bounds=s.motionBounds or {}
 local speed=math.max(0,(s.vyWorld or 0)*(climbing and 1 or -1),(climbing and bounds.up or bounds.down) or 0)
 local distance=speed*delay+speed*speed/(2*a)
 local limiting=speed>0 and gap<=distance
 local cap=math.max(0,math.sqrt((a*delay)^2+2*a*math.max(0,gap))-a*delay)
 return limiting and 0 or cap,limiting,distance,cap
end
function V.seaSinkLimit(s)
 return (V.stopping(s,s.y-V.floorY(s),false,C.seaBrakeDelay))
end
function V.arrivalSinkLimit(s,y)
 local cap,braking=V.stopping(s,s.y-y,false,C.seaBrakeDelay)
 return cap,braking
end
local function protected(s,g)
 local safe=R.protect(s,g)
 if safe then safe.arrivalClearanceRecovery=nil end
 if safe and safe.arrivalAligned and safe.arrivalRequestedY and A.finite(safe.y) then
  local cap,braking=V.arrivalSinkLimit(s,safe.y)
  safe.descentLimit=math.min(safe.descentLimit or safe.vlimit or C.descentNear,cap)
  safe.arrivalBraking=braking
  -- The live approved height covers both the requested center clearance
  -- and observed hull/rotor clearance. Never vent lift while below it.
  safe.arrivalClearanceRecovery=A.finite(safe.arrivalApprovedY) and s.y<safe.arrivalApprovedY or nil
  if safe.arrivalClearanceRecovery then safe.descentLimit=0 end
  -- If a fresh safe bound is above us, allow a slow corrective climb,
  -- provided overhead radar and the sea-floor guard have not blocked it.
  if safe.y>s.y and not safe.radarClimbBlocked then safe.climbLimit=math.max(safe.climbLimit or 0,C.descentNear) end
 elseif safe and (safe.arrivalRecovery or safe.arrivalCorrection) and safe.descentLimit==0
   and A.finite(safe.y) and safe.y>s.y then
  -- Alignment/repositioning can need the exact same clearance restoration
  -- before the actual landing is authorized. Do not lose the gas interlock
  -- merely because the previous descent lost alignment.
  safe.arrivalClearanceRecovery=true
 end
 return safe
end
-- Preserve the mission/clearance; apply the floor to its actuator goal. A submerged
-- ship may climb for safety but cannot translate/turn toward an unauthorized route.
-- Copy rather than mutating the shared goal observed by the other Core workers.
function V.protect(s,g)
 local floor=V.floorY(s)
 local below=s.y<floor
 local emergency=not g and (s.y<=floor+0.25 or V.seaSinkLimit(s)==0)
 if not below and not emergency and (not g or not g.y or g.y>=floor) then return protected(s,g) end
 local safe={};for k,v in pairs(g or {}) do safe[k]=v end
 safe.y=math.max(floor,safe.y or floor)
 if below or emergency then
  safe.x,safe.z,safe.heading=s.x,s.z,s.heading
  safe.noTranslate=true;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false
  safe.brakeOnly=false;safe.arrivalAligned=false;safe.seaRecovery=true
  safe.climbLimit=math.max(C.climbSpeed,safe.climbLimit or safe.vlimit or 0)
  safe.descentLimit=0
 end
 return protected(s,safe)
end
-- One fill guard for the planner, per-burner write path and live lease.
-- Include the commanded hold height: the fast loop may already be climbing
-- to restore its margin before measured clearance crosses the lower bound.
function V.arrivalGasHold(s,g)
 return not not (g and (g.arrivalClearanceRecovery or (g.arrivalAligned and (g.arrivalBraking
  or (g.descentLimit==0 and A.finite(g.y) and g.y>s.y)))))
end
function V.clearance(s)
 local r=s.radar
 if r and r.ready and s.tilt<8 then
  if r.kind=='terrain' and A.finite(r.clearance) then return math.max(0,r.clearance) end
  -- A no-return is only a lower bound if the radar's range is known.
  if r.kind=='NO RETURN' and A.finite(r.range) then return math.max(0,r.range*math.cos(math.rad(s.tilt))) end
 end
end
function V.limits(s,y,arrival)
 y=math.max(y,V.floorY(s))
 local agl=V.clearance(s);local factor=A.clamp(((agl or 0)-C.verticalLowClearance)/(C.verticalHighClearance-C.verticalLowClearance),0,1)
 local climb=C.climbSpeed+(C.climbMax-C.climbSpeed)*factor
 local sink=C.descentNear+(C.descentMax-C.descentNear)*factor
 local gap=s.y-y
 local reserve=P.lift(s)
 if gap<0 and reserve and reserve.quality=='OBSERVED' then
  local radar=s.radar
  local gaps=R.clearances(s)
  if radar and A.finite(radar.time) and s.time>=radar.time and s.time-radar.time<=1
   and gaps.ready and A.finite(gaps.up) and gaps.up>15 and s.tilt<2 then
   -- Keep the documented cruise-independent hard cap. Use measured ascent
   -- and good spare command authority only to recover a small amount of
   -- the conservative clearance-based reduction; shrink near plateau.
   local lift=A.clamp(reserve.headroom/4,0,1)
   if A.finite(reserve.observedAcceleration) and reserve.observedAcceleration>0 and s.vyWorld>.25
    and A.finite(reserve.gasVolume) and reserve.gasVolume>=10000 then
    climb=math.min(C.climbMax,climb+.15*lift)
   elseif s.vyWorld<.1 then
    climb=C.climbSpeed+(climb-C.climbSpeed)*lift
   end
  end
 end
 local _,_,_,climbBrake=V.stopping(s,-gap,true,0)
 climb=math.min(climb,climbBrake)
 if arrival then
  -- Include the same reaction delay used by the sea-floor guard.
  local _,_,_,braking=V.stopping(s,gap-C.descentCushion,false,C.seaBrakeDelay)
  sink=gap<=2 and C.descentFinal or gap<=C.descentCushion and C.descentNear or math.max(C.descentNear,math.min(sink,braking))
 else local _,_,_,braking=V.stopping(s,gap,false,0);sink=math.min(sink,braking) end
 if not agl then sink=math.min(sink,C.descentNear) end
 local angular=math.max(math.abs(s.pitchRate or 0),math.abs(s.rollRate or 0))
 -- A brief rate excursion with near-level attitude and abundant observed
 -- vertical stopping room is a regulation disturbance, not a landing risk.
 local gaps=R.clearances(s);local _,_,stop=V.stopping(s,math.huge,false,C.seaBrakeDelay+C.gasInterval)
 local clear=not arrival and s.tilt<1 and angular<3 and gaps.ready and A.finite(gaps.down) and gaps.down>C.maneuverMinClearance+stop and s.y-V.floorY(s)>stop+C.descentCushion
 if s.tilt>2 or angular>1 and not clear then climb=math.min(climb,C.climbSpeed);sink=math.min(sink,C.descentNear) end
 return climb,math.min(sink,V.seaSinkLimit(s))
end
-- Use the ordinary regulator for reacquisition, not a second controller.
-- No destination movement or descent is granted by this goal. Current
-- velocity is actively arrested and altitude is held at the first valid
-- post-gap observation, with the usual radar/sea-floor checks.
function V.recoveryGoal(s,y,verticalOnly)
 local target=math.max(A.finite(y) and y or s.y,V.floorY(s))
 local up=V.limits(s,target,false)
 if verticalOnly then
  target=math.min(C.guardY,math.max(target,s.y))
  up=math.min(C.climbSpeed,up)
 end
 return {x=s.x,z=s.z,y=target,heading=s.heading,brakeOnly=true,emergencyBrake=not verticalOnly,
  rotationBlocked=true,recoveryHold=true,alignmentHold=true,climbLimit=up,descentLimit=0,
  noTranslate=verticalOnly or nil,recoveryFillOnly=verticalOnly or nil}
end
-- A mild overspeed well clear of the landing surface needs braking, not
-- a commanded climb. Both the gas and fast loops use this exact goal.
function V.liftRecoveryGoal(s,recovery,intentGoal)
 -- Mild transit overspeed is a vertical brake, not a new destination or
 -- climb. Retain the current route only through the ordinary live guard.
 if recovery.transit and intentGoal and intentGoal.transitDescent then
  local g={};for k,v in pairs(intentGoal) do g[k]=v end
  g.climbLimit=0;g.descentLimit=0;g.recoveryArrestOnly=true;g.recoveryFillOnly=true;g.transitArrest=true
  g.speedLimit=math.min(g.speedLimit or C.approachDescentSpeed,recovery.speedLimit or s.speed)
  g.cruiseAltitudeHold=true
  return g
 end
 local g=V.recoveryGoal(s,recovery.y,true)
 if recovery.arrestOnly then g.climbLimit=0;g.recoveryArrestOnly=true end
 return g
end
-- A recovery overlay cannot survive route revocation or generation change.
-- Use a wider entry band than exit to avoid speed/attitude oscillation.
function V.liftRecovery(previous,s,intent,ctx,now)
 if not ctx.movementAuthorized or ctx.holdPending or ctx.faultLatched or ctx.recovery or ctx.bootResume
  or not intent or intent.generation~=ctx.generation or not A.finite(intent.validUntil) or now>intent.validUntil
  or not intent.goal or not s.hasPoseInterval then return nil end
 local g=intent.goal
 local permitted=math.max(0,-V.goal(s,g))
 if previous and previous.generation~=ctx.generation then previous=nil end
 local overspeed=s.vyWorld<-math.max(.55,permitted+.25)
 if not previous and not overspeed then return nil end
 -- Only use the gentler response during a still-authorized descent with
 -- room to stop above the normal approach cushion. Escalation is one-way
 -- until the existing stability dwell releases the recovery.
 local protectedY=g.arrivalApprovedY
 local live=V.protect(s,g);local gaps=R.clearances(s)
 local transit=g.transitDescent and live and not live.radarHold and not live.radarDescentBlocked
  and gaps.ready and A.finite(gaps.down) and s.vyWorld>-C.liftRecoverySink and s.tilt<2
  and (not previous or previous.transit==true)
 if transit then
  local room=math.min(gaps.down-C.maneuverMinClearance,s.y-V.floorY(s))
  local _,braking=V.stopping(s,room,false,C.seaBrakeDelay+C.gasInterval)
  transit=room>0 and not braking
 end
 local arrestOnly=g.arrivalAligned and not g.arrivalBraking and permitted>0
  and s.vyWorld>-C.liftRecoverySink and s.tilt<2 and A.finite(protectedY)
  and (not previous or previous.arrestOnly==true)
 if arrestOnly then
  local gap=s.y-math.max(V.floorY(s),protectedY)-C.descentCushion
  local _,braking=V.stopping(s,gap,false,C.seaBrakeDelay+C.gasInterval)
  arrestOnly=gap>0 and not braking
 end
 arrestOnly=arrestOnly or transit
 local y=previous and previous.y or s.y
 if not arrestOnly and (not previous or previous.arrestOnly) then
  local _,_,stopping=V.stopping(s,math.huge,false,C.seaBrakeDelay)
  y=math.min(C.guardY,s.y+math.min(1,stopping))
 end
 -- An arrest-only correction may rejoin a live, safely stoppable
 -- descent once back inside its permitted envelope. Emergency recovery
 -- still requires near-zero sink and its full stability dwell.
 local stable=not overspeed and (s.vyWorld>=-.10 or arrestOnly and not transit and s.vyWorld>=-permitted)
  and s.tilt<2 and math.abs(s.pitchRate or 0)<1 and math.abs(s.rollRate or 0)<1
 local since=stable and (previous and previous.since or now) or nil
 if since and now-since>=2 then return nil end
 return {generation=ctx.generation,y=y,since=since,arrestOnly=arrestOnly or nil,transit=transit or nil,
  speedLimit=transit and (previous and previous.speedLimit or s.speed) or nil}
end
function V.arrivalSafe(s,g)
 if not g or not g.arrivalAligned then return true end
 local r=s.radar
 if not r or not r.ready or r.kind~='terrain' or not A.finite(r.time) or s.time<r.time or s.time-r.time>1 then return false end
 -- A radar hold may rewrite the actuator target to the present position.
 -- Descent authorization must still refer to the real destination.
 return math.abs(A.angle(g.arrivalHeading or g.heading,s.heading))<=C.arrivalHeadingTolerance and math.max(math.abs(s.yawRate),s.motionBounds and s.motionBounds.yaw or 0)<=C.arrivalYawRate
  and A.norm((g.arrivalX or g.x)-s.x,(g.arrivalZ or g.z)-s.z)<=1 and math.max(s.speed,s.motionBounds and s.motionBounds.speed or 0)<=C.arrivalAlignSpeed and s.tilt<=2
end
function V.goal(s,g)
 g=V.protect(s,g)
 if not g or not g.y then return 0 end
 if g.radarClimbBlocked and s.y<V.floorY(s) then return 0 end
 if s.y<V.floorY(s) then return A.clamp(C.altitudeKp*(V.floorY(s)-s.y)+math.max(0,-(s.vyWorld or 0)),0,C.climbSpeed) end
 if not V.arrivalSafe(s,g) then return A.clamp(C.altitudeKp*math.max(0,-s.vyWorld)*2,0,0.35) end
 local up,down=g.climbLimit or g.vlimit or C.climbSpeed,g.descentLimit or g.vlimit or C.descentNear
 if g.arrivalAligned then local _,liveDown=V.limits(s,g.y,true);down=math.min(down,liveDown) end
 if g.transitDescent then
  -- Slow smoothly toward the buffered transit altitude. The fourth return
  -- is the continuous nominal stopping curve, not the emergency trigger.
  local _,_,_,cap=V.stopping(s,s.y-g.y,false,C.seaBrakeDelay+C.gasInterval)
  down=math.min(down,C.transitSinkMax,cap)
 end
 down=math.min(down,V.seaSinkLimit(s))
 return A.clamp(C.altitudeKp*(math.max(g.y,V.floorY(s))-s.y),-down,up)
end
-- One qualification contract for the live gas worker. Legacy offline fixtures
-- without a generation are not treated as live authority.
function V.controlDiag(diag,s,g,generation,now)
 if not diag or not s or not g or not A.finite(diag.controlTime) or not A.finite(now)
  or now<diag.controlTime or now-diag.controlTime>C.gasControlMaxAge
  or (generation~=nil and diag.generation~=generation) or not A.finite(diag.goalY)
  or math.abs(diag.goalY-g.y)>C.gasGoalMatchTolerance then return nil end
 local mode=g.arrivalAligned and 'ARRIVAL' or g.alignmentHold and 'ALIGN_HOLD' or 'OTHER'
 if diag.verticalMode~=mode then return nil end
 return diag
end
-- Shared deficit policy for gas planning and the live write lease.
-- A clipped collective is not evidence that the ship has excess buoyancy.
function V.liftDeficit(s,g,diag,desired)
 if not s or not g or not A.finite(g.y) then return false,false,nil,false end
 desired=desired or V.goal(s,g)
 if diag and A.finite(diag.desiredV) then
  desired=desired>=0 and A.clamp(diag.desiredV,0,desired) or A.clamp(diag.desiredV,desired,0)
 end
 local error=desired-s.vyWorld
 local projected=s.y+s.vyWorld*(s.vyWorld<0 and C.gasSinkLookahead or C.ceilingBrake)
 if s.vyWorld>0 and projected>g.y then error=math.min(error,-C.altitudeKp*(projected-g.y)) end
 if s.vyWorld<0 and projected<g.y then error=math.max(error,C.altitudeKp*(g.y-projected)) end
 local shortfall=diag and (diag.collectiveShortfall or (A.finite(diag.requestedCollective) and A.finite(diag.collective) and diag.requestedCollective-diag.collective))
 local limited=diag and (diag.saturated or A.finite(shortfall) and shortfall>.65) or false
 local needs=limited and (error>.03 or s.y<g.y-.15 and s.vyWorld<=.05)
 local protect=needs or (s.y<g.y-.15 and s.vyWorld<-.05 and not g.transitDescent and not g.arrivalAligned)
 return protect,needs,shortfall,limited
end
function V.ramp(old,target,dt)
 -- Never slew through a newly imposed safety cap. Only acceleration away from zero is limited.
 if old*target<=0 then old=0 end
 if math.abs(target)<=math.abs(old) then return target end
 return A.slew(old,target,C.verticalAccel,dt)
end
-- A single committed fast-loop reference. Jerk-limited acceleration away
-- from zero for transit; reductions of safety/stop envelopes are immediate.
function V.reference(old,oldAccel,target,dt,transit)
 old=old or 0;oldAccel=oldAccel or 0
 if not transit then local v=V.ramp(old,target,dt);return v,(v-old)/math.max(dt,.001) end
 if old*target<=0 then old=0;oldAccel=0 end
 if math.abs(target)<=math.abs(old) then return target,0 end
 local sign=target<0 and -1 or 1
 local a=math.min(C.verticalAccel,math.max(0,oldAccel*sign)+C.verticalJerk*dt)
 local v=sign*math.min(math.abs(target),math.abs(old)+a*dt)
 return v,sign*a
end
return V
