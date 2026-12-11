-- B01/B02: an RSC revision race is not new reserve evidence.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({time=1,y=165,hasPoseInterval=true,linearSource='native x1',vyWorld=0,liftGeneration=7})
local state={};local gas={ready=true,time=1,volume=10000}
local health={time=1,motors={},stressCaps={lift=C.liftHigh}}
for n,sign in pairs(C.liftSign) do health.motors[n]={target=35*sign,hasSource=true,overstress=false,network='A',speed=64,identityCoherent=true,started=1} end
local function sample(now)
 s.time=now;s.observedAt=now;s.physics.time=now;gas.time=now
 s.liftReserve=P.observeLift(state,s,gas,health,{},now,{time=now,groups={}},s.liftGeneration)
 return s.liftReserve
end
local first=sample(1);assert(P.lift(s) and first.headroom>0)
local row=health.motors.S1
health.time=1.5;row.started=1.5;row.hasSource=false;row.inFlight=true;row.identityCoherent=false
local retained=sample(1.5)
assert(retained.quality=='RETAINED' and retained.headroom<=first.headroom*.5 and retained.estimatedAt==1)
assert(not P.lift(s) and P.lift(s,true),'retained evidence never admits departure')
assert(sample(1.9).estimatedAt==1,'repeated race never refreshes evidence')
assert(sample(2.26).quality=='UNKNOWN' and not P.lift(s,true),'race expires')
row.hasSource=true;row.inFlight=nil;row.identityCoherent=true;row.started=3;health.time=3
assert(sample(3).quality~='UNKNOWN')
row.hasSource=false;row.started=3.1;health.time=3.1
assert(sample(3.1).quality=='UNKNOWN','coherent loss is not a race')
row.hasSource=true;health.time=4;row.started=4;assert(P.lift(s)==nil)
sample(4);assert(P.lift(s))
row.hasSource=false;row.inFlight=true;row.identityCoherent=false;row.network='B';health.time=4.1
assert(sample(4.1).quality=='UNKNOWN','topology change revokes retention')
row.network='A';row.inFlight=nil;row.identityCoherent=true;row.hasSource=true;row.started=5;health.time=5;sample(5)
s.liftGeneration=8;row.hasSource=false;row.inFlight=true;row.identityCoherent=false;health.time=5.1
assert(sample(5.1).quality=='UNKNOWN','generation change revokes retention')
-- A new admission cannot borrow an old observation's generation.
s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=5,generation=7}
assert(not P.lift(s) and not P.lift(s,true))
print('PASS: lift reserve revision race, immutable evidence, source loss and generation')
