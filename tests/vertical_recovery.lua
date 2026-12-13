package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local P=require('domination_performance')
local V=require('domination_vertical')
local Vertical=require('domination_vertical_regulator')
local Safety=require('domination_safety')
local F=require('domination_control')
local Mix=require('domination_mixer')
local Z=require('domination_balloons')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,y=115,z=0,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=1,dt=.1,hasPoseInterval=true,linearSource='native'}
H.pose(s);H.scan(s,60)
local K=require('domination_kinetic');local rotors=require('domination_rotor_profile').rotors
local h={time=1,motors={},topology={},meters={N={started=1,finished=1,used=66000,capacity=196608,impact={}}}}
local bearings={time=1,rows={},groups={}}
for n in pairs(C.motors) do
 local v=C.liftSign[n] and 48*C.liftSign[n] or 0
 h.motors[n]={target=v,expected=v,hasSource=true,overstress=false,network='N',anchor=n,connected=true,commandable=true,speed=64,started=1,finished=1,observedRevision=0}
 h.topology[n]={network='N',anchor=n};h.meters.N.impact[n]=C.liftSign[n] and 336 or n=='T1' and 64 or 224
 if C.liftSign[n] then for _,suffix in ipairs(C.bearingGroups[n]) do local normal=rotors[suffix].axialMin>0 and 1 or -1;bearings.rows['ship_propeller_bearing_'..suffix]={rotation=14.4,thrust=-normal*14.4*C.rotorForcePerDegree.lift} end end
end
local gas={ready=true,time=1,volume=13500}
local est={}
local function observe()
 h.time=s.time;h.meters.N.started=s.time;h.meters.N.finished=s.time;bearings.time=s.time
 for _,row in pairs(bearings.rows) do row.rotationStarted=s.time;row.rotationFinished=s.time;row.thrustStarted=s.time;row.thrustFinished=s.time end
 for _,m in pairs(h.motors) do m.started=s.time;m.finished=s.time end
 local interval,why=K.intervalBudget(h,{},{},s.time)
 return P.observeLift(est,s,gas,h,nil,s.time,bearings,1,interval,why)
end
local good=observe();assert(good.quality=='ESTIMATED' and good.headroom>0 and good.gasVolume==gas.volume)
s.time=1.1;s.vyWorld=.2
local observed=observe();assert(observed.quality=='ESTIMATED' and observed.observedAcceleration>0)
s.pressure=.5
assert(observe().headroom<good.headroom)
s.pressure=1;s.physics.mass=s.physics.mass*2
assert(observe().headroom<good.headroom)
s.physics.mass=C.referenceMass;h.stressCaps={lift=45}
assert(observe().headroom==0,'headroom never counts command above a derated cap')
h.stressCaps=nil;gas.ready=false
assert(observe().quality=='UNKNOWN')
gas.ready=true;gas.time=-10
assert(observe().quality=='UNKNOWN')
gas.time=1
h.motors.S1.hasSource=false
assert(observe().quality=='UNKNOWN')
h.motors.S1.hasSource=true

-- Protection cannot infer extra ascent room from stale radar, and
-- a near-saturated propulsor never improves the kinematic brake model.
s.vyWorld=.3;s.tilt=0;s.time=1.1;H.scan(s,90)
s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=3,gasVolume=13500,observedAcceleration=.2}
local adaptive=V.limits(s,140,false)
s.radar.time=s.time-2
local baseline=V.limits(s,140,false)
assert(adaptive>baseline and adaptive<=C.climbMax)
s.liftReserve.headroom=0;s.liftReserve.estimatedAt=s.time;s.vyWorld=-2
local _,_,limited=V.stopping(s,20,false,C.seaBrakeDelay)
s.liftReserve=nil
local _,_,unlimited=V.stopping(s,20,false,C.seaBrakeDelay)
assert(limited>unlimited,'low measured reserve only tightens braking')

local g={x=0,z=0,y=125,heading=0,climbLimit=.35}
local function collective(deg)
 local angle=math.rad(deg)/2
 s.q={w=math.cos(angle),x=math.sin(angle),y=0,z=0};s.tilt=deg
 local estimate=observe();s.liftReserve=estimate
 local _,_,_,req,out=Vertical.step(F.new(),s,g,{},.1,0,0)
 for n,rpm in pairs(out)do assert(math.abs(rpm)<=C.liftMax and rpm*C.liftSign[n]>=0)end
 return req
end
s.vyWorld=-.45
local level=collective(0)
assert(collective(30)>level,'moderate known tilt adds limited compensation')
assert(collective(40)<=Mix.force(C.liftHigh),'compensation does not raise ceiling')
assert(collective(90)<=Mix.force(C.liftNeutral) and collective(180)<=Mix.force(C.liftLow),'extreme tilt never requests false upward thrust')

H.pose(s);s.tilt=0;s.vyWorld=-3;s.time=2
H.scan(s,60)
local ctx={generation=9,health={},movementAuthorized=true,activeRoute=true}
local intent={generation=9,validUntil=3,revision=1,goal={x=0,z=30,y=115,heading=0,travel=true,climbLimit=.6}}
local recovery=V.liftRecovery(nil,s,intent,ctx,2)
assert(recovery and recovery.y>s.y,'power-cut-like sink arrests above the descent path')
ctx.liftRecovery=recovery
local safe,decision=Safety.new():evaluate(s,intent,ctx,2)
assert(decision.mode=='RECOVERY' and not decision.permissions.translate and not decision.permissions.rotate and not decision.permissions.descend)
assert(safe.recoveryFillOnly and safe.y>s.y)
local fill=Safety.gasGoal(s,intent,ctx,2)
assert(fill and Safety.gasValid(s,intent,intent,fill,ctx,2,true))
assert(not Safety.gasValid(s,intent,intent,fill,ctx,2,false))
ctx.holdPending=true
assert(not V.liftRecovery(recovery,s,intent,ctx,2) and not Safety.gasValid(s,intent,intent,fill,ctx,2,true))
ctx.holdPending=false;ctx.liftRecovery=nil;ctx.faultLatched=true;s.poseValid=false
assert(not Safety.gasGoal(s,nil,ctx,2))
s.poseValid=true;ctx.faultLatched=false;ctx.liftRecovery=recovery
s.radar.groups.up.ready=false
assert(not Safety.gasGoal(s,intent,ctx,2),'missing upper clearance fences gas recovery')
H.scan(s,60)
local state={totalTarget=9000,zones={}}
for _,key in ipairs(Z.order)do local amount=9000*Z.zones[key].capacity/Z.capacity;state.zones[key]={volume=amount,commanded=amount}end
local _,plan=Z.plan(state,s,fill,{collective=56,saturated=false},nil,1)
assert(plan.verticalBrake and plan.total>=state.totalTarget,'gas does not fight fast sink recovery')
ctx.liftRecovery=nil;s.vyWorld=0;intent.validUntil=10
local st=V.liftRecovery(recovery,s,intent,ctx,2)
assert(st and st.since==2 and V.liftRecovery(st,s,intent,ctx,3),'stable exit has dwell')
assert(not V.liftRecovery(st,s,intent,ctx,4),'releases after stable dwell')
print('PASS: observed lift reserve, quaternion projection, bounded recovery and monotonic gas lease')

-- A normal advisory cruise must not fall through to the strict radar
-- braking envelope merely because the vertical controller arrests sink.
local a=H.pose({x=0,z=0,y=165,time=20,heading=0,poseValid=true,hasPoseInterval=true,tilt=0,vyWorld=-.8,vxWorld=0,vzWorld=7.2,speed=7.2,pitchRate=0,rollRate=0})
H.scan(a,70);a.brakeUnavailable=true;a.braking={main=0,side=0,quality='UNAVAILABLE'}
local context={generation=10,health={capabilityAvailable=false,capabilityReason='SOURCE_OR_TOPOLOGY'},movementAuthorized=true,activeRoute=true}
local cruise={generation=10,revision=1,validUntil=30,goal={x=0,z=2000,y=165,heading=0,travel=true,fullCruise=true,radarAdvisory=true,speedLimit=8}}
local correction=assert(V.liftRecovery(nil,a,cruise,context,a.time));assert(correction.transit)
context.liftRecovery=correction
local safe,decision=Safety.new():evaluate(a,cruise,context,a.time)
assert(safe.travel and safe.speedLimit==8 and safe.descentLimit==0 and not safe.emergencyBrake and decision.permissions.translate,'vertical arrest preserves advisory travel')
a.vyWorld=-3;context.liftRecovery=assert(V.liftRecovery(nil,a,cruise,context,a.time));assert(not context.liftRecovery.transit)
safe,decision=Safety.new():evaluate(a,cruise,context,a.time)
assert(safe.noTranslate and safe.coastHold and not safe.emergencyBrake and not decision.permissions.translate,'strong vertical recovery coasts instead of inventing a horizontal emergency')
