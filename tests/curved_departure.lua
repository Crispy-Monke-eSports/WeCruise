-- Shared path geometry: departure joins the route, not the docking heading.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math')
local M=require('domination_mission');local V=require('domination_vertical');local Path=require('domination_approach_path')
local H=dofile('tests/fixtures/fixed_flight.lua')
for _,heading in ipairs({90,180,-90}) do
 local s=H.pose({x=0,z=0,y=130,time=10,heading=heading,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.5,vxWorld=0,vzWorld=0,speed=0,dt=.1})
 H.scan(s,70);s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7}
 local m=M.new();assert(M.start(m,{x=0,z=700,heading=90,clearance=10},s));m.departY=185
 local function step(dt,quality)
  s.time=s.time+dt;H.refresh(s);s.liftReserve={quality=quality or 'OBSERVED',estimatedAt=s.time,validUntil=s.time+1,headroom=7}
  return M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
 end
 local first=step(0);assert(m.departCurve and first.brakeOnly and not first.travel,'geometry before motion')
 local goal=step(C.approachEntryDwell+.05)
 assert(goal.departureCurve and goal.curvedApproach and goal.travel and goal.climbTransit and not goal.radarHold,'planned exit climbs and moves '..tostring(m.departCurveStatus))
 assert(goal.y==185 and goal.descentLimit==0 and goal.speedLimit<=C.approachDescentSpeed)
 assert(math.abs(A.angle(m.departCurve.endHeading,0))<.01 and m.departCurve.endZ<700)
 s.speed=1.94;s.motionBounds={speed=2.61,fore=2.61,up=.5}
 assert(not V.protect(s,goal).radarHold,'soft climb cap overshoot alone does not demand emergency')
 s.speed=0;s.motionBounds=nil
 s.radar.groups.up.ready=false;assert(V.protect(s,goal).radarHold,'roof evidence required')
 s.y=185;s.vyWorld=0
 local level=step(.1)
 assert(level.departureCurve and level.curvedApproach and not level.climbTransit and level.speedLimit>C.approachDescentSpeed,'level exit releases climb cap')
 s.y=190;s.vyWorld=.03
 local overshoot=step(.1)
 assert(overshoot.travel and overshoot.y==185 and not overshoot.climbTransit and overshoot.descentLimit>0,'overshoot returns to fixed cruise altitude without resetting climb cap')
 -- Once level and tracking, a transient loss of brake prediction or
 -- an incomplete lateral scan must not reset the departure curve.
 s.y=185;s.vyWorld=0;s.brakeUnavailable=true;s.braking={main=0,side=0,quality='UNAVAILABLE'};s.radar.groups.port.ready=false
 local running=step(.1,'UNKNOWN');assert(running.travel and running.departureCurve and not running.emergencyBrake and not running.radarHold,'level departure keeps rolling on unknown estimate')
 s.brakeUnavailable=nil;s.braking=nil;H.refresh(s)
 -- Reset to a climbing state for the independent loss/recovery test.
 s.y=130;s.vyWorld=.5
 goal=step(.1,'UNKNOWN');assert(not goal.travel and m.departCurve and goal.y>=s.y,'retain geometry but revoke translation')
 s.y=185;s.vyWorld=0;step(12.1,'UNKNOWN');assert(m.departCurveComplete and not m.departCurve and m.departCurveStatus=='FALLBACK_REALIGN','bounded fallback at settled height')
 M.hold(m,s);assert(not m.departCurve and not m.departCurveStarted and not m.departCurvePausedAt)
end
-- Explicit handoff with the real sampler's final straight, not an
-- artificial heading jump. Position and heading must join the onward leg.
local s=H.pose({x=0,z=0,y=130,time=10,heading=90,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.5,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,70);s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7}
local m=M.new();assert(M.start(m,{x=0,z=700,heading=90,clearance=10},s));m.departY=185
M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(m.departCurve)
local routeId=m.routeV2.id;local legRevision=m.routeV2.legRevision
local plan=m.departCurve;plan.progress=plan.turnEnd+10;local q=Path.sample(plan,plan.progress)
s.x,s.z,s.heading,s.y,s.vyWorld,s.speed=q.x,q.z,q.heading,185,0,1.5
s.time=s.time+1;H.refresh(s);s.liftReserve.estimatedAt=s.time
local joined=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(m.phase=='CRUISE' and not m.departCurve and joined.travel and joined.fullCruise and m.routeV2.id==routeId and m.routeV2.legRevision==legRevision,'exit hands off to cruise without changing route identity')
print('PASS: early curved departure, both turn signs, opposite heading, roof, unknown reserve, level cap, handoff and HOLD')

-- Derived, synthetic reproduction of the parked V2 takeoff: very low
-- positive down clearance and a close side reading, with clear roof.
-- The exact private recording/world is not required by this test.
local s=H.pose({x=0,z=0,y=89.2,time=20,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.2,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(s,s.y+require('domination_geometry').lowest(s)-.15)
s.radar.groups.starboard.distance=3.27;s.radar.readings.starboard_2.kind='terrain'
s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=7}
local mission=M.new();assert(M.start(mission,{x=500,z=500,heading=270,clearance=10},s));mission.departY=185
local g=M.step(mission,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(mission.phase=='DEPART' and mission.departCurve and mission.departCurve.progress<.01)
assert(g.departureVertical and g.brakeOnly and g.rotationBlocked and not g.travel and not g.emergencyBrake)
assert(g.y==185 and g.climbLimit>0 and g.descentLimit==0 and g.safetyResult.action=='DEPARTURE_VERTICAL_ONLY')
-- Repeat at the actuator safety boundary. No permission is invented.
local safe=V.protect(s,g);assert(not safe.emergencyBrake and safe.y==185 and not safe.travel)
-- Once clearance genuinely exists, the same planned leg can track.
local original=mission.departCurve;s.y=130;s.time=s.time+.1;H.scan(s,70);s.physics.time=s.time;s.liftReserve.estimatedAt=s.time
M.step(mission,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
s.time=s.time+C.approachEntryDwell+.05;H.refresh(s);s.liftReserve.estimatedAt=s.time
g=M.step(mission,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(g.travel and g.departureCurve and not g.radarHold and mission.departCurve==original,'verified corridor releases original departure')
print('PASS: parked low-clearance takeoff progresses vertically before executing existing curve')

-- High collective in the recorded vertical climb consumed the propulsion
-- reserve. Limit ascent while a verified curved departure waits for it.
local q=H.pose({x=0,z=0,y=135,time=50,heading=90,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.7,vxWorld=0,vzWorld=0,speed=0,dt=.1})
H.scan(q,70);q.liftReserve={quality='OBSERVED',estimatedAt=q.time,headroom=.2}
local route=M.new();assert(M.start(route,{x=0,z=700,heading=0,clearance=10},q));route.departY=185
local constrained=M.step(route,q,{ready=true,time=q.time},{collective=C.liftReserveCollective,saturated=false},q.time)
assert(route.departCurve and route.departCurveStatus=='WAIT_LIFT_RESERVE' and constrained.climbLimit<=.65 and constrained.climbLimit>0,'allocate climb more gently instead of consuming all reserve')
