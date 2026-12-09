package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local R=require('domination_radar');local T=require('domination_test_flight');local F=require('domination_flight_manager');local X=require('domination_blackbox')
local s={x=433,z=63,y=185,time=1,dt=.1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=1,q={w=1,x=0,y=0,z=0},pivot={20481039.5,118.854527,20485128.5},unitScale=true}
local function scan()
 local rows={};for n,p in pairs(R.layout)do local down=n:match('^down');rows[n]={raw=down and 100+p[2]-.01 or 256,range=256,kind=down and 'terrain' or 'NO RETURN'} end
 s.radar=R.project(s,rows);s.physics={time=s.time,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}
end
scan()
local f=F.new();assert(not f:startTest(s,'test'),'off-base height denied')
local m={dest=T.base(),testFlight=T.new(s),depart={x=s.x,z=s.z,y=s.y,heading=0},reserveReady=true,phase='DEPART'}
local gas={ready=true};local diag={collective=48,saturated=false}
local function step()
 s.time=s.time+.2;scan();return T.step(m,s,gas,diag)
end
assert(step() and m.testFlight.stage=='TURN')
step();assert(m.testFlight.stage=='ACCEL')
local g=step();assert(g.travel and g.fullCruise and g.speedLimit==2)
s.speed=2;s.vzWorld=2;g=step();assert(g.brakeOnly and g.emergencyBrake and m.testFlight.stage=='BRAKE')
s.speed=0;s.vzWorld=0;s.z=83;step();assert(m.testFlight.stage=='SETTLE' and #m.testFlight.results==1 and T.valid(m.testFlight))
for i=1,20 do step() end
assert(m.testFlight.index==2 and m.testFlight.stage=='TURN')
T.abort(m,s,'RESTART');assert(m.testFlight.stage=='ABORT');s.speed=2;s.vzWorld=2;g=step();assert(g.emergencyBrake and g.brakeOnly and m.testFlight.stage=='ABORT');s.speed=0;s.vzWorld=0;step();assert(m.testFlight.stage=='RETURN' and m.dest.x==433 and m.dest.z==63 and m.dest.clearance==1 and m.phase=='DEPART')
assert(not T.step(m,s,gas,diag))
print('PASS: test flight admission, staged acceleration, active brake, result, repeat and return')
