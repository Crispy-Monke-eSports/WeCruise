package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local disk=dofile('tests/mock_blackbox_fs.lua')
local M=require('domination_mission');local X=require('domination_blackbox');local C=require('domination_config');C.cruiseY=226
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0;local function check(v,msg)assert(v,msg);n=n+1 end
local s={x=10,y=70,z=20,heading=0,time=1,tilt=0,vyWorld=0,yawRate=0,speed=0,radar={ready=true,kind='terrain',clearance=3,surfaceRefY=67,measured=3}}
H.pose(s);H.scan(s,67)
local d={x=200,z=5000,clearance=4,heading='north',label='Test'}
local m=M.new();check(X.save(X.snapshot(m,true,false,nil,1)),'standby saved')
local raw,loaded,err=X.load();check(loaded and loaded.phase=='STANDBY' and not err,'standby roundtrip')
check(M.plan(m,d,s,'flight'),'plan');local pending=X.snapshot(m,true,false,nil,1);check(X.save(pending),'pending saved');raw,loaded=X.load();check(loaded.pending.z==5000 and not loaded.dest,'pending cannot acquire authorization')
check(M.clearance(m,'flight',s),'clear');local x=X.snapshot(m,true,false,nil,1);check(X.save(x),'departure saved');raw,loaded=X.load();check(loaded.dest and loaded.phase=='DEPART','authorized route loaded')
local wrong=X.snapshot(m,true,false,nil,1);wrong.authorized=false;check(not X.save(wrong),'unauthorized active checkpoint rejected');raw,loaded,err=X.load();check(err and not loaded,'failed write invalidates prior state')
disk.files={};check(X.save(x),'restore valid checkpoint for tests');disk.files['/data/blackbox.txt']='{ invalid';raw,loaded,err=X.load();check(err and not loaded,'corruption cannot start flight')
disk.files={};check(X.save(x),'valid again');disk.failWrite=true;check(not X.save(x),'full disk error');disk.failWrite=false;raw,loaded,err=X.load();check(err and not loaded,'old checkpoint quarantined if marker cannot be created')
disk.files={};check(X.save(x),'valid again after repair');local key=X.key(x);x.elapsed=999;x.message='new status';x.updatedUtc=123456;check(X.key(x)==key,'time/message alone do not trigger writes');x.phase='SENSOR_RECOVERY';check(X.key(x)~=key,'phase transition detected')
-- A buffered transit approach is persisted as a target, never as descent authority.
m.phase='ALT_HOLD';m.approachTransitY=math.min(150,m.effectiveCruiseY or C.cruiseY)
local approach=X.snapshot(m,true,false,nil,1)
check(X.save(approach),'approach target checkpoint saved')
raw,loaded=X.load()
check(loaded.approachTransitY==m.approachTransitY and not loaded.arrivalAligned,'checkpoint retains buffered target without landing permission')
-- Actual terminal terrain correction, 2026-12-13 at 518.10 s.
m.effectiveCruiseY=168.38594260835816;m.approachTransitY=175.47663095486453
local raised=X.snapshot(m,true,false,nil,518.10)
check(X.save(raised),'terminal climb above nominal cruise is a valid checkpoint')
raw,loaded,err=X.load();check(not err and loaded.dest and math.abs(loaded.approachTransitY-m.approachTransitY)<1e-8 and math.abs(loaded.effectiveCruiseY-m.effectiveCruiseY)<1e-8 and not loaded.arrivalAligned,'higher terminal target roundtrips without descent permission')
local F=require('domination_flight_manager');local manager=F.new(loaded);manager.bootResume=false;check(manager:fault(s,'test'),'fault saves raised approach')
check(X.save(X.snapshot(manager:view(),true,false,manager.faultReason,518.10)),'interrupted raised approach is durable')
raw,loaded,err=X.load();check(not err and math.abs(loaded.suspended.approachTransitY-m.approachTransitY)<1e-8,'interrupted target remains recoverable')
raised.approachTransitY=C.guardY+1;check(not X.restore(raised),'global altitude guard still enforced')
raised.approachTransitY=0/0;check(not X.restore(raised),'nonfinite target remains invalid')
m.approachTransitY=nil
-- Relocation from previous arrival must climb even if radar gives >6 clearance,
-- and must not add departure or arrival events; heading-only relocation too.
m.phase='ARRIVED';m.arrivalY=71;m.arrivedAt=200;m.announcements={'before_departure','departure','descent','arrival'}
check(X.save(X.snapshot(m,true,false,nil,200)),'arrival saved')
raw,loaded=X.load();check(loaded.savedArrived and loaded.arrivalHeading==180 and loaded.dest.clearance==4,'arrival pose and command preserved')
s.x=200;s.z=5000;s.heading=0;s.y=80;s.radar.clearance=13;M.resume(loaded,s);check(loaded.phase=='ARRIVED' and not loaded.returning,'parked route stays historical after restart')
H.scan(s,67);local g=H.step(M,loaded,s,{ready=true});check(g.heading==0 and g.x==s.x and g.z==s.z and g.descentLimit==0 and #loaded.announcements==4,'silent parked hold does not authorize descent at wrong heading')
check(X.save(X.snapshot(loaded,true,false,nil,1)),'return checkpoint');raw,loaded=X.load();check(loaded.savedArrived and #loaded.announcements==4,'parked identity survives another reboot')
-- Real schema-1 shape: fields added during migration can be absent.
local legacy=X.snapshot(m,true,false,nil,200);legacy.schema=1;legacy.planRevision=nil;legacy.originalTarget=nil;legacy.recorderFlightId=nil;legacy.recordingStarted=nil;legacy.recordingPending=nil
disk.files={['/data/blackbox.txt']=textutils.serialize(legacy)}
raw,loaded,err=X.load()
check(raw.schema==1 and loaded.dest and loaded.planRevision==1 and loaded.originalTarget.x==loaded.dest.x and not err,'legacy authorized arrival migrates in memory')
local upgraded=X.snapshot(loaded,true,false,nil,200)
check(upgraded.schema==2 and upgraded.recorderFlightId=='flight' and X.key(raw)~=X.key(upgraded),'new schema forces durable write')
check(X.save(upgraded),'schema 2 committed');raw,loaded=X.load()
check(raw.schema==2 and loaded.savedArrived and #loaded.announcements==4,'schema upgrade preserves completion and audio ledger')
-- A pending plan never receives recorder ownership or movement authority.
local p=M.new();assert(M.plan(p,d,s,'pending'));local pending2=X.snapshot(p,false,false,nil,1);pending2.schema=1;pending2.originalTarget=nil;pending2.authorized=nil;pending2.planRevision=nil
disk.files={['/data/blackbox.txt']=textutils.serialize(pending2)};raw,loaded=X.load()
check(loaded.pending and not loaded.dest and loaded.originalTarget.x==d.x,'legacy pending migrates without authorization')
check(not X.snapshot(loaded,false,false,nil,1).recorderFlightId,'pending recorder remains unassigned')
local invalid=X.snapshot(loaded,false,false,nil,1);invalid.recorderFlightId='pending'
check(not X.save(invalid),'pending cannot own an active recorder')
disk.files={};local mismatch=upgraded;mismatch.recorderFlightId='different-flight';check(not X.save(mismatch),'recorder identity mismatch rejected')
disk.files={};upgraded.recorderFlightId='flight';upgraded.schema=999;disk.files['/data/blackbox.txt']=textutils.serialize(upgraded);raw,loaded,err=X.load()
check(err and err:find('Unsupported checkpoint schema',1,true) and not loaded,'future schema does not restore authority')
upgraded.schema=2;disk.files={['/data/blackbox.txt']=textutils.serialize(upgraded),['/data/blackbox.txt.pending']='interrupted'}
raw,loaded,err=X.load();check(err and not loaded,'interrupted schema transaction remains fail closed')
-- Future sound keys share the checkpoint representation and may repeat at
-- different ordinals. Invalid names cannot select other files at playback.
disk.files={}
local repeated=X.snapshot(m,true,false,nil,200)
repeated.announcements={'before_departure','departure','custom_call','custom_call','arrival'}
check(X.save(repeated),'custom repeated occurrences accepted')
raw,loaded=X.load()
check(loaded and loaded.savedArrived and table.concat(loaded.announcements,',')==table.concat(repeated.announcements,','),'checkpoint preserves occurrence order')
repeated.announcements[3]='../music'
check(not X.save(repeated),'invalid sound path rejected')
repeated.announcements[3]=nil
check(not X.save(repeated),'non-contiguous ledger rejected')
-- CraftOS rejects aliases in a value graph; the checkpoint writer must
-- detach them without losing either completed result or route authority.
disk.files={}
local alias=X.snapshot(m,true,false,nil,200)
alias.originalTarget=alias.destination
check(not pcall(textutils.serialize,alias),'fixture reproduces CraftOS repeated-entry error')
check(X.save(alias),'shared checkpoint table serializes as independent values')
raw,loaded,err=X.load()
check(not err and loaded.dest and loaded.originalTarget.x==loaded.dest.x and raw.originalTarget~=raw.destination,'aliased route roundtrip preserves values and authority')
alias.destination.cycle=alias.destination
check(not X.save(alias),'cycle rejected instead of infinite recursion')
raw,loaded,err=X.load();check(err and not loaded,'failed cyclic save remains fail closed')
alias.destination.cycle=nil
print('PASS: '..n..' blackbox validation, schema migration, durability and re-acquisition assertions.')

-- Explicit acknowledgement repairs quarantined storage without restoring motion.
disk.files={};disk.dirs={}
local previous=X.snapshot(m,true,false,nil,200);assert(X.save(previous))
disk.files[X.path..'.invalid']=disk.files[X.path];disk.files[X.path]=nil
local _,_,problem=X.load();assert(problem)
local stopped=F.new(nil,problem)
local recovery=X.snapshot(stopped:view(),true,false,stopped.faultReason,201)
assert(X.repair(recovery,nil,true))
local _,recovered,err=X.load()
assert(not err and recovered.phase=='FAULT' and not recovered.dest and recovered.suspended and recovered.suspended.destination.x==m.dest.x)
assert(disk.files[X.path..'.recovery1/checkpoint.invalid'])
local manager=F.new(recovered,nil,'checkpoint repaired');assert(not manager:contract().movementAuthorized)
assert(manager:ackFault(s) and manager:view().suspended and not manager:contract().movementAuthorized)
assert(X.save(X.snapshot(manager:view(),true,false,nil,202)))
-- Ambiguous interrupted transactions never grant or recreate authority.
disk.files={};disk.dirs={}
disk.files[X.path]=textutils.serialize(previous);disk.files[X.path..'.pending']='incomplete'
local bare=X.snapshot(F.new(nil,'interrupted'):view(),true,false,'Blackbox unreadable: interrupted',203)
assert(X.repair(bare,nil,true) and not bare.suspended)
local _,safe= X.load();assert(safe.phase=='FAULT' and not safe.dest)
disk.failWrite=true;assert(not X.repair(bare,nil,false));disk.failWrite=false
print('PASS: explicit checkpoint repair archives damaged data, never auto resumes, retries storage failures')
