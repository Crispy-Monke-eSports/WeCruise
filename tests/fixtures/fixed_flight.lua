-- Build a consistent, fresh fixed-layout radar scan of flat terrain.
-- No peripherals: project the same physical rays the live scanner supplies.
local C=require('domination_config')
local R=require('domination_radar')
local H={}
function H.pose(s,offset)
 s.x=s.x or 0;s.z=s.z or 0;s.heading=s.heading or 0
 s.yawRate=s.yawRate or 0;s.speed=s.speed or 0;s.vyWorld=s.vyWorld or 0;s.tilt=s.tilt or 0
 s.time=s.time or 0;s.pressure=s.pressure or C.pressureReference
 if not s.q then
  local h=math.rad(s.heading)/2;s.q={w=math.cos(h),x=0,y=math.sin(h),z=0};s.fixtureYaw=true
 end
 s.pivot={C.radarOrigin[1]+.5,C.radarOrigin[2]+(offset or 0),C.radarOrigin[3]+.5}
 s.unitScale=true
 s.physics={time=s.time,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}
 return s
end
function H.scan(s,ground)
 local readings={}
 for n in pairs(R.layout) do
  local ray=assert(R.ray(s,n))
  local d=(ground-ray.worldOrigin[2])/ray.worldDirection[2]
  readings[n]=n:match('^down_') and d>=0 and d<256 and {raw=d,kind='terrain',range=256} or {raw=256,kind='NO RETURN',range=256}
 end
 s.radar=R.project(s,readings)
 s.radar.fixtureGround=ground
 return s.radar
end
function H.refresh(s)
 if s.physics then s.physics.time=s.time end
 if s.fixtureYaw then
  local h=math.rad(s.heading)/2;s.q={w=math.cos(h),x=0,y=math.sin(h),z=0}
 end
 if s.radar and s.radar.fixtureGround then H.scan(s,s.radar.fixtureGround) end
end
function H.climbSettled(M,m,s,gas)
 s.y=m.departY;s.vyWorld=0
 H.step(M,m,s,gas)
 s.time=s.time+C.liftReserveDwell+.05
 H.step(M,m,s,gas)
 s.time=s.time+2.05
 return H.step(M,m,s,gas)
end
function H.step(M,m,s,gas)
 H.refresh(s)
 return M.step(m,s,gas,{collective=48,saturated=false},s.time)
end
return H
