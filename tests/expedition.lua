package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance');local R=require('domination_radar');local V=require('domination_vertical');local M=require('domination_mission');local X=require('domination_blackbox')
local count=0;local function check(ok,msg)assert(ok,msg);count=count+1 end
local function near(a,b)return math.abs(a-b)<.0001 end
local s={x=0,y=170,z=0,heading=0,tilt=0,vyWorld=0,speed=0,yawRate=0,time=1,pressure=1,q={w=1,x=0,y=0,z=0},unitScale=true,pivot={20481039.5,119,20485128.5},physics={mass=C.referenceMass,time=1,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}}
local function time(t)s.time=t;s.physics.time=t end
check(C.cruiseY==185,'requested altitude');check(near(P.brake(s),C.brakeAccel),'reference braking');s.physics.mass=C.referenceMass*2;s.pressure=.8;check(near(P.brake(s),C.brakeAccel*.4),'load and pressure decrease braking');s.physics.inertia[2][2]=C.referenceYawInertia*4;check(near(P.turn(s),.5),'yaw inertia limits turn');s.physics.mass=C.referenceMass;s.pressure=1;s.physics.inertia[2][2]=C.referenceYawInertia
check(R.bounds[1][1]<R.hullBounds[1][1] and R.bounds[2][1]>R.hullBounds[2][1],'propeller envelope includes outward disk');local x,y,z=R.worldPoint(s,.5,0,.5);check(near(x,0) and near(y,152) and near(z,0),'pivot transform')
local m=M.new();check(M.plan(m,{x=0,z=2000,clearance=1},s,'exp'),'plan');check(M.clearance(m,'exp',s),'authorized');s.radar={ready=true,kind='terrain',surfaceRefY=90,clearance=80};local full={ready=true,full=true};local diag={collective=56,saturated=false}
P.update(m,s,full,diag,V.floorY(s));time(31);P.update(m,s,full,diag,V.floorY(s));check(m.effectiveCruiseY==155 and m.departY==155 and m.liftHold and m.phase=='DEPART','plateau adapts 15 below sustained altitude')
local disk=dofile('tests/mock_blackbox_fs.lua');local snap=X.snapshot(m,true,false,nil,s.time);check(X.save(snap),'checkpoint adaptive flight');local _,restored=X.load();check(restored.effectiveCruiseY==155,'adaptive altitude restored');M.resume(restored,s);check(restored.departY==155,'resume uses effective altitude')
s.y=155;diag.collective=48;time(32);P.update(m,s,full,diag,V.floorY(s));time(38);P.update(m,s,full,diag,V.floorY(s));check(m.reserveReady and not m.liftHold,'reserve dwell releases hold');m.phase='CRUISE';s.vyWorld=-.5;time(39);P.update(m,s,full,diag,V.floorY(s));check(m.liftHold,'sinking cruise blocks travel')
s.vyWorld=0;s.y=150;s.radar.surfaceRefY=148;m.phase='DEPART';diag.collective=56;time(40);P.update(m,s,full,diag,V.floorY(s));time(71);P.update(m,s,full,diag,V.floorY(s));check(m.performance=='INSUFFICIENT_LIFT' and m.effectiveCruiseY==155,'no unsafe lower altitude')
s.physics.time=0;check(not P.physics(s),'stale physics rejected');check(M.validate({x=29999984,z=0,clearance=1})~=nil,'existing border validation unchanged')
local state={};s.speed=7;s.physics.mass=C.referenceMass;s.pressure=1;diag.appliedMain=64
for i=1,5 do time(80+i);s.speed=7-i*.05;P.observeBrake(state,{time=s.time,speed=s.speed,tilt=0,yawRate=0,physics=s.physics,pressure=1},diag) end
check(state.brakeFactor and state.brakeFactor<1,'measured poor braking only reduces model')
local stopped={};for i=1,5 do P.observeBrake(stopped,{time=100+i,speed=7,tilt=0,yawRate=0,pressure=1},diag) end
check(stopped.brakeUnavailable,'no measured braking inhibits further propulsion')
-- The independently sampled gas/physics data may be newer than pose but must
-- already exist at evaluation, and still satisfy the maximum-age limits.
local hover={phase='DEPART',dest={x=0,z=2000},departY=185,liftHold=true}
s.y=186.1;s.vyWorld=.05;s.speed=0;s.tilt=0;s.pressure=.613;diag.collective=50;diag.saturated=false
local gas={ready=true,full=false}
for i=0,60 do
 time(110+i*.1);gas.time=s.time+.02;s.physics.time=s.time+.03;s.observedAt=s.time+.04
 P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
end
check(hover.reserveReady and not hover.liftHold and hover.reserveReason=='READY','fresh async telemetry permits reserve dwell at small altitude deviation')
check(P.physics(s)~=nil,'physics published after pose but before observation accepted')
gas.time=s.time+.2;P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
check(not hover.reserveReady and hover.reserveReason=='GAS_STALE','truly future gas rejected')
gas.time=s.time-5;P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
check(not hover.reserveReady and hover.reserveReason=='GAS_STALE','stale gas rejected')
gas.time=s.time;s.physics.time=s.time+.2;P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
check(not hover.reserveReady and hover.reserveReason=='PHYSICS_STALE','truly future physics rejected')
s.physics.time=s.time;diag.collective=52;P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
check(not hover.reserveReady and hover.reserveReason=='COLLECTIVE_HIGH','lift reserve threshold retained')
diag.collective=50;s.vyWorld=-.26;P.update(hover,s,gas,diag,V.floorY(s),s.time+.05)
check(not hover.reserveReady and hover.reserveReason=='VERTICAL_SPEED','vertical settling threshold retained')
-- Gas settling uses the measured collective, not an instantaneous vertical
-- error that reverses with every small altitude oscillation.
local Z=require('domination_balloons')
local h={y=185.1,vyWorld=.05,tilt=0,pressure=.613}
local g={y=185,departureSettling=true}
local d={collective=56,saturated=false}
local step,effort=Z.departureGasStep(h,g,d,nil,1,-100,185.35)
check(step>0 and effort==8,'high collective unloads into available balloon volume')
step=Z.departureGasStep(h,g,d,effort,1,-100,187)
check(step==0,'predicted overshoot inhibits additional gas')
g.radarClimbBlocked=true;step=Z.departureGasStep(h,g,d,effort,1,-100,185.35)
check(step==-100,'radar protection keeps original vertical response')
g.radarClimbBlocked=nil;h.vyWorld=.3;step=Z.departureGasStep(h,g,d,effort,1,-100,185.35)
check(step==-100,'fast vertical motion keeps original regulation')
print('PASS: '..count..' expedition performance and geometry assertions.')
