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
print('PASS: canonical mission status, append-only sound occurrences and stale-session protection')
