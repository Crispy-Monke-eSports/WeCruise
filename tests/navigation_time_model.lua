package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_guidance');local M=require('domination_mission')
local P=require('domination_performance');local R=require('domination_radar');local V=require('domination_vertical')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,z=0,y=C.cruiseY,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pressure=.65,dt=.1}
local function scan(y) H.pose(s);H.scan(s,y or 70) end
scan()
local ahead={x=0,z=6,heading=0,clearance=1}
local behind={x=0,z=-6,heading=0,clearance=1}
local diagonal={x=4,z=3,heading=0,clearance=1}
assert(P.routeSeconds(s,behind,0,'reverse')<P.routeSeconds(s,behind,0,'forward'))
assert(P.routeSeconds(s,ahead,0,'forward')<P.routeSeconds(s,ahead,0,'local'))
assert(P.routeSeconds(s,diagonal,0,'local')>0)
assert(math.abs(P.stopSpeed(P.stopDistance(2,.4,3),.4,3)-2)<1e-8)
-- A transient overspeed does not erase the rest of a long leg.
s.vzWorld=10;s.speed=10
assert(P.routeSeconds(s,{x=0,z=5000,clearance=1},0,'forward')>500)
s.vzWorld=0;s.speed=0
-- Corrupt yaw inertia cannot turn the published estimate into NaN.
s.physics.inertia[2][2]=-1
assert(P.routeSeconds(s,behind,0,'forward')==P.routeSeconds(s,behind,0,'forward'))
scan()
local m=M.new();assert(M.start(m,behind,s))
m.phase='REALIGN';m.localManeuver=nil
local g=G.navigate(M,m,s,{ready=true})
assert(g.reverseCorrection and V.protect(s,g).reverseAuthorized)
s.vzWorld=-.2;s.speed=.2;s.radar.groups.aft.ready=false
g=G.navigate(M,m,s,{ready=true})
assert(g.brakeOnly and g.emergencyBrake and not g.reverseCorrection and m.routeMode==nil,'lost rear scan is a stop, never another reverse')
M.hold(m,s)
assert(not G.navigate(M,m,s).reverseCorrection and not m.routeMode)
s.vzWorld=0;s.speed=0;scan()
local sideGoal={x=4,z=3,y=185,heading=0,localManeuver=true,localTranslation=true}
g=V.protect(s,sideGoal)
assert(g.reverseAuthorized and g.forwardManeuverSpeed>0 and g.sideManeuverSpeed>0)
s.radar.groups.port.ready=false
g=V.protect(s,sideGoal)
assert(g.radarHold and not g.reverseAuthorized)
scan()
local tiltGoal={x=10,z=20,y=185,heading=26.5,alignTurn=true,overlapTurn=true,speedLimit=.22}
g=V.protect(s,tiltGoal)
assert(g.overlapTurn and not g.rotationBlocked)
s.vzWorld=-.15;s.speed=.15
g=V.protect(s,tiltGoal)
assert(g.radarHold and not g.overlapTurn)
s.vzWorld=0;s.speed=0;scan()
-- A fast safety tick must drop approach rotation when the predicted
-- stopped pose no longer fits, even if a slow navigation tick set it.
s.vzWorld=.31;s.speed=.31;scan()
local approach={x=0,z=.95,y=185,heading=15,alignTurn=true,brakeOnly=true,overlapBrake=true}
g=V.protect(s,approach)
assert(g.overlapBrake and g.brakeOnly and not g.arrivalAligned)
s.vzWorld=-.31
g=V.protect(s,approach)
assert(g.radarHold and not g.overlapBrake and not g.arrivalAligned)
s.vzWorld=0;s.speed=0;scan()
local route=M.new()
assert(M.plan(route,{x=0,z=90,heading=0,clearance=1},s,'f'))
assert(not M.status(route,s).etaSeconds)
assert(M.clearance(route,'f',s))
M.step(route,s,{ready=true},{collective=48,saturated=false},s.time)
assert(M.status(route,s).etaSeconds and M.status(route,s).etaSeconds>0,'planned motion has a time estimate at zero speed')
local eta=M.status(route,s).etaSeconds
s.time=s.time+2
assert(not M.status(route,s).etaSeconds,'stale ETA cannot survive absent new navigation')
scan()
M.resume(route,s)
assert(not M.status(route,s).etaSeconds)
M.step(route,s,{ready=true},{collective=48,saturated=false},s.time)
assert(M.status(route,s).etaSeconds and math.abs(M.status(route,s).etaSeconds-eta)<1e-6,'deterministic recalculation after resume')
M.hold(route,s)
assert(not M.status(route,s).etaSeconds,'hold invalidates any cached estimate')
-- B19: do not advertise a normal cruise ETA during a paused maneuver.
local model={dest={x=0,z=339,heading=0,clearance=10},phase='ALT_HOLD',arrivalHeading=0}
local level={y=s.y,travel=true}
local unrestricted=assert(P.remaining(model,s,level,100))
level.speedLimit=2
assert(P.remaining(model,s,level,100)>unrestricted,'live transit cap increases ETA')
level.speedLimit=nil
assert(P.remaining(model,s,level,100)==unrestricted,'settled transit removes cap from ETA')
model.approachCurvePause=s.time
assert(not P.remaining(model,s,level,100),'paused approach has unknown ETA')
model.approachCurvePause=nil;level.realignEscapeStatus='waiting'
assert(not P.remaining(model,s,level,100),'blocked realignment has unknown ETA')
level.realignEscapeStatus=nil;level.speedLimit=0
assert(not P.remaining(model,s,level,100),'no forward authority means unknown ETA')
model.phase='DEPART';model.departBlocker='LIFT_RESERVE';model.departSettled=s.time-3
level.speedLimit=nil;level.travel=nil
assert(not P.remaining(model,s,level,100),'stationary blocked departure has unknown ETA')
print('PASS: navigation time model, reverse/diagonal corridor, overlapping turn and ETA freshness')
