-- Standalone lifecycle/queue fault-injection test; mocked CC filesystem and codec.
package.path='core/?.lua;'..package.path
local now=0;os.clock=function()return now end;os.getComputerID=function()return 2 end
os.epoch=function()return 100000+math.floor(now*1000)end
local files,dirs={},{};local space=100000000;local reclaimed=false
local C=require('domination_config')
local function under(p,d)return p==d or p:sub(1,#d+1)==d..'/' end
fs={exists=function(p)return files[p]~=nil or dirs[p]~=nil end,
 makeDir=function(p)dirs[p]=true end,getFreeSpace=function()return space end,
 getSize=function(p)return assert(files[p],p):len() end,
 delete=function(p)if p=='/data/flight_recorder/previous' then reclaimed=true end;for k in pairs(files)do if under(k,p)then files[k]=nil end end;for k in pairs(dirs)do if under(k,p)then dirs[k]=nil end end end,
 move=function(a,b)
  assert(fs.exists(a) and not fs.exists(b),'move collision')
  local f,d={},{};for k,v in pairs(files)do if under(k,a)then f[b..k:sub(#a+1)]=v end end
  for k,v in pairs(dirs)do if under(k,a)then d[b..k:sub(#a+1)]=v end end
  fs.delete(a);for k,v in pairs(f)do files[k]=v end;for k,v in pairs(d)do dirs[k]=v end
 end,
 open=function(p,mode)
  if mode=='r'then if not files[p]then return nil end;return {readAll=function()return files[p]end,close=function()end}end
  if mode=='w'then files[p]='' else files[p]=files[p]or''end
  return {write=function(s)files[p]=files[p]..s end,writeLine=function(s)files[p]=files[p]..s..'\n'end,close=function()end}
 end}
-- A token codec preserves the Lua tables for assertions without requiring CC's JSON library.
local encoded={};local manifestPadding=0
local function rejectRepeated(v,seen)
 if type(v)~='table' then return end
 assert(not seen[v],'Cannot serialize table with repeated entries');seen[v]=true
 for _,child in pairs(v) do rejectRepeated(child,seen) end
end
textutils={serializeJSON=function(v)
 rejectRepeated(v,{})
 local key='token'..(#encoded+1);encoded[#encoded+1]=v
 return key..(v.streams and string.rep(' ',manifestPadding) or '')
end,unserializeJSON=function(s)return encoded[tonumber(s:match('^token(%d+)%s*$'))]end}
local path='/data/flight_recorder/latest/'
local function manifest()return textutils.unserializeJSON(assert(files[path..'manifest.json']))end
local commitA,commitB=string.rep('a',40),string.rep('b',40)
wecruise_program_commit=commitA
local R=require('domination_recorder')
R.tick();assert(R.status().status=='IDLE')
R.begin('one',{x=1},{gain=2},{},false)
local sample={x=3};R.record('pose',sample);sample.x=99
R.tick();assert(manifest().flightId=='one');assert(R.status().status=='ACTIVE')
local token=files[path..'pose.jsonl']:match('token%d+')
assert(textutils.unserializeJSON(token).data.x==3,'detached sample')
for i=1,600 do R.record('pose',{x=i})end
R.event('critical',{});R.tick();assert(R.status().status=='DEGRADED')
assert(R.status().dropped.pose>0 and files[path..'events.jsonl'],'bounded queue with events')
R.finish('HOLD');now=12;R.tick();R.tick();R.tick();assert(manifest().completed,'drains before finalizing')
assert(manifest().flightId=='one')
now=13;wecruise_program_commit=commitB;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=2},{},true);R.tick()
assert(#manifest().segments==2 and manifest().flightId=='one','same-flight continuation')
local function restartEvent(session)
 local found
 for k in files[path..'events.jsonl']:gmatch('token%d+') do
  local row=textutils.unserializeJSON(k)
  if row.sessionId==session and row.data.event=='core.restart' then assert(not found,'duplicate restart event');found=row end
 end
 return assert(found,'missing restart event')
end
local m=manifest();local seg=m.segments[2]
assert(m.segments[1].metadata.configuration=='configuration.json' and m.segments[1].metadata.hardware=='hardware.json')
assert(seg.metadata.configuration=='configuration-'..seg.sessionId..'.json' and seg.metadata.hardware=='hardware-'..seg.sessionId..'.json')
assert(fs.exists(path..seg.metadata.configuration) and fs.exists(path..seg.metadata.hardware) and fs.exists(path..seg.metadata.schema),'metadata follows exact session')
assert(m.gitCommit==commitB and m.segments[1].gitCommit==commitA and seg.gitCommit==commitB)
assert(seg.restart.previousGitCommit==commitA and seg.restart.newGitCommit==commitB and seg.restart.commitChanged==true)
assert(seg.restart.previousSessionId==m.segments[1].sessionId and seg.restart.newSessionId==seg.sessionId)
local restart=restartEvent(seg.sessionId)
assert(restart.sequence==1 and restart.data.details.previousGitCommit==commitA and restart.data.details.newGitCommit==commitB and restart.data.details.bootUtc==113000)
now=13.1;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=2},{},true);R.tick()
seg=manifest().segments[3];assert(seg.restart.commitChanged==false and seg.restart.previousGitCommit==commitB and seg.restart.newGitCommit==commitB)
assert(restartEvent(seg.sessionId).data.details.commitChanged==false)
assert(seg.metadata.configuration==m.segments[2].metadata.configuration and seg.metadata.hardware==m.segments[2].metadata.hardware and seg.metadata.schema==m.segments[2].metadata.schema,'identical metadata in the same commit is shared')
assert(not fs.exists(path..'configuration-'..seg.sessionId..'.json'),'identical metadata was not written again')
now=13.15;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=3},{},true);R.tick()
local changedMetadata=manifest().segments[4].metadata
assert(changedMetadata.configuration~=seg.metadata.configuration and changedMetadata.hardware==seg.metadata.hardware and changedMetadata.schema==seg.metadata.schema,'only changed metadata gets a new file')
now=13.2;wecruise_program_commit=nil;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=2},{},true);R.tick()
seg=manifest().segments[5];assert(seg.restart.previousGitCommit==commitB and seg.restart.newGitCommit=='unknown' and seg.restart.commitChanged==nil)
assert(restartEvent(seg.sessionId).data.details.newGitCommit=='unknown')
now=13.3;wecruise_program_commit=commitA;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=2},{},true);R.tick()
seg=manifest().segments[6];assert(seg.restart.previousGitCommit=='unknown' and seg.restart.newGitCommit==commitA and seg.restart.commitChanged==nil)
assert(restartEvent(seg.sessionId).data.details.previousGitCommit=='unknown')
now=14;R.begin('two',{x=5},{},{},false);R.tick()
assert(manifest().flightId=='two' and not files[path..'pose.jsonl'],'new flight replaces latest')
fs.getCapacity=function()return 2000000000 end
fs.getDrive=function()return 'hdd' end
space=C.recorderStorageReserve+C.recorderStartHeadroom;R.record('pose',{x=5});R.tick();assert(R.status().storagePaused and R.status().status=='DEGRADED','capacity pause isolated at staging reserve')
local storage=manifest().storage
assert(storage.initial.freeBytes==100000000 and storage.failure.freeBytes==space and storage.failure.capacityBytes==2000000000 and storage.failure.drive=='hdd')
assert(storage.failure.requiredBytes>0 and storage.failure.stage=='flush_reserve' and storage.failure.path=='/data/flight_recorder/latest')
assert(R.status().storage.failure.freeBytes==space,'storage failure observable over telemetry')
R.record('pose',{x=6});R.tick();assert(R.status().queued==2,'paused samples retained')
space=100000000;R.tick()
assert(not R.status().storagePaused and R.status().status=='ACTIVE' and manifest().written.pose==2 and manifest().storage.pauseCount==1,'automatic recovery without lost samples')
-- Simulate a transient low reading after events have been committed but before
-- the pose stream can append. The pending encoded batch must resume exactly once.
local calls=0
fs.getFreeSpace=function()calls=calls+1;return calls==3 and 0 or space end
R.event('before_pause',{});R.record('pose',{x=7});R.tick()
assert(R.status().storagePaused and R.status().queued==1 and manifest().written.events==2,'mid-batch pause retains only unwritten rows')
fs.getFreeSpace=function()return space end
R.record('pose',{x=8});R.tick();R.tick()
assert(not R.status().storagePaused and manifest().written.pose==4 and manifest().written.events==2,'no repeated writes after partial-batch recovery')
assert(not next(manifest().dropped),'transient false capacity readings drop no records')
-- External disk exhaustion and a staged metadata write failure must preserve
-- the prior recording byte for byte, including its readable manifest.
local oldManifest,oldPose=files[path..'manifest.json'],files[path..'pose.jsonl']
space=0;now=14.1;R.begin('full',{},{},{},false);R.tick()
assert(files[path..'manifest.json']==oldManifest and files[path..'pose.jsonl']==oldPose,'externally full disk preserves latest')
assert(R.status().status=='FAILED' and R.status().storage.failure.stage=='setup_reserve')
space=C.recorderStorageReserve+C.recorderStartHeadroom
local ordinaryOpen=fs.open
fs.open=function(p,mode)
 local handle=ordinaryOpen(p,mode)
 if p=='/data/flight_recorder/staging/manifest.json.tmp' and mode=='w' then
  handle.close=function()error('simulated close failure')end
 end
 return handle
end
now=14.2;R.begin('interrupted',{},{},{},false);R.tick()
assert(R.status().status=='FAILED' and files[path..'manifest.json']==oldManifest and files[path..'pose.jsonl']==oldPose,'failed close does not commit staging')
assert(not fs.exists('/data/flight_recorder/staging/manifest.json'))
fs.open=ordinaryOpen
local ordinaryMove=fs.move
fs.move=function(a,b)
 if a=='/data/flight_recorder/staging' then error('simulated move failure')end
 ordinaryMove(a,b)
end
now=14.3;R.begin('failed-move',{},{},{},false);R.tick()
assert(R.status().status=='FAILED' and files[path..'manifest.json']==oldManifest and files[path..'pose.jsonl']==oldPose,'failed promotion restores latest')
fs.move=ordinaryMove
-- At the recorder's own capture limit, a new flight still stages and reclaims
-- the prior recording. Simulate space release only after successful promotion.
local ordinaryDelete=fs.delete
fs.delete=function(p)
 if p=='/data/flight_recorder/previous' then
  assert(manifest().flightId=='three','old recording is not discarded until promotion')
  space=100000000
 end
 ordinaryDelete(p)
end
reclaimed=false;now=15
R.begin('three',{x=5},{},{radars={down_0={0,0,0}},radarDirections={down={0,-1,0}},radarRayOffset=.51},false)
local hit={y=70};local row={raw=1,range=256,started=15,finished=15,kind='terrain',mount={0,0,0},direction={0,-1,0},hit=hit,ray={localOrigin={.5,-.01,.5},localDirection={0,-1,0},worldOrigin={1,71,1},worldDirection={0,-1,0}}}
row.rangeStarted,row.rangeFinished,row.contactStarted,row.contactFinished=15,15,15,15
local group={distance=100,ready=true}
R.record('radar',{snapshot={hits={down_0=hit},readings={down_0=row},groups={fore=group},obstacles={fore=group},downReadings={down_0={raw=1,kind='terrain'}}}})
local goal={x=1,y=2,z=3};R.record('safety',{goal=goal,decision={goal=goal,requestedGoal=goal},replay={intent={goal=goal}}})
R.record('navigation',{mission={testFlight={results={1}},phase='CRUISE'},replay={before={testFlight={results={1}},phase='REALIGN'}}})
local allocation={version=1,motors={M1=-25,M2=-24,T1=8},requested={forward=30},achieved={forward=22},residual={forward=8}}
R.record('control',{time=15,requested={M1=-25,M2=-24,T1=0},
 diagnostics={allocation=allocation},actuation={generation=4,result='SUPERSEDED',limits={stress=true}}})
R.tick()
fs.delete=ordinaryDelete
assert(reclaimed and manifest().flightId=='three' and manifest().buildId and R.status().status=='ACTIVE','new flight reclaims full previous recording after staging')
local data=textutils.unserializeJSON(files[path..'radar.jsonl']:match('token%d+')).data.snapshot
assert(data.readings.down_0.raw==1 and data.hits.down_0.y==70 and data.readings.down_0.ray.worldOrigin[2]==71)
assert(not data.readings.down_0.mount and not data.readings.down_0.hit and not data.readings.down_0.ray.localOrigin and row.mount and row.hit,'compact detached duplicate geometry')
assert(data.obstaclesFromGroups and not data.obstacles and data.downReadingsFromRows and not data.downReadings)
assert(data.readings.down_0.sameAcquisitionTime and not data.readings.down_0.finished and data.readings.down_0.started==15)
local safety=textutils.unserializeJSON(files[path..'safety.jsonl']:match('token%d+')).data
assert(safety.goalFromDecision and not safety.goal and safety.decision.requestedGoalFromIntent and not safety.decision.requestedGoal)
local navrow=textutils.unserializeJSON(files[path..'navigation.jsonl']:match('token%d+')).data
assert(navrow.replay.beforeFromMission[1]=='testFlight' and not navrow.replay.before.testFlight and navrow.replay.before.phase=='REALIGN' and navrow.mission.testFlight.results[1]==1)
local control=textutils.unserializeJSON(files[path..'control.jsonl']:match('token%d+')).data
local aliased=control.diagnostics.allocation
assert(aliased.motorsFromRequested[1]=='M1' and aliased.motorsFromRequested[2]=='M2' and #aliased.motorsFromRequested==2)
assert(not aliased.motors.M1 and aliased.motors.T1==8 and allocation.motors.M1==-25,'collapse exact aliases only and do not mutate live tables')
assert(control.requested.T1==0 and aliased.residual.forward==8 and control.actuation.result=='SUPERSEDED' and control.actuation.limits.stress)
R.finish('ARRIVED');now=30;R.tick();assert(manifest().completed,'normal arrival tail closes')
local countBefore=manifest().written.events
local savedPose=manifest().written.pose or 0
local oldBytes=manifest().bytes
for j=1,100 do R.record('pose',{x=j});R.event('safety.arrival_revoked',{}) end
now=31;R.tick();assert(manifest().completed and manifest().bytes==oldBytes,'ordinary parked telemetry does not reopen')
assert(not R.cancelFinish('different-flight'),'unrelated correction cannot reopen old log')
R.cancelFinish('three',{distance=2,goalY=100});R.record('pose',{x=9});R.tick()
assert(not manifest().completed and manifest().flightId=='three' and manifest().written.events==countBefore+1 and manifest().written.pose==1,'late parked disturbance reopens same recording')
R.finish('ARRIVED');now=45;R.tick();assert(manifest().completed,'second stable tail closes')
local closedPose=manifest().written.pose;local closedAt=manifest().endedUtc
now=46;wecruise_program_commit=commitB;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('three',{x=5},{},{},true,true)
for j=1,100 do R.record('pose',{x=j}) end
R.tick();assert(manifest().completed and manifest().written.pose==closedPose and manifest().endedUtc==closedAt,'parked reboot records version but no flight telemetry')
seg=manifest().segments[#manifest().segments]
assert(seg.restart.previousGitCommit==commitA and seg.restart.newGitCommit==commitB and restartEvent(seg.sessionId),'parked reboot retains commit event')
R.cancelFinish('three',{distance=3});R.record('pose',{x=10});R.tick()
assert(not manifest().completed and manifest().flightId=='three' and manifest().written.pose==closedPose+1,'major correction after reboot resumes same recording')
R.finish('ARRIVED');now=60;R.tick()
-- A crash after the persisted start boundary but before staging a new
-- recording can replace the prior log when the new authorized route resumes.
now=61;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('four',{x=9},{},{},true,false,true);R.record('pose',{x=11});R.tick()
assert(manifest().flightId=='four' and manifest().written.pose==1,'durable new-start authority permits recovery of interrupted setup')
-- Burst of actuator diagnostics (42 burners plus motor-write corrections)
-- must not prevent a later lifecycle/command record being admitted.
now=62;R.begin('five',{x=10},{},{},false);R.tick()
for i=1,C.recorderCriticalQueue+3 do
 R.event('actuator.burner_superseded',{burner=i})
end
R.event('operator.command',{ok=true});R.event('flight.phase_changed',{to='ALIGN'})
R.record('motors',{motor='M1',requested=0,stale=true},true)
assert(R.status().dropped.events==3 and R.status().droppedEvents['actuator.burner_superseded']==3)
assert(R.status().dropped.motors==1,'actuator queue remains bounded')
for j=1,5 do R.tick() end
local m=manifest();local seen,seq={},0
for token in files[path..'events.jsonl']:gmatch('token%d+') do
 local row=textutils.unserializeJSON(token)
 assert(row.sequence>seq,'event order retained across queues');seq=row.sequence
 seen[row.data.event]=(seen[row.data.event] or 0)+1
end
assert(seen['operator.command']==1 and seen['flight.phase_changed']==1 and seen['actuator.burner_superseded']==C.recorderCriticalQueue)
assert(m.queuePeak.lifecycle>=2 and m.queuePeak.critical==C.recorderCriticalQueue and m.droppedEvents['actuator.burner_superseded']==3)
manifestPadding=2048;space=C.recorderStorageReserve+C.recorderStartHeadroom+1000
local oldIndex=files[path..'manifest.json']
R.finish('HOLD');now=80;R.tick()
assert(files[path..'manifest.json']==oldIndex and R.status().status~='COMPLETED','manifest growth preserves staging headroom and completion remains pending')
space=100000000;R.tick();assert(manifest().completed,'lifecycle queue drains and final manifest retries when there is room')
now=81;R.begin('revision-test',{x=1},{},{},false)
for i=1,35 do R.record('navigation',{mission={testFlight={results={1,2,3}},phase='ALIGN'},index=i}) end
R.record('navigation',{mission={testFlight={results={1,2,3}}}},true)
R.tick();R.tick()
local rows={};for token in files[path..'navigation.jsonl']:gmatch('token%d+') do rows[#rows+1]=textutils.unserializeJSON(token) end
assert(#rows==36 and rows[1].data.mission.testFlight and rows[2].revisionRefs['mission.testFlight']==rows[1].sequence)
assert(rows[2].data.mission.testFlight==nil and rows[33].data.mission.testFlight and rows[34].revisionRefs['mission.testFlight']==rows[33].sequence)
assert(rows[36].data.mission.testFlight and not rows[36].revisionRefs,'critical record must be independently decodable')
print('recorder lifecycle/queue/failure tests passed')

-- Tiny segments force the same writer path used on an expedition.
C.recorderSegmentBytes=1;C.recorderSegmentLimit=3
package.loaded.domination_recorder=nil;R=require('domination_recorder')
now=82;R.begin('ring',{x=1},{},{},false)
for i=1,12 do
 now=now+.25;R.record('pose',{x=i,y=185,z=0,speed=4})
 R.record('navigation',{mission={testFlight={results={1,2,3}}}})
 if i==3 then R.event('safety.fault',{reason='fixture'}) end
 R.tick()
end
local ring=manifest()
assert(#ring.detailSegments==3 and ring.evicted.pose==9 and ring.written.pose==3)
assert(ring.summary.poseSamples==12 and ring.summary.distance==11 and ring.summary.horizontalDistance==11 and ring.summary.verticalDistance==0 and ring.summary.distanceComponentsComplete and ring.summary.maxSpeed==4)
assert(ring.evictedSegments==9 and ring.evictedBytes>0)
assert(ring.summary.maxSpeedEvidence.peak.speed==4 and ring.summary.maxSpeedEvidence.detailSegment==0 and ring.summary.maxSpeedEvidence.after.speed==4,'peak evidence survives segment eviction')
assert(not fs.exists(path..'pose.jsonl'))
for _,seg in ipairs(ring.detailSegments) do
 local first=textutils.unserializeJSON(files[path..'navigation-detail-'..seg.index..'.jsonl']:match('token%d+'))
 assert(first.data.mission.testFlight and not first.revisionRefs,'segment starts with keyframe')
end
local fault=false
for token in files[path..'events.jsonl']:gmatch('token%d+') do if textutils.unserializeJSON(token).data.event=='safety.fault' then fault=true end end
assert(fault,'critical event remains available after detail eviction')
package.loaded.domination_recorder=nil;R=require('domination_recorder')
now=90;R.begin('ring',{x=1},{},{},true)
R.record('pose',{x=13,y=185,z=0,speed=3});R.tick()
ring=manifest();assert(#ring.detailSegments==3 and ring.summary.poseSamples==13 and ring.written.pose==3 and ring.evicted.pose==10)
now=now+.25;R.record('pose',{x=16,y=189,z=0,speed=3});R.tick()
ring=manifest();assert(ring.summary.horizontalDistance==14 and ring.summary.verticalDistance==4 and ring.summary.distance==16)
now=now+.25;R.record('pose',{x=16,y=189,z=0,speed=40.946746,linearSource='pose (native mismatch)',poseLinearX=40.946746,nativeLinearX=0,rawDt=.05,poseRevision=99});R.tick()
now=now+.25;R.record('pose',{x=16,y=189,z=0,speed=0,poseRevision=100});R.tick()
ring=manifest();local peak=ring.summary.maxSpeedEvidence
assert(peak.peak.poseRevision==99 and peak.peak.derivative.x==40.946746 and peak.peak.native.x==0 and peak.before.speed==3 and peak.after.speed==0)
assert(peak.peak.session==peak.after.session,'bounded provenance includes adjacent samples')
print('Rolling recorder: bounded detail retention, keyframes, fault event, resume, distance and speed provenance')

-- Manual capture is independent of every flight lifecycle event.
package.loaded.domination_recorder=nil;R=require('domination_recorder')
now=100;R.tick();assert(R.status().canStart)
assert(R.startManual({}, {}, {}, nil));assert(not R.startManual({}, {}, {}, nil))
R.record('pose',{x=0,y=185,z=0,speed=0});R.tick()
assert(manifest().manual and R.status().canStop)
local capture=manifest().flightId
now=101;R.record('pose',{x=1,y=185,z=0,speed=4});R.tick()
now=102;R.record('pose',{x=1,y=185,z=0,speed=0});R.tick()
assert(R.status().status=='ACTIVE','peak evidence must serialize without repeated tables')
R.finish('ARRIVED');R.finish('HOLD');R.finish('FAULT');assert(not R.cancelFinish(capture,{}))
now=120;R.tick();assert(R.status().canStop and not manifest().completed)
assert(R.stopManual());assert(R.status().status=='SAVING');assert(not R.startManual({}, {}, {}, nil))
R.record('pose',{x=999,y=185,z=0,speed=999});R.tick()
assert(manifest().completed and manifest().finishReason=='MANUAL_STOP' and manifest().summary.maxSpeed==4)
assert(R.status().canStart and not R.status().canStop)
assert(R.startManual({}, {}, {}, 'route'));R.tick();assert(manifest().flightId~=capture and manifest().missionId=='route')
local routeCapture=manifest().flightId;local originalSession=manifest().segments[1].sessionId
local beforeCommit=manifest().segments[1].gitCommit
now=121;wecruise_program_commit=commitB;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.configureManualRecovery({gain=7},{radars={}});assert(not R.status().canStart);R.tick()
assert(R.status().canStop and manifest().flightId==routeCapture and #manifest().segments==2)
local resumed=manifest().segments[2];assert(resumed.sessionId~=originalSession and resumed.restart.previousGitCommit==beforeCommit and resumed.restart.newGitCommit==commitB)
assert(restartEvent(resumed.sessionId).data.details.newGitCommit==commitB)
assert(resumed.metadata.configuration~='configuration.json')
now=122;R.record('pose',{x=4,y=185,z=0,speed=1});R.tick()
now=123;package.loaded.domination_recorder=nil;R=require('domination_recorder');R.configureManualRecovery({gain=7},{radars={}});R.tick()
assert(manifest().flightId==routeCapture and #manifest().segments==3 and manifest().segments[3].restart.commitChanged==false)
-- A captain's stop remains authoritative even if Core restarts before the writer drains.
assert(R.stopManual());assert(R.status().status=='SAVING')
now=124;package.loaded.domination_recorder=nil;R=require('domination_recorder');R.configureManualRecovery({},{});R.tick()
assert(R.status().status=='INTERRUPTED' and R.status().canStart and not R.status().canStop)
assert(manifest().flightId==routeCapture and #manifest().segments==3)
assert(R.startManual({}, {}, {}, nil));R.tick();assert(R.status().canStop and manifest().flightId~=routeCapture)
assert(R.stopManual());R.tick();assert(manifest().completed)
now=125;package.loaded.domination_recorder=nil;R=require('domination_recorder');R.configureManualRecovery({},{});R.tick()
assert(R.status().status=='COMPLETED' and R.status().canStart and not R.status().canStop)
print('Manual recorder lifecycle, durable stop, restart provenance and strict repeated-reference serialization passed')

-- A prolonged HOLD must not evict the available flight detail first.
C.recorderSegmentBytes=1;C.recorderSegmentLimit=3
package.loaded.domination_recorder=nil;R=require('domination_recorder');now=200
R.begin('flight-retention',{},{},{},false)
for i=1,8 do
 now=now+.25;R.event('flight.motion_sample',{phase=i<=2 and 'ALIGN' or 'HOLD'})
 R.record('pose',{x=i,y=185,z=0,speed=0});R.tick()
end
local retained=manifest();local activeCount=0
for _,seg in ipairs(retained.detailSegments) do if seg.flight then activeCount=activeCount+1 end end
assert(activeCount==2,'parked recording preserves flight segments')
