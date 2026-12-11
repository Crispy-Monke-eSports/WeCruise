-- Closed-loop synthetic plant: actual production trajectory sampler,
-- fast regulator and seven-motor mixer. The deliberately simple model
-- has velocity/rotation inertia, lateral slip and shared yaw/drive force.
-- This is a regression, not a Minecraft flight or a certified calibration.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local A=require('domination_math');local C=require('domination_config')
local Path=require('domination_approach_path');local P=require('domination_performance')
local F=require('domination_control');local Mix=require('domination_mixer');local V=require('domination_vertical')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=185,heading=0,speed=4,vxWorld=0,vzWorld=4,vyWorld=0,dt=.1,time=1,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0})
H.scan(s,70)
local d={x=200,z=240,heading=90}
local plan=assert(Path.choose(s,d,{radii={48,64,96,128,160},leads={8,60,100},maximum=8,yawRate=P.approachYawRate(s),brake=P.brake(s),delay=C.brakeDelay,mainRPM=256,verticalSeconds=0,finalSeconds=0}))
assert(plan.blends and #plan.blends>0 and plan.geometryRadius>=48 and plan.finalStraight>=32)
local ctrl=F.new();ctrl.limit=C.mainMax;ctrl.stable=C.stableDwell+1;ctrl.main=-136;ctrl.appliedMain=-136
local health={stressCaps={},availability={},flightModel={mainForward=34}}
local forward,side=4,0;local maxCross=0;local turnSamples,forwardSamples=0,0
local finished=false
for i=1,4500 do
 s.time=s.time+s.dt;s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=5}
 H.refresh(s)
 local q=Path.track(plan,s);maxCross=math.max(maxCross,q.crossTrack)
 if q.remaining<.75 and s.speed<.35 then finished=true;break end
 local g={x=q.x,z=q.z,y=s.y,heading=q.heading,travel=true,alignTurn=true,curvedApproach=true,cruiseAltitudeHold=true,climbLimit=.35,descentLimit=0,
  speedLimit=8,approachSpeedTarget=Path.speedAt(plan,plan.progress,8,P.approachYawRate(s),P.brake(s),C.brakeDelay,256),
  approachRemaining=q.remaining,approachEndX=d.x,approachEndZ=d.z,approachEndHeading=d.heading,
  approachCurvature=q.curvature,approachRadius=plan.radius,approachCrossTrack=q.crossTrack,approachSampleX=s.x,approachSampleZ=s.z}
 local safe=V.protect(s,g);assert(not safe.radarHold,tostring(safe.radarHoldReason))
 local out,diag=F.step(ctrl,s,g,health);local w=Mix.wrench(out)
 assert(not diag.emergencyBrake and math.abs(out.M1)<=256 and math.abs(out.M2)<=256)
 if math.abs(q.curvature)>.002 then turnSamples=turnSamples+1;if out.M1<0 and out.M2<0 then forwardSamples=forwardSamples+1 end end
 local dt=s.dt
 s.yawRate=s.yawRate+(6.5*w.yaw-s.yawRate)*dt/2.5
 local omega=math.rad(s.yawRate)
 local nextForward=forward+((7.5*w.forward-forward)/3+omega*side)*dt
 side=side+((.45*w.side-side)/1.3-omega*forward)*dt;forward=nextForward
 s.heading=s.heading+s.yawRate*dt
 local h=math.rad(s.heading)
 s.vxWorld=forward*math.sin(h)+side*math.cos(h);s.vzWorld=forward*math.cos(h)-side*math.sin(h)
 s.x=s.x+s.vxWorld*dt;s.z=s.z+s.vzWorld*dt;s.speed=A.norm(s.vxWorld,s.vzWorld);s.rate=math.abs(s.yawRate)
end
print(('Synthetic terminal tracking: progress %.2f/%.2f, cross %.2f, target error %.2f, heading %.2f, forward-turn fraction %.2f'):format(plan.progress,plan.length,maxCross,A.norm(s.x-d.x,s.z-d.z),A.angle(s.heading,d.heading),forwardSamples/math.max(1,turnSamples)))
assert(finished and maxCross<6 and A.norm(s.x-d.x,s.z-d.z)<C.approachCaptureDistance and math.abs(A.angle(s.heading,d.heading))<15,'inertial terminal capture failed')
assert(turnSamples>50 and forwardSamples/turnSamples>.6,'turn consumes too much forward authority')
print('PASS: actual mixer/regulator follows a smooth terminal path with synthetic inertia')
