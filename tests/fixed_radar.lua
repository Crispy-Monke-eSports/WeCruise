package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local R=require('domination_radar');local V=require('domination_vertical');local A=require('domination_math')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local function near(a,b)return math.abs(a-b)<.0001 end
local contacts,missing={},{};local n=0
for name,p in pairs(R.layout) do n=n+1;if name:match('^down') then contacts[name]={kind='terrain',distance=20+p[2]-.01} end end
peripheral={getType=function(name) return not missing[name] and 'radar' or nil end,wrap=function(name)return {getContact=function()return contacts[name:sub(12)]end,getRange=function()return 256 end}end}
local s={x=0,y=100,z=0,pivot={20481039.5,119,20485128.5},unitScale=true,pressure=1,physics={time=1,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}},q={w=1,x=0,y=0,z=0},tilt=0,heading=0,time=1,vyWorld=0,speed=0,yawRate=0}
check(n==19,'19 fixed sensors');check(near(R.lowest(s),-18),'level lower hull');check(near(V.floorY(s),82),'sea floor')
local r=R.sample(s);s.radar=r;check(r.ready and r.kind=='terrain' and near(r.clearance,20),'height-corrected clearance');check(r.groups.down.count==6 and r.groups.aft.count==1 and r.groups.fore.count==4 and r.groups.port.count==3 and r.groups.starboard.count==3 and r.groups.up.count==2,'counts')
contacts.down_0.distance=50;r=R.sample(s);check(near(r.clearance,20),'hole under center not used')
contacts.down_1.distance=12-.01;r=R.sample(s);check(near(r.clearance,1),'raised mount correction')
contacts.down_1.distance=31-.01;missing.ship_radar_down_3=true;s.radar=R.sample(s);check(not s.radar.ready,'missing down sensor');local g={x=0,z=1000,y=80,heading=0,travel=true,fullCruise=true};local safe=V.protect(s,g);check(safe.radarHold and safe.descentLimit==0,'brake and no descent')
missing.ship_radar_down_3=nil;contacts.fore_1={kind='ship',distance=30};s.radar=R.sample(s);s.speed=7;safe=V.protect(s,g);check(safe.brakeOnly and not safe.fullCruise,'ship contact brakes')
contacts.fore_1=nil;contacts.up_1={kind='terrain',distance=2};s.radar=R.sample(s);g.y=120;safe=V.protect(s,g);check(safe.climbLimit==0 and safe.radarClimbBlocked,'up blocked');check(V.goal(s,g)==0,'fast vertical guard')
-- A missing upper beam must stop translation AND yaw in the fast guard.
contacts.up_1=nil;s.speed=0;missing.ship_radar_up_1=true;s.radar=R.sample(s)
safe=V.protect(s,g);check(safe.radarHold and safe.brakeOnly and safe.rotationBlocked and not safe.travel,'missing up radar brakes travel')
local turn={x=s.x,z=s.z,y=s.y,heading=90,alignTurn=true,brakeOnly=true,avoidance=true}
safe=V.protect(s,turn);check(safe.radarHold and safe.rotationBlocked and not safe.alignTurn,'missing up radar blocks turn')
missing.ship_radar_up_1=nil;contacts.up_1={kind='terrain',distance=2};s.radar=R.sample(s)
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked,'overhead obstacle blocks travel')
-- A cached no-return is not permission after the pose has moved toward the ceiling.
contacts.up_1.distance=10;s.radar=R.sample(s);s.y=s.y+8
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked,'vertical drift consumes up clearance')
s.y=s.y-8;contacts.up_1=nil;s.radar=R.sample(s);s.unitScale=false
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked and safe.radarDescentBlocked,'invalid current geometry invalidates cached scan')
s.unitScale=true;s.radar=R.sample(s)
-- Updated save: the former down_6 is aft_0, facing -Z at the same mount.
check(R.layout.down_6==nil and R.layout.aft_0[1]==0 and R.layout.aft_0[2]==7 and R.layout.aft_0[3]==-33,'updated mount and name')
contacts.aft_0={kind='terrain',distance=30};s.radar=R.sample(s)
check(near(s.radar.groups.aft.distance,14.01),'aft gap corrected to rear hull face')
check(near(s.radar.clearance,20),'aft hit does not affect ground clearance')
check(near(s.radar.hits.aft_0.z,-63.51),'aft hit transformed along negative Z')
safe=V.protect(s,turn);check(safe.radarHold and safe.rotationBlocked,'aft obstacle blocks yaw')
s.vzWorld=-3;s.speed=3;safe=V.protect(s,g);check(safe.radarHold and safe.brakeOnly and not safe.travel,'rearward braking envelope')
s.vzWorld=0;s.speed=0;contacts.aft_0=nil;missing.ship_radar_aft_0=true;s.radar=R.sample(s)
check(s.radar.ready and not s.radar.groups.aft.ready,'aft outage independent of downward group')
safe=V.protect(s,g);check(safe.radarHold and safe.rotationBlocked and not safe.travel,'aft outage inhibits horizontal motion')
missing.ship_radar_aft_0=nil;s.radar=R.sample(s);s.time=3;safe=V.protect(s,g);check(safe.radarHold and safe.climbLimit==0 and safe.descentLimit==0,'stale snapshot blocks motion')
s.pivot[2]=121;check(near(V.floorY(s),84),'moving COM');s.q={w=math.cos(math.rad(3)),x=math.sin(math.rad(3)),y=0,z=0};check(V.floorY(s)>84,'tilt hull envelope');s.unitScale=false;check(not R.sample(s).ready,'unverified geometry')
print('PASS: '..count..' fixed-build radar assertions.')
