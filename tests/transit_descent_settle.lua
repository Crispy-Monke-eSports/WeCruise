-- Focused deterministic reproduction of B07 (#49); not a raw flight replay.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_guidance')
local M=require('domination_mission');local V=require('domination_vertical')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=146.18,time=10,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=-.02,vxWorld=0,vzWorld=1.74,speed=1.74,dt=.1})
H.scan(s,70)
s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7.37}
local m=M.new()
assert(M.start(m,{x=0,z=339,heading=0,clearance=10},s))
m.phase='ALT_HOLD';m.effectiveCruiseY=185;m.approachCurveFailed=true
m.approachTransitY=s.y;m.approachPrebrake=true
local function goal(dt,ground)
 s.time=s.time+dt;H.refresh(s);if ground then H.scan(s,ground) end
 s.liftReserve.estimatedAt=s.time
 return G.navigate(M,m,s,{ready=true,time=s.time})
end
local g=goal(0)
assert(g.transitDescent and g.speedLimit==C.approachDescentSpeed,'cap before settle')
g=goal(C.approachEntryDwell+.05)
assert(m.approachTransitSettled and not g.transitDescent and (not g.speedLimit or g.speedLimit>C.approachDescentSpeed),'settled transit releases cap')
assert(m.approachTransitY==146.18 and g.y==146.18,'no climb to cruise altitude')
local safe=V.protect(s,g)
assert(not safe.radarHold and (safe.speedLimit or math.huge)>C.approachDescentSpeed,'live clearance still permits normal speed')
s.y=146.33;s.vyWorld=.15
g=goal(.1)
assert(m.approachTransitSettled and not g.transitDescent,'small noise inside hysteresis')
s.radar.groups.port.ready=false
g=G.navigate(M,m,s,{ready=true,time=s.time})
assert(m.approachTransitSettled and not g.transitDescent and g.descentLimit==0,'short radar loss cannot reauthorize descent')
s.y=148;s.vyWorld=-.3
g=goal(.1)
assert(not m.approachTransitSettled and g.transitDescent and g.speedLimit==C.approachDescentSpeed,'real descent rearms cap')
s.y=146.18;s.vyWorld=0
g=goal(.1);g=goal(C.approachEntryDwell+.05)
assert(m.approachTransitSettled)
-- Raise the surface while retaining 25 blocks of hull clearance: a
-- qualified change of altitude, not a deliberately obstructed radar scan.
local raisedGround=s.y+s.radar.lowest-25
g=goal(.1,raisedGround)
assert(not m.approachTransitSettled and g.y>146.18 and g.speedLimit==C.approachDescentSpeed,'higher terrain requires renewed qualification')
print('PASS: settled transit speed, vertical hysteresis and terrain requalification')

-- Clear, aligned high-reserve descent starts without the old 2 b/s stop.
s.y=185;s.speed=5;s.vzWorld=5;s.vyWorld=0;s.time=50;H.scan(s,70);H.refresh(s)
s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7.37}
local glide=M.new();assert(M.start(glide,{x=0,z=300,heading=0,clearance=10},s))
glide.phase='ALT_HOLD';glide.effectiveCruiseY=185;glide.approachCurveFailed=true
local moving=G.navigate(M,glide,s,{ready=true,time=s.time})
assert(moving.transitGlide and moving.transitDescent and moving.speedLimit>2,'start glide while moving')
local protected=V.protect(s,moving);assert(not protected.radarHold and protected.transitDescent)
s.liftReserve.headroom=1
protected=V.protect(s,moving);assert(not protected.radarHold and not protected.transitDescent and protected.descentLimit==0,'loss of reserve pauses descent, not forward movement')
s.radar.groups.up.ready=false;assert(not V.protect(s,moving).radarHold,'missing radar is advisory during glide')

-- Recorded 179.05 against target 178.58: a benign half-block offset
-- must not hold the 2 b/s descent cap indefinitely.
s.y=146.65;s.speed=1.74;s.vzWorld=1.74;s.vyWorld=.01;s.time=100;H.scan(s,70);s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7.37}
m.phase='ALT_HOLD';m.effectiveCruiseY=185;m.approachTransitY=146.18;m.approachPrebrake=true;m.approachTransitSettled=nil;m.approachTransitSettleSince=nil
local settled=goal(0);settled=goal(C.approachEntryDwell+.05)
assert(m.approachTransitSettled and not settled.transitDescent and (not settled.speedLimit or settled.speedLimit>C.approachDescentSpeed),'half-block settled offset releases cap')
