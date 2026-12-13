-- B08: independently timed native and derivative samples.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local S=require('domination_sensors')
local now,z,native=0,0,7.10
os.clock=function()return now end
sublevel={getLogicalPose=function()return {position={x=0,y=165,z=z},orientation={w=1,x=0,y=0,z=0}} end,
 getLinearVelocity=function()return {x=0,y=0,z=native} end,getAngularVelocity=function()return {x=0,y=0,z=0} end}
local function step(dt,rate)
 now=now+dt;z=z+dt*rate;return S.sample()
end
S.sample()
for i=1,5 do step(.1,7.10) end
local g=step(.25,2.84)
assert(math.abs(g.speed-7.10)<1e-6 and g.linearQuality=='TIMING_MISMATCH','short aligned disagreement must not jump the reference')
assert(g.motionBounds.speed>=7.10-1e-6 and g.motionBounds.fore>=7.10-1e-6)
g=step(.1,7.10);assert(math.abs(g.speed-7.10)<1e-6)
native=0;g=step(.1,0);assert(g.speed==0,'real stop in both sources is immediate')
native=7.10;for i=1,4 do step(.1,7.10) end
g=step(.25,2.84);assert(g.speed>6)
g=step(.25,2.84);assert(math.abs(g.speed-2.84)<1e-6 and g.motionBounds.speed>=7.10-1e-6,'persistent disagreement falls back, safety keeps high source')
g=step(.8,2.84);assert(g.discontinuity and not g.hasPoseInterval)
S.resetPose();g=step(.1,0);assert(not g.hasPoseInterval and not g.rateWindowSeconds)
print('PASS: timed velocity continuity, real stop, persistent disagreement and stale pose')

-- Actual 2026-12-12 log signature: 5.23 b/s native vs 12.99 b/s
-- single derivative. A paired delayed displacement agrees with native.
S.resetPose();native=5.23;step(.1,0)
for i=1,6 do step(.05,5.23) end
step(.10,1.35);g=step(.05,12.99)
assert(g.linearSafetyQuality=='PAIRED_TIMING_SPIKE' and math.abs(g.speed-5.23)<.001,'paired timing spike must not accelerate the controller reference')
assert(g.motionBounds.speed<6 and g.poseLinearZ>12.9,'qualified bound excludes only corroborated timing outlier; raw rate remains recorded')
g=step(.05,12.99)
assert(g.motionBounds.speed>12.9 and g.linearSafetyQuality=='CONSERVATIVE_ALL_SOURCES','persistent disagreement stays conservative')
-- A genuine acceleration, also seen by native, must never be discarded.
native=12.99;g=step(.05,12.99);assert(g.motionBounds.speed>12.9)
-- Missing independent native evidence: keep the raw derivative.
sublevel.getLinearVelocity=nil;g=step(.05,20);assert(g.motionBounds.speed>19.9)
print('PASS: paired timing spikes, persistent disagreement and genuine acceleration')

-- Return-flight signature at 406.70: one 250 ms sample followed by 100 ms.
-- Exact decimal thresholds must be inclusive despite binary floating point.
sublevel.getLinearVelocity=function()return {x=0,y=0,z=native} end
S.resetPose();now=405.75;z=0;native=6.55;S.sample()
for i=1,6 do step(.1,native) end
step(.25,native*.6);g=step(.1,native*2)
assert(g.linearSafetyQuality=='PAIRED_TIMING_SPIKE' and g.motionBounds.speed<7 and g.poseLinearZ>13,'350 ms paired timing signature from return flight')
g=step(.1,native*2);assert(g.motionBounds.speed>13,'persistent high derivative remains authoritative')
print('PASS: inclusive paired timing boundary')

-- Long-trip physics batches: three or four ticks arrive in one 50 ms read.
for _,n in ipairs({3,4}) do
 S.resetPose();native=7.56;step(.1,0)
 for i=1,6 do step(.05,native) end
 for i=1,n-1 do step(.05,0) end
 g=step(.05,native*n)
 assert(g.linearSafetyQuality=='PAIRED_TIMING_SPIKE' and g.motionBounds.speed<8,'corroborated '..n..'-tick batch')
 g=step(.05,native*n);assert(g.motionBounds.speed>native*n-.001,'persistent high derivative remains conservative')
end

-- Recorded 500.50/500.55: 300 ms with one tick, then 50 ms with six.
S.resetPose();now=499.3;z=0;native=7.4707;S.sample()
for i=1,6 do step(.15,native) end
g=step(.30,native/6);assert(math.abs(g.speed-native)<.001,'corroborated short displacement maintains native reference')
g=step(.05,native*6);assert(g.linearSafetyQuality=='PAIRED_TIMING_SPIKE' and math.abs(g.speed-native)<.001 and g.poseLinearZ>44 and g.motionBounds.speed<8,'sixfold delayed batch is qualified only by matching paired displacement')
g=step(.05,native*6);assert(g.motionBounds.speed>44,'sustained disagreement not suppressed')
