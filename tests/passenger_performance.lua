package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_guidance');local M=require('domination_mission');local P=require('domination_performance');local R=require('domination_radar');local V=require('domination_vertical');local F=require('domination_control');local Z=require('domination_balloons');local T=require('domination_throttle')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,z=0,y=100,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pressure=.65,dt=.1}
H.pose(s);H.scan(s,70)
local d={x=0,z=90,heading=0,clearance=1}
local alt=G.dynamicAltitude(s,d)
assert(alt and alt<C.cruiseY,'observed short route selects lower altitude')
assert(not G.dynamicAltitude(s,{x=0,z=1000}), 'incomplete destination cannot select a route')
assert(not G.dynamicAltitude(s,{x=0,z=1000,clearance=1,heading=0}))
C.dynamicCruiseRolling=true
assert(G.dynamicAltitude(s,{x=0,z=1000,clearance=1,heading=0})<C.cruiseY,
 'a long route can use a verified rolling corridor')
C.dynamicCruiseRolling=false
local old=s.radar.groups.aft.ready;s.radar.groups.aft.ready=false
assert(not G.dynamicAltitude(s,d),'missing direction forbids low route')
s.radar.groups.aft.ready=old
local m=M.new();assert(M.start(m,d,s) and m.dynamicCruise)
assert(P.brake(s,true)>P.brake(s) and P.brake(s)>.18*P.factor(s),'separate measured-envelope coefficients')
local g={x=s.x,z=s.z,y=150,heading=90,brakeOnly=true,alignTurn=true,departureTurn=true,climbLimit=1}
assert(G.turnDuringClimb(s))
local checked=V.protect(s,g);assert(checked.alignTurn and not checked.rotationBlocked)
s.radar.groups.aft.ready=false;checked=V.protect(s,g)
assert(checked.rotationBlocked and checked.y==150,'losing turning corridor inhibits yaw, preserves guarded climb')
H.scan(s,70)
s.pitch=2.2;s.tilt=2.2
local _,warningTurn=T.step(F.new(),s,{alignTurn=true,brakeOnly=true},{},.1,0,1)
local _,warningCruise=T.step(F.new(),s,{travel=true,fullCruise=true},{},.1,0,1)
-- Roll has a strict cruise threshold even with relaxed longitudinal cruise pitch.
s.roll=2.2;s.pitch=0
_,warningTurn=T.step(F.new(),s,{alignTurn=true,brakeOnly=true},{},.1,0,1)
_,warningCruise=T.step(F.new(),s,{travel=true,fullCruise=true},{},.1,0,1)
assert(not warningTurn and warningCruise,'only maneuver permits transient roll')
s.roll=0;s.tilt=0;s.pitch=0;s.y=185;s.vyWorld=-2.6;H.scan(s,70)
local state={totalTarget=9000,zones={}}
for _,key in ipairs(Z.order)do local amount=9000*Z.zones[key].capacity/Z.capacity;state.zones[key]={volume=amount,commanded=amount}end
local _,plan=Z.plan(state,s,{x=0,z=0,y=100,heading=0,descentLimit=1.5,climbLimit=.35},{collective=56,saturated=false},nil,1)
assert(plan.verticalBrake and plan.gasRiseLimit==C.gasBrakeRise and plan.total>state.totalTarget,'overspeed sink restores lift before arrival')
-- Speed overshoot must remove positive power without erasing a learned
-- drag bias; the next acceleration can resume smoothly.
s.y=185;s.vyWorld=0;s.speed=4;s.vzWorld=4;H.scan(s,70)
local cruise={x=0,z=1000,y=185,heading=0,travel=true,fullCruise=true,speedLimit=4}
local ctrl=F.new();ctrl.limit=256;ctrl.stable=100;ctrl.cruiseBias=100
local _,d2=F.step(ctrl,s,cruise,{})
assert(d2.cruiseBias>0 and d2.appliedMain*C.forwardSign<=0,'protected overspeed retains drag estimate without forward thrust')
-- T1 may use both full signed limits in a protected lateral move even
-- though the independent longitudinal precision cap is still 24 RPM.
local Translation=require('domination_translation')
s.x,s.z,s.y=0,0,185;s.speed=0;s.vxWorld=0;s.vzWorld=0;s.vyWorld=0;s.heading=0;H.scan(s,70)
local localGoal={x=6,z=0,y=185,heading=0,localManeuver=true,localTranslation=true,reverseAuthorized=true,speedLimit=.35,precisionDriveLimit=48}
local side=F.new()
for _,sign in ipairs({1,-1}) do
 localGoal.x=6*sign
 for i=1,70 do Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,24,false,1) end
 assert(side.side==sign*C.sideSign*256 and math.abs(side.main)<=24,'independent signed T1 authority')
end
local _,_,_,_,_,_,_,_,_,sideDetail=Translation.step(side,s,localGoal,{},.1,0,false,false,false,true,24,false,1)
assert(math.abs(side.side)<=24 and not sideDetail.strongSide,'warning immediately withdraws high T1 output')
side.side=256;localGoal.reverseAuthorized=false;localGoal.radarHold=true;localGoal.brakeOnly=true
Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,64,false,1)
assert(math.abs(side.side)<=64,'blocked corridor revokes high T1 authority')
side.side=256;localGoal.localTranslation=false;localGoal.brakeOnly=false;localGoal.arrivalPrecision=true
Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,12,false,1)
assert(math.abs(side.side)<=12,'arrival retains fine precision budget')
-- Measured T1 drag feedforward is local only, sign-correct, and
-- removed as the actual body-axis velocity reaches its target.
localGoal={x=6,z=0,y=185,heading=0,localManeuver=true,localTranslation=true,reverseAuthorized=true,speedLimit=.35,precisionDriveLimit=48}
side=F.new();s.vxWorld=.20;s.speed=.20
local _,_,_,_,_,_,_,_,_,dff=Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,24,false,1)
assert(dff.sideFeedforward>0 and dff.sideP>0,'positive lateral feedforward under target')
s.vxWorld=.35;s.speed=.35;side.side=-256
local _,tcmd,_,_,_,_,_,_,_,atLimit=Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,24,false,1)
assert(atLimit.sideFeedforward==0 and tcmd*C.sideSign<=1e-8 and side.side*C.sideSign<=1e-8,'no positive T1 drive at lateral speed limit')
localGoal.x=-6;s.vxWorld=-.2;s.speed=.2
local _,_,_,_,_,_,_,_,_,neg=Translation.step(side,s,localGoal,{},.1,0,false,false,false,false,24,false,1)
assert(neg.sideFeedforward<0 and math.abs(neg.sideFeedforward)>dff.sideFeedforward,'asymmetric measured lateral feedforward')
local Yaw=require('domination_yaw')
side.side=256;side.yTrim=0;s.yawRate=0
local _,_,_,_,_,_,yd=Yaw.step(side,s,localGoal,.1,0,0,false,256,0,true)
assert(math.abs(yd.sideFF-256*C.localSideYawFF)<1e-8,'local yaw compensation uses new calibration')
local _,_,_,_,_,_,ordinaryYaw=Yaw.step(side,s,{travel=true,fullCruise=true},.1,0,0,false,256,0,false)
assert(ordinaryYaw.sideFF==256*C.feedforward.yawSide,'cruise yaw feedforward unchanged')
local Vertical=require('domination_vertical_regulator')
s.vxWorld=0;s.speed=0;s.vyWorld=-5.276;s.y=185;H.scan(s,70)
local vg={x=0,z=0,y=185,heading=0,climbLimit=.6,descentLimit=0}
local _,_,_,_,lift,_,_,_,vd=Vertical.step(F.new(),s,vg,{},.1,0,0)
assert(vd.liftRecovery==1 and vd.liftCeiling==64 and math.abs(lift.S1)==64,'excessive sink uses full available collective')
local _,_,_,_,_,_,_,_,blocked=Vertical.step(F.new(),s,{x=0,z=0,y=185,heading=0,radarClimbBlocked=true},{},.1,0,0)
assert(blocked.liftCeiling==56,'overhead obstruction forbids additional collective')
local _,_,_,_,_,_,_,_,fault=Vertical.step(F.new(),s,vg,{gyroFault=true},.1,0,0)
assert(fault.liftCeiling==56,'gyro fault forbids additional collective')
s.vyWorld=0
local _,_,_,_,_,_,_,_,steady=Vertical.step(F.new(),s,vg,{},.1,0,0)
assert(steady.liftCeiling==56 and steady.liftRecovery==0,'ordinary cruise collective unchanged')
print('PASS: passenger low altitude, turn corridor, cruise stability and predictive gas braking')
