-- Direct flight authority must be persisted before the private draft is published.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local F=require('domination_flight_manager');local X=require('domination_blackbox')
local E=require('domination_flight_events')
local Audio=assert(loadfile('audio/domination_audio_events.lua'))()
local C=require('domination_config');C.fixedRadarLayout=false
local disk=dofile('tests/mock_blackbox_fs.lua')
local pose={x=0,y=100,z=0,heading=0,time=1}
local target={x=20,z=30,clearance=1,heading=90,label='Direct'}
local f=F.new()
local draft=assert(f:prepareDirect(target,pose,'direct'))
assert(not f:contract().movementAuthorized and f:view().phase=='STANDBY')
assert(draft.dest and draft.phase=='DEPART' and draft.departureMode=='direct' and draft.recordingStarted==false)
assert(#E.audioLedger(draft)==0)
local data=X.snapshot(draft,true,false,nil,1)
assert(data.authorized and data.recordingPending and data.departureMode=='direct')
assert(X.save(data))
local _,restored,why=X.load();assert(restored and not why and restored.departureMode=='direct')
assert(#E.audioLedger(restored)==0)
local boot=F.new(restored);assert(boot.bootResume and not boot:contract().movementAuthorized)
assert(boot:resume(pose) and boot:contract().movementAuthorized)
assert(#E.audioLedger(boot:view())==0)
assert(f:commitDirect(draft,f.generation) and f:contract().movementAuthorized)
assert(not f:prepareDirect(target,pose,'replacement'))
local g=F.new();local pending=assert(g:prepareDirect(target,pose,'superseded'));local gen=g.generation
g:requestHold();assert(not g:commitDirect(pending,gen) and not g:contract().movementAuthorized)
local a=Audio.new();Audio.sync(a,{phase='STANDBY'})
E.emit(draft,'departure')
local st={phase='DEPART',flightId='direct',announcements=E.audioLedger(draft),announcementsEnabled=true}
Audio.sync(a,st);local job=Audio.pop(a);assert(job and job.name=='departure' and not Audio.pop(a))
Audio.sync(a,st);assert(not Audio.pop(a))
local w=F.new();assert(w:plan(target,pose,'wait'));assert(not w:contract().movementAuthorized and E.audioLedger(w:view())[1]=='before_departure')
assert(w:clearance({planId='wait',planRevision=1},pose));assert(w:contract().movementAuthorized)
local bad=X.snapshot(w:view(),true,false,nil,1);bad.departureMode='invalid';assert(not X.save(bad))
print('PASS: direct departure private draft, checkpoint/restart, HOLD generation, audio projection and legacy clearance')
