package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local disk=dofile('tests/mock_blackbox_fs.lua')
local M=require('domination_mission');local X=require('domination_blackbox');local C=require('domination_config');C.fixedRadarLayout=false;C.cruiseY=226
local n=0;local function check(v,msg)assert(v,msg);n=n+1 end
local s={x=10,y=70,z=20,heading=0,time=1,tilt=0,vyWorld=0,yawRate=0,speed=0,radar={ready=true,kind='terrain',clearance=3,surfaceRefY=67,measured=3}}
local d={x=200,z=5000,clearance=4,heading='north',label='Test'}
local m=M.new();check(X.save(X.snapshot(m,true,false,nil,1)),'standby saved')
local raw,loaded,err=X.load();check(loaded and loaded.phase=='STANDBY' and not err,'standby roundtrip')
check(M.plan(m,d,s,'flight'),'plan');local pending=X.snapshot(m,true,false,nil,1);check(X.save(pending),'pending saved');raw,loaded=X.load();check(loaded.pending.z==5000 and not loaded.dest,'pending cannot acquire authorization')
check(M.clearance(m,'flight',s),'clear');local x=X.snapshot(m,true,false,nil,1);check(X.save(x),'departure saved');raw,loaded=X.load();check(loaded.dest and loaded.phase=='DEPART','authorized route loaded')
local wrong=X.snapshot(m,true,false,nil,1);wrong.authorized=false;check(not X.save(wrong),'unauthorized active checkpoint rejected');raw,loaded,err=X.load();check(err and not loaded,'failed write invalidates prior state')
disk.files={};check(X.save(x),'restore valid checkpoint for tests');disk.files['/blackbox.txt']='{ invalid';raw,loaded,err=X.load();check(err and not loaded,'corruption cannot start flight')
disk.files={};check(X.save(x),'valid again');disk.failWrite=true;check(not X.save(x),'full disk error');disk.failWrite=false;raw,loaded,err=X.load();check(err and not loaded,'old checkpoint quarantined if marker cannot be created')
disk.files={};check(X.save(x),'valid again after repair');local key=X.key(x);x.elapsed=999;x.message='new status';x.updatedUtc=123456;check(X.key(x)==key,'time/message alone do not trigger writes');x.phase='SENSOR_RECOVERY';check(X.key(x)~=key,'phase transition detected')
-- Relocation from previous arrival must climb even if radar gives >6 clearance,
-- and must not add departure or arrival events; heading-only relocation too.
m.phase='ARRIVED';m.arrivalY=71;m.arrivedAt=200;m.announcements={'before_departure','departure','descent','arrival'}
check(X.save(X.snapshot(m,true,false,nil,200)),'arrival saved')
raw,loaded=X.load();check(loaded.savedArrived and loaded.arrivalHeading==180 and loaded.dest.clearance==4,'arrival pose and command preserved')
s.x=200;s.z=5000;s.heading=0;s.y=80;s.radar.clearance=13;M.resume(loaded,s);check(loaded.phase=='DEPART' and loaded.returning,'wrong heading at low altitude forces new climb')
local g=M.step(loaded,s,{ready=true});check(g.heading==0 and g.x==s.x and g.z==s.z and #loaded.announcements==4,'silent climb uses present position and heading')
check(X.save(X.snapshot(loaded,true,false,nil,1)),'return checkpoint');raw,loaded=X.load();check(loaded.returning and loaded.savedArrived,'return intent survives another reboot')
print('PASS: '..n..' blackbox validation, durability and re-acquisition assertions.')
