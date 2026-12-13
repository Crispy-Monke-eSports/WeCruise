package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local M=require('domination_mission');local P=require('domination_performance')
local V=require('domination_vertical');local Z=require('domination_balloons');local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=120,time=10,heading=0,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.4,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,70)
local gas={ready=true,time=s.time,zones={},totalTarget=0,volume=0}
for key,spec in pairs(C.burnerZones) do gas.zones[key]={volume=spec.capacity*.98,commanded=math.floor(spec.capacity*.98)};gas.volume=gas.volume+gas.zones[key].volume;gas.totalTarget=gas.totalTarget+gas.zones[key].commanded end
local m=M.new();assert(M.start(m,{x=0,z=5000,heading=0,clearance=1},s))
local g=M.step(m,s,gas,{collective=48,saturated=false},s.time)
assert(m.phase=='DEPART' and m.balloonCruise=='FILL' and g.balloonFill and not g.travel and not g.emergencyBrake)
assert(not P.fullBalloons(gas,s.time),'98 percent is not 100 percent')
local targets,plan=Z.plan(gas,s,g,nil,nil,.75);assert(plan.fullBalloon and plan.total==C.burnerCapacity)
local sum=0;for _,rpm in pairs(targets) do sum=sum+rpm end;assert(sum==C.burnerCapacity)
for key,spec in pairs(C.burnerZones) do gas.zones[key].volume=spec.capacity;gas.zones[key].commanded=spec.capacity end
gas.volume=C.burnerCapacity;gas.totalTarget=C.burnerCapacity
s.time=s.time+.1;gas.time=s.time;H.refresh(s)
g=M.step(m,s,gas,{collective=56,saturated=true},s.time)
assert(m.phase~='DEPART' and g.travel and g.fullCruise and g.balloonFill and not g.emergencyBrake,'full measured volume releases cruise without fixed altitude or reserve dwell')
assert(m.effectiveCruiseY<C.cruiseY,'observed height, not fixed Y185')
s.y=150;s.time=s.time+.1;gas.time=s.time;H.refresh(s);g=M.step(m,s,gas,{collective=48},s.time)
assert(g.travel and g.balloonFill and m.effectiveCruiseY>=150,'full gas permits continuing ascent')
s.y=C.guardY-1;s.time=s.time+.1;gas.time=s.time;H.refresh(s)
local blocked=V.protect(s,g);assert(blocked.balloonFillBlocked and blocked.radarClimbBlocked and blocked.climbLimit==0,'ceiling still prevents further fill')
local _,ceilingPlan=Z.plan(gas,s,blocked,nil,nil,.75);assert(not ceilingPlan.fullBalloon,'blocked fill cannot produce full-capacity command')
M.hold(m,s);assert(not m.balloonCruise)
print('PASS: full measured chamber capacity releases ordinary cruise, ceiling guard and HOLD retained')
