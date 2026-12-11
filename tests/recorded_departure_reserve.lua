-- Real recorder reserve-evidence timing, replayed against production
-- qualification with a stationary synthetic pose/collective. Not a full
-- reconstruction of other workers or a counterfactual physical flight.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local rows=dofile('tests/fixtures/departure_reserve_98066a7.lua')
local m={dest={x=0,z=700},phase='DEPART',departY=185,effectiveCruiseY=185}
local s=H.pose({x=0,z=0,y=184.94,time=10,poseRevision=1,poseValid=true,vyWorld=0,speed=0})
H.scan(s,70)
local baselineSince,baselineMax,readyAt=nil,0,nil
local base=10
for _,row in ipairs(rows) do
 s.time=base+row[1];s.observedAt=s.time;H.refresh(s)
 s.liftReserve={quality=row[2],headroom=row[3],estimatedAt=base+row[4],validUntil=row[5] and base+row[5]}
 P.update(m,s,{ready=true,time=s.time},{collective=48,saturated=false},63,s.time)
 if row[2]=='OBSERVED' then baselineSince=baselineSince or s.time;baselineMax=math.max(baselineMax,s.time-baselineSince)
 else baselineSince=nil;assert(not m.reserveReady and not m.reserveAvailable,'no motion permission on retained') end
 if m.reserveReady then readyAt=readyAt or row[1] end
end
assert(baselineMax<C.liftReserveDwell and readyAt and m.reserveReady)
s.time=s.time+.1;s.observedAt=s.time;H.refresh(s);s.liftReserve={quality='UNKNOWN',estimatedAt=s.time}
P.update(m,s,{ready=true,time=s.time},{collective=48,saturated=false},63,s.time)
assert(not m.reserveReady and m.reserveSeconds==0,'unqualified evidence still resets dwell')
print(('Recorded reserve slice: old longest %.2f s, new ready at %.2f s, %d navigation samples'):format(baselineMax,readyAt,#rows))
