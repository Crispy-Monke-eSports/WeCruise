-- V2 retention borrows only a previously qualified interval, not an
-- unmetered legacy target snapshot. No authority after actual source loss.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance');local K=require('domination_kinetic')
local H=dofile('tests/fixtures/fixed_flight.lua');local rotors=require('domination_rotor_profile').rotors
local s=H.pose({time=1,y=165,hasPoseInterval=true,linearSource='native x1',vyWorld=0,liftGeneration=7})
local state={};local gas={ready=true,time=1,volume=10000}
local health={time=1,motors={},topology={},stressCaps={lift=C.liftHigh},meters={N={started=1,finished=1,used=48000,capacity=196608,impact={}}}}
local journal,revisions={},{};local bearings={time=1,rows={},groups={}}
for n in pairs(C.motors) do
 local v=C.liftSign[n] and 35*C.liftSign[n] or 0
 health.motors[n]={connected=true,commandable=true,target=v,expected=v,hasSource=true,overstress=false,network='N',anchor=n,speed=64,started=1,finished=1,observedRevision=0}
 health.topology[n]={network='N',anchor=n};health.meters.N.impact[n]=C.liftSign[n] and 336 or n=='T1' and 64 or 224;revisions[n]=0
 if C.liftSign[n] then for _,suffix in ipairs(C.bearingGroups[n]) do local normal=rotors[suffix].axialMin>0 and 1 or -1;bearings.rows['ship_propeller_bearing_'..suffix]={rotation=10,thrust=-normal*10*C.rotorForcePerDegree.lift} end end
end
local function sample(now,reason)
 s.time=now;s.observedAt=now;s.physics.time=now;gas.time=now;bearings.time=now
 for _,row in pairs(bearings.rows) do row.rotationStarted=now;row.rotationFinished=now;row.thrustStarted=now;row.thrustFinished=now end
 local interval,why
 if not reason then
  health.time=now;health.meters.N.started=now;health.meters.N.finished=now
  for _,m in pairs(health.motors) do m.started=now;m.finished=now end
  interval,why=K.intervalBudget(health,journal,revisions,now)
 else why=reason end
 s.liftReserve=P.observeLift(state,s,gas,health,{},now,bearings,s.liftGeneration,interval,why)
 return s.liftReserve
end
local first=sample(1);assert(P.lift(s) and first.headroom>0 and first.source=='COMMAND_KINETIC_INTERVAL')
local retained=sample(1.5,'JOURNAL_GAP')
assert(retained.quality=='RETAINED' and retained.headroom<=first.headroom*.5 and retained.estimatedAt==1 and retained.validUntil==first.validUntil)
assert(not P.lift(s) and P.lift(s,true),'retained evidence never admits departure')
assert(sample(1.9,'JOURNAL_GAP').estimatedAt==1,'repeated race never refreshes evidence')
assert(sample(2.01,'JOURNAL_GAP').quality=='UNKNOWN' and not P.lift(s,true),'original interval deadline is immutable')
assert(sample(3).quality=='ESTIMATED')
local row=health.motors.S1;row.hasSource=false;row.inFlight=true
assert(sample(3.1,'JOURNAL_GAP').quality=='UNKNOWN','even incoherent explicit lift source loss is not retained')
row.hasSource=true;row.inFlight=nil;sample(4);assert(P.lift(s))
row.network='B';assert(sample(4.1,'JOURNAL_GAP').quality=='UNKNOWN','topology change revokes retention')
row.network='N';sample(5);s.liftGeneration=8
assert(sample(5.1,'JOURNAL_GAP').quality=='UNKNOWN','generation change revokes retention')
s.liftReserve={quality='ESTIMATED',estimatedAt=s.time,headroom=5,generation=7}
assert(not P.lift(s) and not P.lift(s,true))
print('PASS: V2 interval-only reserve, immutable deadline, actual source loss and generation')
