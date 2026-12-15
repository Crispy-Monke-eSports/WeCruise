-- Actual mission/geometry/radar policy, mock raycasts against an axis-aligned mountain.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math');local R=require('domination_radar');local D=require('domination_avoidance');local M=require('domination_mission');local V=require('domination_vertical');local X=require('domination_blackbox')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local s={x=0,y=185,z=0,heading=0,tilt=0,vyWorld=0,speed=0,yawRate=0,time=1,pressure=1,q={w=1,x=0,y=0,z=0},unitScale=true,pivot={20481039.5,119,20485128.5},physics={mass=C.referenceMass,time=1,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}}
-- Radar acquisition and pose use the same simulated clock.
os.clock=function() return s.time end
local dirs={down={0,-1,0},fore={0,0,1},aft={0,0,-1},port={1,0,0},starboard={-1,0,0},up={0,1,0}}
local mountain={xmin=-65,xmax=65,zmin=175,zmax=320};local missing,ship,forced
local function contact(n)
 local g=n:match('^(%a+)_');local p=R.layout[n];local d=dirs[g]
 if missing==n then error('offline') end
 if g=='down' then return {kind='terrain',distance=s.y-18-70+p[2]-.01} end
 if forced and forced[g] then return {kind='terrain',distance=forced[g]} end
 if g=='fore' and ship then return {kind='ship',distance=100} end
 if not mountain or g=='up' then return end
 local x,y,z=R.worldPoint(s,p[1]+.5+d[1]*.51,p[2]+.5+d[2]*.51,p[3]+.5+d[3]*.51)
 local dx,_,dz=A.rot(s.q,d[1],d[2],d[3]);local lo,hi=0,256
 local function clip(o,v,a,b) if math.abs(v)<1e-8 then return o>=a and o<=b end;local l,h=(a-o)/v,(b-o)/v;if l>h then l,h=h,l end;lo,hi=math.max(lo,l),math.min(hi,h);return lo<=hi end
 if clip(x,dx,mountain.xmin,mountain.xmax) and clip(z,dz,mountain.zmin,mountain.zmax) and lo<=hi then return {kind='terrain',distance=lo} end
end
peripheral={getType=function()return 'radar' end,wrap=function(n)return {getContact=function()return contact(n:sub(12)) end,getRange=function()return 256 end}end}
local function tick(dt,x,z,h,v)
 s.time=s.time+dt;s.physics.time=s.time;s.x=x or s.x;s.z=z or s.z;s.heading=h or s.heading;s.speed=v or 0;s.vxWorld=s.speed*math.sin(math.rad(s.heading));s.vzWorld=s.speed*math.cos(math.rad(s.heading))
 s.q={w=math.cos(math.rad(s.heading)/2),x=0,y=math.sin(math.rad(s.heading)/2),z=0};s.radar=R.sample(s)
end
local function new()
 local m=M.new();assert(M.plan(m,{x=0,z=4000,clearance=1},s,'detour'));assert(M.clearance(m,'detour',s));m.phase='CRUISE';m.aligned=true;return m
end
local gas={ready=true,full=false};local diag={collective=48,saturated=false}
local function step(m)return M.step(m,s,gas,diag) end
local function stage(m,n)check(m.avoid and m.avoid.stage==n,'expected '..n..', got '..tostring(m.avoid and m.avoid.stage or m.avoidReason))end
local function reset()s.x=0;s.z=0;s.heading=0;missing=nil;ship=nil;forced=nil;mountain={xmin=-65,xmax=65,zmin=175,zmax=320};tick(1,0,0,0,0)end
reset();local m=new();tick(1,0,0,0,12);local g=step(m);stage(m,'BRAKE');check(g.brakeOnly and g.rotationBlocked,'brake before turn');check(m.dest.z==4000 and m.flightId=='detour','authorized destination retained')
-- Braking model is mocked: move 35 blocks while stopping, leaving measured turning room.
tick(1,0,35,0,0);step(m);tick(2);step(m);stage(m,'TURN_OUT');check(m.avoid.side==1,'deterministic port choice on tie')
tick(1);g=step(m);check(g.alignTurn and g.brakeOnly and not g.travel,'no translation on turn')
tick(1,0,35,90,0);step(m);tick(2);step(m);stage(m,'BYPASS');tick(1);g=step(m);check(g.travel and g.avoidance and g.speedLimit<=C.avoidSpeed,'detour speed cap survives guard')
-- Simulated progress along side; actual radar raycasts are recalculated at each pose.
local target=m.avoid.waypoint;tick(60,target.x,target.z,90,0);step(m);stage(m,'SETTLE');tick(1);step(m);tick(2);step(m);stage(m,'TURN_BACK')
local h=m.avoid.heading;tick(1,s.x,s.z,h,0);step(m);tick(2);step(m);stage(m,'REJOIN');tick(1);g=step(m);check(g.travel and g.avoidance and g.speedLimit<=2,'rejoin is slow forward travel')
target=m.avoid.waypoint;tick(60,target.x,target.z,h,0);step(m);stage(m,'SETTLE');tick(1);step(m);tick(2);g=step(m);check(not m.avoid and not m.avoidBlocked and m.dest.z==4000,'returns to original mission after progress');check(not g.avoidance,'ordinary navigation resumed');check(#m.announcements==2,'no intermediate arrival announcements')
-- Missing sensor and stale snapshot must brake, not start or advance a detour.
reset();m=new();mountain=nil;missing='port_1';tick(1,0,0,0,6);g=step(m);check(not m.avoid and g.travel and not g.radarHold,'missing radar alone does not stop transport')
missing=nil;mountain={xmin=-65,xmax=65,zmin=175,zmax=320};tick(1,0,0,0,12);step(m);stage(m,'BRAKE');missing='fore_0';tick(1,0,0,0,0);g=step(m);check(g.brakeOnly and not g.alignTurn,'incomplete scan pauses active detour')
missing=nil;tick(1);s.time=s.time+2;s.physics.time=s.time;g=step(m);check(g.brakeOnly and not g.alignTurn,'stale scan pauses active detour')
-- An interrupted turn needs a new stationary dwell; the maneuver timer
-- excludes missing observations.
reset();m=new();tick(1,0,0,0,12);step(m);tick(1,0,35,0,0);step(m);tick(2);step(m);stage(m,'TURN_OUT')
missing='up_1';tick(1);g=step(m);check(g.brakeOnly and g.rotationBlocked,'upper beam lost during turn')
missing=nil;tick(1,0,35,0,1);g=step(m);check(not g.alignTurn,'cannot resume turn while drifting')
tick(1);g=step(m);check(not g.alignTurn,'first stationary scan does not authorize turn')
tick(C.avoidSettle);g=step(m);check(not g.alignTurn,'reacquisition completes in hold')
tick(1);g=step(m);check(g.alignTurn and not g.travel,'resume turn only after reacquisition')
missing='up_0';tick(1);step(m);tick(C.avoidTurnTimeout+1);g=step(m);check(m.avoid and not m.avoidBlocked and g.rotationBlocked and not g.emergencyBrake,'missing observations do not exhaust turn deadline')
-- A moving ship is never a terrain detour target.
reset();m=new();ship=true;tick(1,0,0,0,12);g=step(m);check(not m.avoid and g.radarHold,'ship contact holds instead of detour')
-- Narrow gorge: no turn, latch until captain re-plans. Persist without old waypoints.
reset();m=new();tick(1,0,0,0,12);step(m);forced={port=25,starboard=25};tick(1,0,0,0,0);step(m);tick(2);g=step(m);check(m.avoidBlocked and g.brakeOnly and m.dest.z==4000,'unsafe turn latched')
local disk=dofile('tests/mock_blackbox_fs.lua');check(X.save(X.snapshot(m,true,false,nil,s.time)),'persist avoidance failure');local _,restored=X.load();check(restored.avoidBlocked and restored.avoidAttempts==1 and not restored.avoid,'failure and budget restored, no stale waypoint');M.resume(restored,s);tick(1);g=step(restored);check(g.brakeOnly and g.rotationBlocked,'reboot cannot clear failed detour')
M.hold(restored,s);check(not restored.avoidBlocked and not restored.avoidAttempts and not restored.dest,'captain hold clears route and latch')
-- Aft coverage is required before starting and while turning.
reset();m=new();mountain=nil;missing='aft_0';tick(1,0,0,0,6);g=step(m);check(not m.avoid and g.travel and not g.radarHold,'missing aft beam does not stop normal transport')
reset();m=new();tick(1,0,0,0,12);step(m);forced={aft=35};tick(1,0,0,0,0);step(m);tick(2);g=step(m);check(m.avoidBlocked and g.rotationBlocked,'aft obstacle prevents turning')
-- Budget exhaustion on repeated blocked rejoin, and deadline bound.
reset();m=new();m.avoidAttempts=C.avoidMaxAttempts;tick(1,0,0,0,12);g=step(m);check(m.avoidBlocked and g.brakeOnly,'no unbounded repeat')
reset();m=new();tick(1,0,0,0,12);step(m);tick(C.avoidTimeout+1);g=step(m);check(m.avoidBlocked and g.brakeOnly,'deadline bounded')
-- Clear scans retain the stopping margin, not a speculative detour margin.
-- As soon as actual terrain is observed the turning reserve is restored.
reset();mountain=nil;tick(1);m=new();g=step(m);local _,_,radius=R.envelope(s);local f=s.radar.groups.fore.distance
local function limit(gap,margin)return math.sqrt((C.brakeAccel*C.brakeDelay)^2+2*C.brakeAccel*math.max(0,gap-margin))-C.brakeAccel*C.brakeDelay end
check(g.speedLimit>100 and not g.radarSpeedLimit,'no-return is not an artificial speed cap')
mountain={xmin=-65,xmax=65,zmin=230,zmax=320};tick(1);g=step(m)
check(g.radarSpeedLimit and g.speedLimit<=limit(s.radar.groups.fore.distance,5)+.0001,'observed terrain limits forward speed')
check(M.validate({x=29999984,z=0,clearance=1})~=nil,'no new world border protection')
print('PASS: '..count..' obstacle avoidance assertions.')

-- Ordinary cruise must initiate a detour while there is still enough
-- turning clearance, not wait for collision counterthrust.
reset();m=new();tick(1,0,0,0,5)
local ordinary={x=0,z=4000,y=s.y,heading=0,travel=true,fullCruise=true,radarAdvisory=true}
local guarded=V.protect(s,ordinary)
check(not guarded.emergencyBrake,'terrain ahead still outside emergency stopping corridor')
g=D.step(m,s,ordinary);check(m.avoid and g.brakeOnly and not m.avoidBlocked,'observed mountain initiates planned detour early')
-- Fast safety loop hands observed terrain to the same manager without
-- revoking the captain's original movement authority or destination.
local F=require('domination_flight_manager')
reset();m=new();local manager=F.new(m);manager.bootResume=false
local generation=manager.generation
local contact={kind='terrain',source='OBSERVED_CONTACT',axis='fore',reason='CONFIRMED_CONTACT_FORE'}
check(manager:terrainContact(s,contact),'fast contact hands off to detour')
check(manager:contract().movementAuthorized and manager.generation==generation and not manager.faultLatched and manager:view().dest.z==4000,'contact retains route authority')
check(manager:terrainContact(s,contact) and manager:view().avoidAttempts==1,'repeated contact does not restart maneuver')
check(not manager:terrainContact(s,{kind='ship',source='OBSERVED_CONTACT'}),'ship contact not treated as terrain')
missing='port_1';tick(1);local waiting,fault=manager:step(s,gas,diag,s.time)
check(waiting and not fault and not manager.faultLatched and manager:view().avoidAttempts==1,'partial scan pauses detour, not mission')
missing=nil;tick(1);manager:step(s,gas,diag,s.time)
tick(C.avoidSettle+1);manager:step(s,gas,diag,s.time)
check(manager:contract().movementAuthorized and not manager.faultLatched,'reacquisition retains original flight')
