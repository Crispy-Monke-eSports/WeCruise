-- B06/B15 focused mock: blocked rotation, open roof and stopped ship.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local R=require('domination_radar')
local G=require('domination_guidance');local M=require('domination_mission');local V=require('domination_vertical')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=146.18,time=10,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=0,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,70);s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7.37}
local function mission()
 local m=M.new();assert(M.start(m,{x=200,z=300,heading=0,clearance=10},s))
 m.phase='REALIGN';m.approachTransitY=s.y;m.approachCurveFailed=true;return m
end
local function step(m,dt,roof,unknown)
 s.time=s.time+dt;H.refresh(s);s.liftReserve.estimatedAt=s.time
 local gaps=R.clearances(s);local course=math.deg(math.atan2(200-s.x,300-s.z))
 local margin=R.turnRequirements(s,course,gaps,5).port
 s.radar.groups.port.distance=math.max(10.5,margin-1)
 if roof then s.radar.groups.up.distance=roof=='closed' and 0 or 5 end
 if unknown then s.radar.groups.starboard.ready=false end
 return G.navigate(M,m,s,{ready=true,time=s.time})
end
local m=mission()
local g=step(m,0);assert(g.brakeOnly and g.rotationBlocked and not m.realignEscape)
g=step(m,3.1)
assert(m.realignEscape and g.y>s.y and g.rotationBlocked and not g.travel and not V.protect(s,g).radarHold,'choose verified vertical escape instead of blocked turn')
local target=g.y
g=step(m,.1,false,true)
assert(not m.realignEscape and g.y==s.y and g.descentLimit==0,'sensor loss revokes climb')
m=mission();step(m,.1,true);g=step(m,3.1,true)
assert(m.realignEscape and m.realignEscape.mode=='TRANSLATE' and g.y==s.y and g.localTranslation,'roof prevents climb but safe horizontal escape is possible')
assert(not V.protect(s,g).radarHold and g.rotationBlocked)
g=step(m,.1,true,true);assert(not m.realignEscape and g.brakeOnly,'unknown direction revokes translation')
m=mission();step(m,.1,'closed');g=step(m,3.1,'closed');assert(not m.realignEscape and g.brakeOnly,'no verified alternative holds')
m=mission();step(m,.1);g=step(m,3.1);assert(m.realignEscape)
s.y=g.y;s.vyWorld=0
g=step(m,.1)
assert(not m.realignEscape and m.approachTransitY>=s.y and g.rotationBlocked,'keep escape height for fresh recheck')
M.hold(m,s)
assert(not m.realignEscape and not m.realignEscapeAttempts and not m.dest,'HOLD resets escape')
print('PASS: bounded REALIGN vertical escape, roof, evidence loss and HOLD')
