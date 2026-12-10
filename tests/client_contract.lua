package.path='tests/?.lua;core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local B=require('domination_bus')
local E=require('domination_flight_events')
local M=require('domination_mission')
local m={phase='ARRIVED',flightId='flight',arrivedAt=8,announcements={}}
m.dest={x=1,z=2,label='A',clearance=3}
E.emit(m,'before_departure');E.emit(m,'before_departure')
E.emit(m,'arrival');E.emit(m,'custom_repeat',true);E.emit(m,'custom_repeat',true)
assert(#m.announcements==4)
local status=M.status(m,{x=1,z=2,heading=0,y=20,time=8,speed=0})
status.commandVersion=B.commandVersion
status.coreId=2;status.coreSession='s';status.statusSequence=1;status.orderRevision=0;status.sessionStartedUtc=1;status.statusUtc=1
assert(not status.passengerView and not status.audioView and not status.clientStatusVersion)
assert(status.phase=='ARRIVED' and status.destination.clearance==3 and status.announcements[2]=='arrival')
assert(status.announcements[3]=='custom_repeat' and status.announcements[4]=='custom_repeat')
local audio=assert(loadfile('audio/domination_audio_events.lua'))()
local a=audio.new();audio.sync(a,{phase='STANDBY'});audio.sync(a,status)
assert(audio.pop(a).name=='before_departure' and audio.pop(a).name=='arrival')
assert(audio.pop(a).name=='custom_repeat' and audio.pop(a).name=='custom_repeat' and not audio.pop(a))
audio.sync(a,status);assert(not audio.pop(a))
local s=B.statusTracker()
assert(not s:accept({phase='CRUISE'},2));assert(s:accept(status,2));assert(not s:accept(status,2))
status.statusSequence=2;assert(s:accept(status,2));status.coreSession='new';status.sessionStartedUtc=2;status.statusUtc=2;status.statusSequence=1;assert(s:accept(status,2))
status.coreSession='s';status.sessionStartedUtc=1;status.statusUtc=3;status.statusSequence=99;assert(not s:accept(status,2))
assert(not s:accept({phase='ARRIVED'},2),'legacy cannot replace modern')
-- Additive read-only payload: quality/freshness are Core-owned, not
-- fabricated estimates in Bridge or changes to the status revision.
local Engine=require('domination_engine')
local Trace=require('domination_replay_context')
local P={time=100,poseRevision=8,radarRevision=4,liftReserve={quality='ESTIMATED',estimatedAt=100,headroom=14.75}}
local D={generation=21,revision=6,permissions={translate=true},goal={}}
local diag={collective=44,allocation={priority='yaw-then-drive'}}
local health={stressCaps={}};local context={phase='CRUISE'}
local function observe(ok,stale,h)
 Engine.health=h or {time=100,stressCaps={}}
 Engine.controlObservation=Trace.actuation(P,D,Engine.health,diag,ok,stale,Engine.health.time)
 Engine.diag=diag
end
observe(true,false)
local moment=Engine.performanceStatus(100.2,21,P,context)
assert(moment.reason=='NONE' and moment.collectiveRPM==44 and moment.liftHeadroom==14.75 and moment.liftQuality=='ESTIMATED' and moment.controlAge==.2)
assert(not moment.caps and not moment.overloadRecoverable)
assert(Engine.performanceStatus(102,21,P,context).reason=='STALE')
assert(not Engine.performanceStatus(100.2,22,P,context).collectiveRPM,'old command generation withheld')
assert(Engine.performanceStatus(100.2,21,P,{holdPending=true}).reason=='HOLD')
assert(Engine.performanceStatus(100.2,21,P,{phase='FAULT',faultLatched=true}).reason=='FAULT')
assert(Engine.performanceStatus(100.2,21,P,{reserveReady=false,reserveReason='DWELL'}).reason=='LIFT')
assert(Engine.performanceStatus(100.2,21,P,{recovering=true}).reason=='STALE')
observe(true,false,{time=100,transientOverstress=true,stressCaps={main=96,side=48},kineticReserve={room=0,complete=false}})
moment=Engine.performanceStatus(100.2,21,P,context)
assert(moment.reason=='STRESS' and moment.caps.main==96 and moment.overloadRecoverable)
assert(moment.kineticRoom==0 and moment.kineticPartial,'measured zero reserve is not unknown')
assert(not Engine.performanceStatus(104,21,P,context).kineticRoom,'old network observation is not live')
assert(Engine.controlObservation.limits.stress and Engine.controlObservation.priority=='yaw-then-drive')
D.goal.radarHold=true;observe(true,false)
assert(Engine.performanceStatus(100.2,21,P,context).reason=='RADAR')
diag.testOverride={M1=-256};observe(true,true)
assert(Engine.controlObservation.result=='SUPERSEDED' and Engine.controlObservation.priority=='TEST_OVERRIDE' and Engine.controlObservation.generation==21)
assert(not Engine.performanceStatus(100.2,21,P,context).collectiveRPM)
observe(false,false)
assert(Engine.controlObservation.result=='WRITE_FAILED' and Engine.controlObservation.decisionRevision==6)
P.liftReserve.estimatedAt=20
assert(not Engine.performanceStatus(100.2,21,P,context).liftHeadroom,'old reserve estimate is unknown')
print('PASS: canonical mission status, append-only sound occurrences and stale-session protection')
