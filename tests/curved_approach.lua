package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math');local Path=require('domination_approach_path')
local M=require('domination_mission');local V=require('domination_vertical');local H=dofile('tests/fixtures/fixed_flight.lua')
for _,heading in ipairs({-142,-90,-45,45,90,142,180}) do
 local plan=assert(Path.plan({x=0,z=0,heading=0},{x=0,z=150,heading=heading},32))
 local e=Path.sample(plan,plan.length)
 assert(A.norm(e.x,e.z-150)<1e-5 and math.abs(A.angle(e.heading,heading))<1e-5)
 assert(plan.length>=150 and plan.length<390)
 local prior=0
 for i=0,math.floor(plan.length) do
  local q=Path.sample(plan,i)
  local track=Path.track(plan,{x=q.x,z=q.z,speed=1.5})
  assert(plan.progress>=prior and track.crossTrack<.51)
  assert(math.abs(track.curvature)<=1/32+1e-8)
  prior=plan.progress
 end
 assert(plan.progress>=plan.length-1.5)
end
local s=H.pose({x=0,z=0,y=165,time=1,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=0,vxWorld=0,vzWorld=1,speed=1,dt=.1})
H.scan(s,70);s.liftReserve={quality='OBSERVED',estimatedAt=1,headroom=5}
local m=M.new();assert(M.start(m,{x=0,z=150,heading=-142,clearance=10},s));m.phase='ALT_HOLD';m.effectiveCruiseY=185;m.approachTransitY=130
local g=M.step(m,s,{ready=true,time=1},{collective=48,saturated=false},1)
assert(g.curvedApproach and g.travel and g.alignTurn and not g.arrivalAligned and g.transitDescent and m.approachCurve)
assert(g.y>=V.floorY(s)+C.dynamicCruiseBuffer)
s.radar.groups.port.ready=false
local safe=V.protect(s,g)
assert(safe.radarHold and not safe.curvedApproach and not safe.transitDescent and safe.descentLimit==0)
H.refresh(s);s.y=165;s.speed=4;s.vzWorld=4;H.refresh(s)
local level=M.new();assert(M.start(level,{x=0,z=190,heading=-142,clearance=10},s));level.phase='ALT_HOLD';level.effectiveCruiseY=165
local entry=M.step(level,s,{ready=true,time=1},{collective=48,saturated=false},1)
assert(entry.travel and not entry.curvedApproach and entry.speedLimit<=C.approachDescentSpeed,'prepare turn entry before the curve, including level flight')
print('PASS: forward-only terminal path, tangent heading, bounded curvature and live corridor revocation')
