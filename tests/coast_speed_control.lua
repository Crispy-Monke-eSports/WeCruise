-- Coast-first passenger cruise: production translation demand with explicit
-- independent stopping constraints. No assumption about Minecraft drag.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local T=require('domination_translation')
local P=require('domination_performance');local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=185,time=1,heading=0,speed=6,vxWorld=0,vzWorld=6,vyWorld=0,dt=.1})
local function frame(goal,opts)
 opts=opts or {};local f={main=opts.main or C.forwardSign*120,side=0,cruiseBias=80,appliedMain=C.forwardSign*120}
 local m,_,target,_,_,_,_,_,_,d=T.step(f,s,goal,{},.1,0,not not goal.fullCruise,false,false,false,C.mainMax,opts.emergency or false,1)
 return m*C.forwardSign,f.main*C.forwardSign,target,d
end
local g={x=0,z=500,y=185,heading=0,travel=true,fullCruise=true,speedLimit=4,radarSpeedLimit=12}
local m,applied,target,d=frame(g)
assert(m==0 and applied>=0 and d.longitudinalMode=='COAST','lower normal speed without reverse thrust')
m,applied=frame(g,{main=-C.forwardSign*80});assert(m==0 and applied==0,'old reverse command cannot leak into coast')
g.speedLimit=10;s.speed=4;s.vzWorld=4
m,applied,target,d=frame(g);assert(m>0 and applied>0,'unrestricted cruise retains acceleration')
s.speed=6;s.vzWorld=6
local curve={x=0,z=10,y=185,heading=0,travel=true,curvedApproach=true,approachRemaining=300,approachEndX=0,approachEndZ=300,approachSampleX=0,approachSampleZ=0,approachSpeedTarget=3,speedLimit=10,radarSpeedLimit=12}
m,applied,target,d=frame(curve);assert(m==0 and applied>=0 and d.longitudinalMode=='COAST','curve speed target is not an emergency')
g.speedLimit=10;g.radarSpeedLimit=3
m,applied,target,d=frame(g);assert(m<0 and d.longitudinalMode=='SERVICE_BRAKE','real radar stopping envelope retains active braking')
g.radarSpeedLimit=12;g.z=8
m,applied,target,d=frame(g);assert(m<0 and d.longitudinalMode=='SERVICE_BRAKE','terminal stopping envelope retains active braking')
g.z=500;g.brakeOnly=true;g.travel=false
m,applied,target,d=frame(g,{emergency=true});assert(m<0 and applied<0 and d.longitudinalMode=='EMERGENCY_BRAKE','emergency is unchanged')
g.brakeOnly=nil;g.travel=true;g.testStage='BRAKE';g.speedLimit=3
m,applied=frame(g);assert(m<0,'explicit test retains original response')
print('PASS: coast-first speed changes, full cruise, hard destination/radar envelope and emergency braking')
