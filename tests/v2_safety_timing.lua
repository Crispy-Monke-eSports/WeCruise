-- Static stand-off is independently restricted, never new permission.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local H=dofile('tests/fixtures/fixed_flight.lua')
local V=require('domination_vertical');local R=require('domination_radar')
local s=H.pose({x=0,z=0,y=185,heading=0,time=10,speed=0,vyWorld=0,vxWorld=0,vzWorld=0})
H.scan(s,70)
s.radar.groups.starboard.distance=3.26722
s.radar.readings.starboard_2.kind='terrain'
local goal={x=s.x,z=s.z,y=s.y,heading=s.heading}
local safe=V.protect(s,goal)
assert(safe.radarHold and safe.brakeOnly and safe.rotationBlocked and not safe.emergencyBrake
 and safe.safetyResult.action=='STATIONARY_STANDOFF','stationary known positive clearance is restricted, not counterthrust')
s.vxWorld=-.2;s.speed=.2
safe=V.protect(s,goal)
assert(safe.emergencyBrake and safe.radarHold,'outward motion is not a stationary restriction')
s.vxWorld=0;s.speed=0;s.radar.readings.starboard_2.kind='ship'
assert(V.protect(s,goal).emergencyBrake,'moving object is not static evidence')
s.radar.readings.starboard_2.kind='terrain';s.radar.groups.up.ready=false
assert(V.protect(s,goal).emergencyBrake,'unknown roof remains restrictive')
H.scan(s,70)
s.braking={main=0,side=0,quality='UNAVAILABLE'};s.brakeUnavailable=true
safe=V.protect(s,goal)
assert(safe.radarHold and not safe.emergencyBrake and safe.safetyResult.action=='STATIONARY_RESOURCE_HOLD')
s.speed=.2;s.vzWorld=.2
assert(V.protect(s,goal).emergencyBrake,'moving vessel with unknown braking authority remains emergency restricted')
s.braking=nil;s.brakeUnavailable=nil
H.scan(s,70);s.speed=4;s.vzWorld=4
local readings={}
for n,row in pairs(s.radar.readings) do readings[n]={kind=row.kind,raw=row.raw,range=row.range,contactStarted=10.10,contactFinished=10.15} end
local before=R.clearances(s).fore;s.radar=R.project(s,readings)
local after=R.clearances(s).fore
assert(math.abs(before-after-.6)<1e-6,'beam read skew contributes to conservative cache-age margin')
assert(math.abs(s.radar.groups.fore.cacheAgeBound-.65)<1e-6)
print('PASS: stationary stand-off, outward motion, unknown/dynamic evidence and radar cache age')

-- A low-clearance departure is not a relaxation of travel or actual
-- collision guards. Use the same signed evidence for the live recheck.
local s=H.pose({x=0,z=0,y=89.2,heading=0,time=20,speed=0,vyWorld=.2,vxWorld=0,vzWorld=0})
local low=require('domination_geometry').lowest(s)
H.scan(s,s.y+low-.15)
s.radar.groups.starboard.distance=3.27;s.radar.readings.starboard_2.kind='terrain'
local goal={x=s.x,z=s.z,y=185,heading=s.heading,departureVertical=true,brakeOnly=true,rotationBlocked=true,climbLimit=.6,descentLimit=0}
local safe=V.protect(s,goal)
assert(safe.safetyResult.action=='DEPARTURE_VERTICAL_ONLY' and not safe.emergencyBrake and safe.y==185)
assert(safe.radarHold and not safe.travel and safe.rotationBlocked and safe.descentLimit==0)
s.vyWorld=-.2;assert(V.protect(s,goal).emergencyBrake,'actual descent toward low ground is not permitted')
s.vyWorld=.2;s.radar.groups.down.distance=-.1
assert(V.protect(s,goal).emergencyBrake,'nonpositive clearance is not a takeoff allowance')
s.radar.groups.down.distance=.15;s.radar.groups.up.ready=false
assert(V.protect(s,goal).emergencyBrake and V.protect(s,goal).climbLimit==0,'unknown roof forbids ascent')
s.radar.groups.up.ready=true;s.radar.readings.starboard_2.kind='ship'
assert(V.protect(s,goal).emergencyBrake,'dynamic contact cannot use the static exception')
s.radar.readings.starboard_2.kind='terrain';s.speed=.2;s.vxWorld=-.2
assert(V.protect(s,goal).emergencyBrake,'outward lateral motion remains restricted')
s.speed=0;s.vxWorld=0;goal.travel=true;goal.brakeOnly=false
assert(V.protect(s,goal).emergencyBrake,'no translation through the departure restriction')
print('PASS: vertical departure does not override actual collision or unknown evidence')
