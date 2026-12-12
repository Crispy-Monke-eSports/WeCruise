-- The interval is a conservative budget, not an RPM revision identity.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local K=require('domination_kinetic');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local h={time=10.05,motors={},topology={},meters={N={started=10,finished=10.05,used=65936,capacity=196608,impact={},idle={T1=true}}}}
local journal,revisions={},{}
for n in pairs(C.motors) do
 local v=C.liftSign[n] and -46 or 0
 h.motors[n]={connected=true,commandable=true,overstress=false,hasSource=true,network='N',anchor='A',speed=C.liftSign[n] and 64 or 0,
  expected=v,target=v,started=10,finished=10.05,observedRevision=2,identityCoherent=false}
 h.topology[n]={network='N',anchor='A'}
 h.meters.N.impact[n]=C.liftSign[n] and 336 or n=='T1' and 64 or 224
 revisions[n]=3
 journal[n]={[2]={revision=2,started=8,finished=8.05,ok=true,attempted=true,prior=v,target=v},
  [3]={revision=3,started=10.04,pending=true,prior=v,target=C.liftSign[n] and -45 or v}}
end
local interval,why=K.intervalBudget(h,journal,revisions,10.05)
assert(interval,why);local budget=interval.budgets['string:N']
assert(budget.intervalCharge==4*336 and interval.intervals.S1.maxAbs==46 and interval.intervals.S1.minAbs==45)
assert(budget.room<196608*.9-65936)
-- Old acknowledged readback inside the same command window is valid;
-- an external target outside every known command is not.
local motor=h.motors.S1;motor.target=-45
assert(K.intervalBudget(h,journal,revisions,10.05))
motor.target=-60;local bad,reason=K.intervalBudget(h,journal,revisions,10.05);assert(not bad and reason=='EXTERNAL_TARGET')
motor.target=-46
-- Coherent readback cannot use old commands to authorize an indefinite ramp.
motor.readCoherent=true;motor.target=-42
local pending,pendingWhy=K.intervalBudget(h,journal,revisions,10.05)
assert(not pending and pendingWhy=='TARGET_VERIFICATION_PENDING')
motor.readCoherent=nil;motor.target=-46
local s=H.pose({time=10.05,y=185,poseRevision=1,hasPoseInterval=true,liftGeneration=1})
local gas={ready=true,time=s.time,volume=10000}
local bearing={time=10,rows={},groups={}}
for n in pairs(C.liftSign) do for _,suffix in ipairs(C.bearingGroups[n]) do bearing.rows['ship_propeller_bearing_'..suffix]={rotation=13,thrust=(require('domination_rotor_profile').rotors[suffix].axialMin>0 and -1 or 1)*13*C.rotorForcePerDegree.lift,rotationStarted=10,rotationFinished=10,thrustStarted=10,thrustFinished=10} end end
s.liftReserve=P.observeLift({},s,gas,h,{},s.time,bearing,1,interval)
assert(s.liftReserve.source=='COMMAND_KINETIC_INTERVAL' and P.lift(s) and P.lift(s).headroom>2,'fresh independent evidence qualifies bounded reserve')
-- Still-spinning rotors after a command decrease reduce force headroom
-- even when the metered setpoint interval itself is unchanged.
local good=s.liftReserve.headroom
for _,row in pairs(bearing.rows) do
 local sg=row.thrust<0 and -1 or 1
 row.rotation=55*C.bearingRotationPerRPM;row.thrust=sg*row.rotation*C.rotorForcePerDegree.lift
end
local high=P.observeLift({},s,gas,h,{},s.time,bearing,1,interval)
assert(high.quality=='ESTIMATED' and high.headroom<good and high.headroom<=1.01)
local key=next(bearing.rows);local row=bearing.rows[key]
local original=row.thrust
row.thrust=-original
assert(P.observeLift({},s,gas,h,{},s.time,bearing,1,interval).reason=='LIFT_FORCE_DIRECTION_OR_STOP')
row.thrust=original;row.rotationStarted=9.8
assert(P.observeLift({},s,gas,h,{},s.time,bearing,1,interval).reason=='PAIR_TIME_SKEW')
row.rotationStarted=10
-- Expiry is tied to original meter/source, not repeated evaluation.
s.time=11.01;s.observedAt=11.01
assert(not P.lift(s) and not K.intervalBudget(h,journal,revisions,s.time))
h.motors.S1.hasSource=false
assert(not K.intervalBudget(h,journal,revisions,10.05),'explicit loss never rescued')
h.motors.S1.hasSource=true;h.motors.S1.network='B'
assert(not K.intervalBudget(h,journal,revisions,10.05),'changed topology never rescued')
h.motors.S1.network='N'
journal.S1[3].pending=false;journal.S1[3].finished=10.05;journal.S1[3].ok=false;journal.S1[3].attempted=true
assert(not K.intervalBudget(h,journal,revisions,10.05),'uncertain write invalidates interval')
journal.S1[3]=nil
assert(not K.intervalBudget(h,journal,revisions,10.05),'journal gap invalidates')
-- Surveyed T1 may be idle while a start is in flight. Its possible
-- increase is charged; this never establishes actual rotor feedback.
journal.S1[3]={revision=3,started=10.04,pending=true,prior=-46,target=-45}
h.motors.T1.target=0;h.motors.T1.expected=0;h.motors.T1.speed=0;h.motors.T1.hasSource=false;h.motors.T1.network=nil
journal.T1[3]={revision=3,started=10.04,pending=true,prior=0,target=-10}
local starting=assert(K.intervalBudget(h,journal,revisions,10.05))
assert(starting.intervals.T1.sourceState=='IDLE_COMMAND_TRANSITION' and starting.intervals.T1.maxAbs==10)
assert(starting.budgets['string:N'].intervalCharge==4*336+10*64)
h.motors.T1.target=-1
assert(not K.intervalBudget(h,journal,revisions,10.05),'active lost-source controller never qualifies as idle')
local state=P.admission(nil,1,nil,false,3)
state=P.admission(state,3,nil,false,3);assert(state.seconds==2 and not state.ready)
state=P.admission(state,3.2,'LIFT_RESERVE_UNKNOWN',true,3);assert(state.seconds==2 and not state.ready)
state=P.admission(state,3.8,nil,false,3);assert(state.seconds==2 and not state.ready)
state=P.admission(state,4.9,nil,false,3);assert(state.ready)
state=P.admission(state,5,'UNKNOWN',false,3);assert(not state.ready and state.seconds==0)
print('PASS: shared admission and independent source, conservative command/stress intervals, expiry, failure and topology')
