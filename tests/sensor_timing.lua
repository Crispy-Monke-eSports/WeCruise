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
