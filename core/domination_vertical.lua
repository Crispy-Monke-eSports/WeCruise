-- Common vertical target for mission, fast gyro and slow gas regulator.
local A=require('domination_math');local C=require('domination_config');local V={};local R=require('domination_radar');local P=require('domination_performance')
-- The floor is independent of the downward radar's terrain return.
function V.floorY(s)
 local low=s and R.lowest(s)
 return C.seaLevelY+C.seaClearance+(low and math.max(0,-low) or C.seaHullOffset)
end
-- Braking envelope with reaction time; if measured sink already exceeds the
-- stopping envelope, demand immediate braking rather than another descent step.
function V.seaSinkLimit(s)
 local gap=math.max(0,s.y-V.floorY(s))
 local a,delay=C.descentBrake*P.factor(s),C.seaBrakeDelay
 local v=math.max(0,-(s.vyWorld or 0))
 if gap<=v*delay+v*v/(2*a) then return 0 end
 return math.max(0,math.sqrt((a*delay)^2+2*a*gap)-a*delay)
end
-- The landing target can be much higher than the sea floor. Use measured
-- sink rate, not just desired rate, to stop before the approved hull margin.
function V.arrivalSinkLimit(s,y)
 local gap=math.max(0,s.y-y)
 local a,delay=C.descentBrake*P.factor(s),C.seaBrakeDelay
 local v=math.max(0,-(s.vyWorld or 0))
 -- Keep the conservative vertical stopping model: the test showed sink
 -- overshoot, not evidence for faster permitted descent.
 local braking=v>0 and gap<=v*delay+v*v/(2*a)
 if braking then return 0,true end
 return math.max(0,math.sqrt((a*delay)^2+2*a*gap)-a*delay),false
end
local function protected(s,g)
 local safe=R.protect(s,g)
 if safe and safe.arrivalAligned and safe.arrivalRequestedY and A.finite(safe.y) then
  local cap,braking=V.arrivalSinkLimit(s,safe.y)
  safe.descentLimit=math.min(safe.descentLimit or safe.vlimit or C.descentNear,cap)
  safe.arrivalBraking=braking
  -- If a fresh safe bound is above us, allow a slow corrective climb,
  -- provided overhead radar and the sea-floor guard have not blocked it.
  if safe.y>s.y and not safe.radarClimbBlocked then safe.climbLimit=math.max(safe.climbLimit or 0,C.descentNear) end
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
 climb=math.min(climb,math.sqrt(2*C.climbBrake*P.factor(s)*math.max(0,-gap)))
 if arrival then
  -- Include the same reaction delay used by the sea-floor guard.
  local a=C.descentBrake*P.factor(s);local delay=C.seaBrakeDelay
  local braking=math.sqrt((a*delay)^2+2*a*math.max(0,gap-C.descentCushion))-a*delay
  sink=gap<=2 and C.descentFinal or gap<=C.descentCushion and C.descentNear or math.max(C.descentNear,math.min(sink,braking))
 else sink=math.min(sink,math.sqrt(2*C.descentBrake*P.factor(s)*math.max(0,gap))) end
 if not agl then sink=math.min(sink,C.descentNear) end
 if s.tilt>2 or math.abs(s.pitchRate or 0)>1 or math.abs(s.rollRate or 0)>1 then climb=math.min(climb,C.climbSpeed);sink=math.min(sink,C.descentNear) end
 return climb,math.min(sink,V.seaSinkLimit(s))
end
-- Use the ordinary regulator for reacquisition, not a second controller.
-- No destination movement or descent is granted by this goal. Current
-- velocity is actively arrested and altitude is held at the first valid
-- post-gap observation, with the usual radar/sea-floor checks.
function V.recoveryGoal(s,y)
 local target=math.max(A.finite(y) and y or s.y,V.floorY(s))
 local up=V.limits(s,target,false)
 return {x=s.x,z=s.z,y=target,heading=s.heading,brakeOnly=true,emergencyBrake=true,
  rotationBlocked=true,recoveryHold=true,alignmentHold=true,climbLimit=up,descentLimit=0}
end
function V.arrivalSafe(s,g)
 if not g or not g.arrivalAligned then return true end
 local r=s.radar
 if not r or not r.ready or r.kind~='terrain' or not A.finite(r.time) or s.time<r.time or s.time-r.time>1 then return false end
 -- A radar hold may rewrite the actuator target to the present position.
 -- Descent authorization must still refer to the real destination.
 return math.abs(A.angle(g.arrivalHeading or g.heading,s.heading))<=C.arrivalHeadingTolerance and math.abs(s.yawRate)<=C.arrivalYawRate
  and A.norm((g.arrivalX or g.x)-s.x,(g.arrivalZ or g.z)-s.z)<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
end
function V.goal(s,g)
 g=V.protect(s,g)
 if not g or not g.y then return 0 end
 if g.radarClimbBlocked and s.y<V.floorY(s) then return 0 end
 if s.y<V.floorY(s) then return A.clamp(C.altitudeKp*(V.floorY(s)-s.y)+math.max(0,-(s.vyWorld or 0)),0,C.climbSpeed) end
 if not V.arrivalSafe(s,g) then return A.clamp(C.altitudeKp*math.max(0,-s.vyWorld)*2,0,0.35) end
 local up,down=g.climbLimit or g.vlimit or C.climbSpeed,g.descentLimit or g.vlimit or C.descentNear
 if g.arrivalAligned then local _,liveDown=V.limits(s,g.y,true);down=math.min(down,liveDown) end
 down=math.min(down,V.seaSinkLimit(s))
 return A.clamp(C.altitudeKp*(math.max(g.y,V.floorY(s))-s.y),-down,up)
end
function V.ramp(old,target,dt)
 -- Never slew through a newly imposed safety cap. Only acceleration away from zero is limited.
 if old*target<=0 then old=0 end
 if math.abs(target)<=math.abs(old) then return target end
 return A.slew(old,target,C.verticalAccel,dt)
end
return V
