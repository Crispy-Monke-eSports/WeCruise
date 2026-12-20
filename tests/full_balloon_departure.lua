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
local fill=g
local targets,plan=Z.plan(gas,s,g,nil,nil,.75);assert(plan.fullBalloon and plan.total==C.burnerCapacity)
local sum=0;for _,rpm in pairs(targets) do sum=sum+rpm end;assert(sum==C.burnerCapacity)
for key,spec in pairs(C.burnerZones) do gas.zones[key].volume=spec.capacity;gas.zones[key].commanded=spec.capacity end
gas.volume=C.burnerCapacity;gas.totalTarget=C.burnerCapacity
s.time=s.time+.1;gas.time=s.time;H.refresh(s)
g=M.step(m,s,gas,{collective=56,saturated=true},s.time)
assert(m.phase~='DEPART' and g.travel and g.fullCruise and not g.balloonFill and not g.emergencyBrake,'full measured volume releases cruise without reserve dwell')
assert(m.effectiveCruiseY==180 and g.y==180,'target cruise altitude after fill')
s.y=150;s.time=s.time+.1;gas.time=s.time;H.refresh(s);g=M.step(m,s,gas,{collective=48},s.time)
assert(g.travel and not g.balloonFill and g.y==180 and V.goal(s,g)>0,'regulated ascent toward cruise height')
s.y=C.guardY-1;s.time=s.time+.1;gas.time=s.time;H.refresh(s)
local blocked=V.protect(s,fill);assert(blocked.balloonFillBlocked and blocked.radarClimbBlocked and blocked.climbLimit==0,'ceiling still prevents further fill')
local _,ceilingPlan=Z.plan(gas,s,blocked,nil,nil,.75);assert(not ceilingPlan.fullBalloon,'blocked fill cannot produce full-capacity command')
M.hold(m,s);assert(not m.balloonCruise)
print('PASS: full measured chamber capacity releases ordinary cruise, ceiling guard and HOLD retained')

-- Return from X1000 Z500: full chambers at heading 90, destination
-- bearing -127.6, climb still in progress. Start a rolling join.
s=H.pose({x=1000,z=500,y=175.54,time=63.35,heading=90,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=2.43,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,70);gas.time=s.time
local ret=M.new();assert(M.start(ret,{x=433,z=63,heading=0,clearance=1},s))
local rolling=M.step(ret,s,gas,{collective=48,saturated=false},s.time)
assert(ret.balloonCruise=='CRUISE' and ret.departCurve and rolling.departureCurve and rolling.travel and not rolling.balloonFill and rolling.y==180 and rolling.radarAdvisory and not rolling.emergencyBrake,'full chambers and off-course bow select a moving departure curve')
s.time=s.time+.1;gas.time=s.time;H.refresh(s);s.brakeUnavailable=true;s.braking={main=0,side=0,quality='UNAVAILABLE'}
rolling=M.step(ret,s,gas,{collective=48,saturated=false},s.time)
assert(rolling.travel and rolling.departureCurve and not rolling.emergencyBrake,'prediction gap does not interrupt full-balloon rolling join')
local Safety=require('domination_safety')
local turn={x=s.x,z=s.z,y=s.y,heading=-127,balloonFill=true,alignTurn=true,brakeOnly=true,descentLimit=0,climbLimit=.35}
local safe,decision=Safety.new():evaluate(s,{goal=turn,generation=1,validUntil=s.time+1},{generation=1,movementAuthorized=true,activeRoute=true,health={capabilityAvailable=false,capabilityReason='SOURCE_OR_TOPOLOGY'}},s.time)
assert(not safe.emergencyBrake and decision.permissions.rotate,'full-balloon fallback turn is not an emergency on unknown brake estimate')

-- Actual return at full gas: nearly 180 degrees off course. Direct
-- rolling pursuit must not repeatedly replace a long geometric arc.
s=H.pose({x=1000,z=1000,y=175.54,time=939.8,heading=31.197,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.2,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,70);gas.time=s.time
local reverse=M.new();assert(M.start(reverse,{x=433,z=63,heading=0,clearance=1},s))
local g=M.step(reverse,s,gas,{collective=48,saturated=false},s.time)
assert(g.approachStatus=='ROLLING_JOIN' and g.travel and not g.balloonFill and g.y==180 and not reverse.departCurve and not g.emergencyBrake,'180 degree return starts direct rolling turn without geometric restart')
local A=require('domination_math')
local original=math.abs(A.angle(g.heading,s.heading));assert(original>0 and original<=22.001)
for i=1,16 do
 s.heading=g.heading;s.q={w=math.cos(math.rad(s.heading)/2),x=0,y=math.sin(math.rad(s.heading)/2),z=0};s.time=s.time+.2;gas.time=s.time;H.refresh(s)
 g=M.step(reverse,s,gas,{collective=48,saturated=false},s.time)
 assert(g.travel and not g.emergencyBrake and not reverse.departCurve,'rolling join never replans or stops on course convergence')
 if reverse.departCurveComplete then break end
end
assert(reverse.departCurveComplete and g.fullCruise,'rolling join hands off directly to full cruise')
