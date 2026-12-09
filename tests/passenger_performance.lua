package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_guidance');local M=require('domination_mission');local P=require('domination_performance');local R=require('domination_radar');local V=require('domination_vertical');local F=require('domination_control');local Z=require('domination_balloons');local T=require('domination_throttle')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,z=0,y=100,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pressure=.65,dt=.1}
H.pose(s);H.scan(s,70)
local d={x=0,z=90,heading=0,clearance=1}
local alt=G.dynamicAltitude(s,d)
assert(alt and alt<C.cruiseY,'observed short route selects lower altitude')
assert(not G.dynamicAltitude(s,{x=0,z=1000}), 'long route retains fallback')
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
print('PASS: passenger low altitude, turn corridor, cruise stability and predictive gas braking')
