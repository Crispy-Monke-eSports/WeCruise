package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local B=require('domination_bus');local T=require('domination_telemetry');local E=require('domination_flight_events')
local m={flightId='flight',announcements={}}
E.emit(m,'flight.planned');E.emit(m,'flight.planned');E.emit(m,'flight.arrived')
assert(#m.announcements==2)
local body=T.attach({commandVersion=3,coreSession='s',statusSequence=1,commandSequence=0,sessionStartedUtc=1,
 phase='ARRIVED',flightId='flight',announcements=m.announcements,announcementsEnabled=true,audioSkipEvents={'before_departure'},destination={x=1,z=2,label='A',clearance=3},siteSearch={stage='COMPLETE',index=2,attempts=8,results={1}},motors={M1=-256},gasZones={FORE={volume=42,capacity=100,private=1}},safetyDecision={generation=10},faultReason='example'})
local passenger=B.clientView(body,'passenger');assert(passenger.phase=='ARRIVED' and passenger.destination.clearance==3 and passenger.siteSearch.index==2 and passenger.gasZones.FORE.volume==42 and passenger.motors.M1==-256)
assert(not passenger.safetyDecision and not passenger.faultReason and not passenger.siteSearch.results and not passenger.gasZones.FORE.private and not passenger.announcements)
local audio=B.clientView(body,'audio');assert(#audio.domainEvents==2 and audio.domainEvents[1].type=='flight.planned' and audio.domainEvents[2].id=='flight:flight.arrived' and not audio.destination and not audio.motors)
local s=B.statusTracker();assert(s:accept({phase='CRUISE'}));assert(s:accept(body));assert(not s:accept(body))
body.statusSequence=2;assert(s:accept(body));body.coreSession='new';body.sessionStartedUtc=2;body.statusSequence=1;assert(s:accept(body))
body.coreSession='s';body.sessionStartedUtc=1;body.statusSequence=99;assert(not s:accept(body))
assert(not s:accept({phase='ARRIVED'}),'legacy cannot replace modern')
assert(not B.clientView({clientStatusVersion=999},'audio'))
print('PASS: semantic milestone ledger, restricted role views and stale-session protection')
