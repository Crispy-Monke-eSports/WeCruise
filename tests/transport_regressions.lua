package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local M=require('domination_mission');local V=require('domination_vertical');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=185,time=1,heading=0,poseValid=true,hasPoseInterval=true,
 pitchRate=0,rollRate=0,vyWorld=0,vxWorld=0,vzWorld=4,speed=4,dt=.1})
H.scan(s,70)
local d={x=0,z=700,heading=0,clearance=10}
local m=M.new();assert(M.start(m,d,s));m.phase='CRUISE';m.effectiveCruiseY=C.cruiseY
M.resume(m,s)
assert(m.phase=='CRUISE' and not m.departBraking,'verified cruise resumes without replaying departure')
m.phase='CRUISE';s.radar.groups.up.ready=false;M.resume(m,s)
assert(m.phase=='DEPART' and m.departBraking,'missing clearance still requires guarded reacquisition')
s.vzWorld=0;s.speed=0;s.y=130;s.time=2;H.refresh(s)
local climb=M.new();assert(M.start(climb,d,s))
climb.effectiveCruiseY=C.cruiseY;climb.departY=C.cruiseY
s.vyWorld=.5;s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=5}
local goal=M.step(climb,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(goal.climbTransit and goal.travel and goal.speedLimit<=C.approachDescentSpeed and climb.reserveAvailable)
s.radar.groups.up.ready=false
assert(V.protect(s,goal).radarHold,'concurrent climb still obeys live ceiling data')
s.vyWorld=0;s.y=185;s.speed=5;s.vzWorld=5;s.time=3;H.refresh(s)
assert(P.approachWindow(s,70)>C.approachDescentDistance,'top of descent accounts for altitude and braking')
s.y=100;s.vyWorld=0;s.speed=0;s.vzWorld=0;s.liftReserve=nil;s.time=4;H.refresh(s)
local rolling=M.new();assert(M.start(rolling,d,s));assert(rolling.departY<C.cruiseY,'long clear route must not select unnecessary high cruise')
local fixed=C.dynamicCruiseRolling;C.dynamicCruiseRolling=false
local high=M.new();assert(M.start(high,d,s));assert(high.departY==C.cruiseY,'optional fixed long-route policy selects standard altitude')
C.dynamicCruiseRolling=fixed
print('PASS: observed cruise re-entry, bounded concurrent climb, rolling altitude and dynamic descent window')
