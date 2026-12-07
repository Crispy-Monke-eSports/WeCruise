-- Common vertical target for mission, fast gyro and slow gas regulator.
local A=require('domination_math');local C=require('domination_config');local V={}
function V.clearance(s)
 local r=s.radar
 if r and r.ready and s.tilt<8 then
  if r.kind=='terrain' and A.finite(r.clearance) then return math.max(0,r.clearance) end
  -- A no-return is only a lower bound if the radar's range is known.
  if r.kind=='NO RETURN' and A.finite(r.range) then return math.max(0,r.range*math.cos(math.rad(s.tilt))) end
 end
end
function V.limits(s,y,arrival)
 local agl=V.clearance(s);local factor=A.clamp(((agl or 0)-C.verticalLowClearance)/(C.verticalHighClearance-C.verticalLowClearance),0,1)
 local climb=C.climbSpeed+(C.climbMax-C.climbSpeed)*factor
 local sink=C.descentNear+(C.descentMax-C.descentNear)*factor
 local gap=s.y-y
 climb=math.min(climb,math.sqrt(2*C.climbBrake*math.max(0,-gap)))
 if arrival then
  -- Preserve the final approach envelope; brake earlier at higher speeds.
  sink=gap<=2 and C.descentFinal or gap<=C.descentCushion and C.descentNear or math.max(C.descentNear,math.min(sink,math.sqrt(2*C.descentBrake*math.max(0,gap-C.descentCushion))))
 else sink=math.min(sink,math.sqrt(2*C.descentBrake*math.max(0,gap))) end
 if not agl then sink=math.min(sink,C.descentNear) end
 if s.tilt>2 or math.abs(s.pitchRate or 0)>1 or math.abs(s.rollRate or 0)>1 then climb=math.min(climb,C.climbSpeed);sink=math.min(sink,C.descentNear) end
 return climb,sink
end
function V.arrivalSafe(s,g)
 if not g or not g.arrivalAligned then return true end
 return math.abs(A.angle(g.heading,s.heading))<=C.arrivalHeadingTolerance and math.abs(s.yawRate)<=C.arrivalYawRate
  and A.norm(g.x-s.x,g.z-s.z)<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
end
function V.goal(s,g)
 if not g or not g.y then return 0 end
 if not V.arrivalSafe(s,g) then return A.clamp(C.altitudeKp*math.max(0,-s.vyWorld)*2,0,0.35) end
 local up,down=g.climbLimit or g.vlimit or C.climbSpeed,g.descentLimit or g.vlimit or C.descentNear
 return A.clamp(C.altitudeKp*(g.y-s.y),-down,up)
end
function V.ramp(old,target,dt)
 -- Never slew through a newly imposed safety cap. Only acceleration away from zero is limited.
 if old*target<=0 then old=0 end
 if math.abs(target)<=math.abs(old) then return target end
 return A.slew(old,target,C.verticalAccel,dt)
end
return V
