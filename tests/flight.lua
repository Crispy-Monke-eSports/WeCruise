-- Run at project root: lua tests/flight.lua (or texlua tests/flight.lua).
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack
math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.cruiseY=226;C.seaHullOffset=0; -- synthetic fixtures use a hull-level pose reference
local A=require('domination_math');local F=require('domination_control');local M=require('domination_mission')
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0
local function check(ok,msg) assert(ok,msg);n=n+1 end
local function near(a,b,t) return math.abs(a-b)<(t or 0.01) end
local function quat(p,r,y)
 local a,b,c=math.rad(p)/2,math.rad(r)/2,math.rad(y)/2
 return A.mul({w=math.cos(c),x=0,y=math.sin(c),z=0},A.mul({w=math.cos(a),x=math.sin(a),y=0,z=0},{w=math.cos(b),x=0,y=0,z=math.sin(b)}))
end
local function sample(p,r,y)
 local s={x=0,y=80,z=0,q=quat(p or 0,r or 0,y or 0),dt=0.05,time=0,speed=0,rate=0,pitchRate=0,rollRate=0,yawRate=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=1}
 s.pitch,s.roll,s.heading,s.tilt=A.orientation(s.q);H.pose(s);H.scan(s,70);return s
end
local function lift(o,k)return o[k]*C.liftSign[k] end
local function checkBounds(o)
 for _,k in ipairs({'S1','S2','S3','S4'}) do assert(lift(o,k)>=C.liftMin and lift(o,k)<=C.liftMax and o[k]==math.floor(o[k])) end
 assert(math.abs(o.M1)<=256 and math.abs(o.M2)<=256 and math.abs(o.T1)<=128)
end
local f=F.new();local s=sample();local o,d=F.step(f,s,nil)
check(lift(o,'S1')==C.liftNeutral and lift(o,'S4')==C.liftNeutral,'neutral collective')
check(o.M1==0 and o.M2==0 and o.T1==0,'standby no translation')
o=F.step(f,sample(0,-8),nil);check(lift(o,'S1')>lift(o,'S2') and lift(o,'S3')>lift(o,'S4'),'low port gets more lift')
o=F.step(f,sample(8,0),nil);check(lift(o,'S1')>lift(o,'S3'),'pitch feedback sign')
o=F.step(f,sample(0,8),nil);check(lift(o,'S2')>lift(o,'S1'),'positive roll sign')
local mixed,use,scale,col=F.mix(7,4,40);check(near((lift(mixed,'S1')+lift(mixed,'S2')+lift(mixed,'S3')+lift(mixed,'S4'))/4,40),'unsaturated mixer preserves collective')
local m,u,sc,c=F.mix(100,-100,56);check(sc<1 and near(u,1) and near(c,32.5,.51) and near(c,(lift(m,'S1')+lift(m,'S2')+lift(m,'S3')+lift(m,'S4'))/4),'saturation shifts collective and reports achieved integer wrench')
for _,k in ipairs({'S1','S2','S3','S4'}) do check(lift(m,k)>=1 and lift(m,k)<=64,'saturation bounds') end
f=F.new();F.step(f,sample(0,0,20),nil)
for i=1,25 do o=F.step(f,sample(0,0,10),nil) end
check(o.M1>o.M2,'standby yaw hold positive correction')
for i=1,100 do o=F.step(f,sample(0,0,30),nil) end
check(o.M1<o.M2,'standby yaw hold negative correction')
f=F.new();s=sample();local g={x=0,z=50000,y=80,heading=0,vlimit=0.6,travel=true,fullCruise=true}
for i=1,900 do o,d=F.step(f,s,g);checkBounds(o) end
check(o.M1==-256 and o.M2==-256,'healthy straight flight reaches 256')
local old=d.limit;s=sample(0,1.7);o,d=F.step(f,s,g);check(d.limit<=old and d.limit>=old-1 and d.throttleStage=='PAUSE' and d.learningEvents==0,'moderate disturbance pauses rather than cuts')
for i=1,10 do o,d=F.step(f,s,g) end
check(d.learnedCap==256 and d.throttleStage=='PAUSE','short disturbance does not learn')
for i=1,40 do o,d=F.step(f,s,g) end
local learned=d.learnedCap;check(learned<256 and learned>200 and d.learningEvents==1,'one learned reduction from incident onset')
for i=1,120 do o,d=F.step(f,s,g) end
check(d.learnedCap==learned and d.learningEvents==1 and d.limit<learned,'no repeated learning during reduction')
s=sample(0,10);o,d=F.step(f,s,g);check(o.M1==0 and o.M2==0 and o.T1==0 and d.limit==0,'severe tilt stops drive')
s=sample();for i=1,40 do o,d=F.step(f,s,g) end;check(d.limit==0,'recovery dwell')
for i=1,100 do o,d=F.step(f,s,g) end;check(d.limit>0 and d.limit<256,'slow recovery')
for i=1,200 do o,d=F.step(f,s,g) end
check(d.learningEvents==1 and d.learnedCap==learned,'stable recovery retains one learned limit before reprobe')
for i=1,300 do o,d=F.step(f,s,g) end
check(d.learnedCap>learned and d.learningEvents==1,'stable reprobe restores learned cap gradually')
-- A vertical transient or degraded sensor must not teach a lower cruise ceiling.
local f2=F.new();local s2=sample()
for i=1,900 do F.step(f2,s2,g) end
s2.vyWorld=2.2
for i=1,60 do o,d=F.step(f2,s2,g) end
check(d.learningEvents==0 and d.learnedCap==256,'vertical transient does not teach a lower cap')
f2=F.new();s2=sample();for i=1,900 do F.step(f2,s2,g,{degraded=true}) end
s2=sample(2,0);for i=1,60 do o,d=F.step(f2,s2,g,{degraded=true}) end
check(d.learnedCap==256 and d.learningEvents==0,'degraded sensor cannot teach lower cap')
-- Feedforward applies on the same update as allocated common thrust.
f2=F.new();s2=sample();s2.pressure=0.5
for i=1,900 do o,d=F.step(f2,s2,g) end
check(near(d.mainFF,3) and near(d.pressureGain,2),'pressure-compensated feedforward at full thrust')

for i=1,1000 do o,d=F.step(f,s,g,{degraded=true}) end;check(math.abs(o.M1)<=C.degradedMax,'degraded cap')
o,d=F.step(f,s,g,{gyroFault=true});check(o.M1==0 and o.M2==0,'gyro fault blocks drive')
f=F.new();s=sample();local low,high;for i=1,40 do low=F.step(f,s,{x=0,z=0,y=75,heading=0,vlimit=0.35}) end;f=F.new();for i=1,40 do high=F.step(f,s,{x=0,z=0,y=85,heading=0,vlimit=0.35}) end;check(lift(low,'S1')<lift(high,'S1'),'vertical collective')
-- Damped synthetic two-axis plant, actuator lag and throttle-induced moment; not game physics.
f=F.new();local p,r,pr,rr=5,-4,0,0;local act={S1=48,S2=48,S3=48,S4=48}
for i=1,1000 do
 s=sample(p,r);s.pitchRate,s.rollRate,s.rate=pr,rr,A.norm(pr,rr)
 o,d=F.step(f,s,g)
 for k,v in pairs(act) do act[k]=v+0.2*(lift(o,k)-v) end
 local pm=(act.S3+act.S4-act.S1-act.S2)/4;local rm=(act.S2+act.S4-act.S1-act.S3)/4
 -- Roll torque for positive starboard lift is positive; check sign: positive roll -> starboard higher? original mixer: r negative -> S2 higher, torque +? world x positive starboard -> torque +z, so expected positive roll correction? inspect below.
 pr=pr+0.05*(0.6*pm-0.7*pr+0.6*math.abs(o.M1)/256)
 rr=rr+0.05*(-0.6*rm-0.7*rr-0.35)
 p=p+pr*0.05;r=r+rr*0.05
end
check(math.abs(p)<1 and math.abs(r)<1,'synthetic plant converges under disturbance: '..p..' '..r)
-- Initial heading alignment: no forward acceleration, faster bounded yaw, and rate reduction at speed.
f=F.new();s=sample(0,0,180);local turn={x=0,z=500,y=80,heading=0,vlimit=0.6,alignTurn=true,brakeOnly=true}
for i=1,100 do o,d=F.step(f,s,turn);checkBounds(o) end
check(math.abs(d.yawRateGoal)==C.alignRate,'alignment yaw target follows calibrated rate')
check(o.M1==-o.M2 and math.abs(o.M1)>C.yawMax and o.T1==0,'turn with no forward translation')
s.speed=8;s.vzWorld=8;o,d=F.step(f,s,turn);check(math.abs(d.yawRateGoal)<C.alignRate,'turn rate reduced at speed')
s=sample(0,0,2);o,d=F.step(f,s,turn);check(math.abs(d.yawRateGoal)<0.5,'near target slow yaw')
s=sample(0,10,90);o,d=F.step(f,s,turn);check(o.M1==0 and o.M2==0 and o.T1==0,'severe tilt stops alignment')
-- Slow synthetic yaw plant based on earlier measured order of magnitude; not a flight prediction.
f=F.new();local yawAngle=170;local yawRate=0;local maxRate=0
for i=1,6000 do
 s=sample(0,0,yawAngle);s.yawRate=yawRate;s.rate=math.abs(yawRate)
 o,d=F.step(f,s,turn);local torque=(o.M1-o.M2)/2
 yawRate=yawRate+0.05*(0.02*torque-1.0*yawRate);yawAngle=yawAngle+0.05*yawRate
 maxRate=math.max(maxRate,math.abs(yawRate))
end
check(math.abs(A.angle(yawAngle,0))<1 and math.abs(yawRate)<0.2 and maxRate>1,'synthetic yaw aligns and settles')
-- Mission transitions: no translation before clearance, high altitude cruise, radar loss and settle.
local mission=M.new();s=sample();s.radar=nil;check(M.start(mission,{x=0,z=100,clearance=1},s),'valid flight')
local gas={ready=true};local goal=H.step(M,mission,s,gas);check(mission.phase=='DEPART' and goal.z==0 and goal.y==80,'wait for radar')
H.scan(s,79);goal=H.step(M,mission,s,gas);check(goal.y>=85 and mission.phase=='DEPART','climb before cruise')
s.y=86;s.radar.clearance=7;goal=H.step(M,mission,s,gas);check(mission.phase=='DEPART' and goal.heading==s.heading and goal.y==C.cruiseY and not goal.travel,'clearance alone does not release climb')
goal=H.climbSettled(M,mission,s,gas);check(mission.phase=='ALT_HOLD' and goal.fullCruise,'departure at settled cruise altitude')
s.y=C.cruiseY-2;s.vyWorld=0.6;goal=H.step(M,mission,s,gas);check(mission.phase=='ALT_HOLD' and goal.fullCruise and not goal.preferGas500,'predict ceiling, preserve cruise')
s.z=100;s.y=80;s.vyWorld=0;s.radar=nil;goal=H.step(M,mission,s,gas);check(mission.phase=='ALIGN' and goal.y>=s.y,'no descent without radar')
H.scan(s,70);goal=H.step(M,mission,s,gas);check(mission.phase=='ALIGN' and goal.descentLimit==0,'arrival gate starts');s.time=s.time+C.arrivalAlignDwell+0.01;goal=H.step(M,mission,s,gas);check(mission.phase=='DESCEND' and near(goal.y,71+C.arrivalControlMargin),'descend to requested AGL with control reserve')
s.y=160;s.radar.clearance=90;s.radar.measured=90;goal=H.step(M,mission,s,gas);check(near(goal.vlimit,C.descentMax),'high altitude faster descent')
s.y=72;s.radar.clearance=2;s.radar.measured=2;goal=H.step(M,mission,s,gas);check(near(goal.vlimit,C.descentFinal),'slow final descent')
s.radar=nil;goal=H.step(M,mission,s,gas);check(mission.phase=='ALIGN' and goal.y>=s.y,'lost radar stops descent')
s.y=71;H.scan(s,70);local start=s.time;for i=1,400 do s.time=start+i*0.05;H.step(M,mission,s,gas) end
check(mission.phase=='ARRIVED','settled arrival')
M.hold(mission,s);check(mission.phase=='HOLD' and not mission.dest,'hold cancels route')
-- Misaligned departure must align before acceleration, with dwell and hysteretic re-entry.
mission=M.new();s=sample(0,0,180);s.y=100;H.scan(s,79)
check(M.start(mission,{x=0,z=500,clearance=1},s),'opposite heading route')
goal=H.step(M,mission,s,gas);check(mission.phase=='DEPART' and goal.departureTurn and goal.alignTurn and goal.brakeOnly and not goal.travel,'overlap verified climb and stationary turn')
s=sample(0,0,0);s.y=C.cruiseY;H.scan(s,79);s.time=10
goal=H.climbSettled(M,mission,s,gas);check(mission.phase=='ALT_HOLD' and goal.fullCruise,'aligned settled departure releases cruise')
s=sample(0,0,45);s.y=C.cruiseY;H.scan(s,79);s.time=12
check(H.step(M,mission,s,gas).alignTurn and mission.phase=='REALIGN','large course error reacquires heading')
-- Sensor wrap, direct rate unit detection and fallback.
local clock=0;os.clock=function()return clock end
local pos={x=0,y=20,z=0};local q=quat(0,0,179);local raw=math.rad(1)
sublevel={getLogicalPose=function()return {position=pos,orientation=q}end,getAngularVelocity=function()return {x=0,y=raw,z=0}end,getLinearVelocity=function()return {x=0,y=0,z=0.1}end}
aero={getAirPressure=function(v)assert(v==pos,'must pass native vector object');return 0.7 end}
local S=require('domination_sensors');local first=S.sample();check(first.pressure==nil,'pressure not read in fast loop');check(S.pollPressure(first)==true,'native position accepted by pressure API')
for i=1,5 do clock=clock+0.05;q=quat(0,0,179+i);pos.z=i*0.1;s=S.sample() end
check(near(s.yawRate,20,0.1) and s.angularSource=='blend x20','native angular unit detection and wrap')
check(near(s.vzWorld,2,0.1) and s.linearSource=='native x20','native linear units');check(s.pressure==0.7,'pressure cached by slow worker')
sublevel.getAngularVelocity=nil;clock=clock+0.05;q=quat(0,0,185);s=S.sample();check(near(s.yawRate,20,0.1) and s.angularSource=='pose','quaternion rate fallback')
local fresh=pos;local stale={};s.nativePosition=stale;aero.getAirPressure=function(v)assert(v==fresh,'invalid cached vector');return 0.6 end;check(S.pollPressure(s)==true,'fresh native pose fallback');aero.getAirPressure=function()error('sensor offline')end;local ok,why=S.pollPressure(s);check(ok==false and why:match('sensor offline'),'pressure failure surfaced');clock=clock+4;s=S.sample();check(s.pressure==nil,'stale pressure not reused')
check(s.discontinuity,'long pose timing gap detected')
S.resetPose();clock=clock+0.05;pos.z=5000;s=S.sample();check(not s.discontinuity and not s.hasPoseInterval and s.poseLinearZ==0,'reset prevents cross-gap derivative')
clock=clock+0.01;s=S.sample();check(s.discontinuity and not s.hasPoseInterval,'too-short pose interval detected')
S.resetPose();clock=clock+0.05;S.sample();clock=clock+0.05;pos.z=5000.1;s=S.sample();check(s.hasPoseInterval and not s.discontinuity and near(s.poseLinearZ,2,.001),'new derivative reference established')
print('PASS: '..n..' control, mission and sensor assertions; 1000-tick synthetic dynamics.')

-- After a previous disturbance, fresh measured reserve and stable flight
-- allow a faster but still slew-limited reprobe of main power.
local Throttle=require('domination_throttle')
local f3=F.new();f3.limit=100;f3.learnedCap=150;f3.stable=8
local probe=sample();probe.liftReserve={quality='OBSERVED',estimatedAt=probe.time,headroom=7}
local pg={travel=true,fullCruise=true}
for i=1,20 do Throttle.step(f3,probe,pg,{},.1,0,1) end
assert(f3.learnedCap>160 and f3.limit>140 and f3.limit<=C.mainMax,'qualified stable cruise restores power earlier')
local reduced=f3.learnedCap;probe.liftReserve=nil
Throttle.step(f3,probe,pg,{},.1,0,1);assert(f3.learnedCap==reduced,'unknown reserve cannot accelerate reprobe')
print('PASS: reserve-qualified throttle recovery')

-- Forward differential can turn at full power by slowing a main motor;
-- neither motor must reverse to meet a normal heading correction.
local Mix=require('domination_mixer')
local cmd,allocation=Mix.allocate(Mix.demand(C.forwardSign*256,40,0,0,0,48),{mainCap=256,forwardOnly=true})
assert(cmd.M1*C.forwardSign>=0 and cmd.M2*C.forwardSign>=0 and cmd.M1~=cmd.M2,'forward differential yaw')
assert(math.max(math.abs(cmd.M1),math.abs(cmd.M2))>=250 and allocation.achieved.forward>0 and allocation.priority=='forward-differential','keep outer motor near full power')

-- With no remaining forward power, do not manufacture a reverse/forward
-- motor pair merely to maintain yaw while coasting.
local idle,coast=Mix.allocate(Mix.demand(0,100,0,0,0,48),{mainCap=256,forwardOnly=true})
assert(idle.M1==0 and idle.M2==0 and coast.priority=='forward-differential','coast must not reverse or add thrust for yaw')
for rpm=180,0,-10 do
 local out=Mix.allocate(Mix.demand(C.forwardSign*rpm,90,0,0,0,48),{mainCap=256,forwardOnly=true})
 assert(out.M1*C.forwardSign>=0 and out.M2*C.forwardSign>=0,'no reversal during differential coast')
end
local braking=Mix.allocate(Mix.demand(-C.forwardSign*256,0,0,0,0,48),{mainCap=256,forwardOnly=true,brakeFirst=true})
assert(braking.M1*C.forwardSign<0 and braking.M2*C.forwardSign<0,'emergency counter-thrust unchanged')
print('PASS: no differential reversal during ordinary coast')
