package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local F=require('domination_flight_manager')
local f=F.new();local p={x=0,y=100,z=0,heading=0,time=1}
assert(f:contract().missionPhase=='STANDBY' and not f:contract().movementAuthorized)
assert(f:plan({x=20,z=30,clearance=1},p,'flight-1'))
assert(f:contract().missionPhase=='PLANNED' and not f:contract().movementAuthorized)
local copy=f:snapshot();copy.pending.x=999;assert(f:view().pending.x==20)
assert(not f:clearance({planId='flight-1',planRevision=2},p))
assert(not f:clearance({planId='flight-1'},p))
assert(f:clearance({planId='flight-1',planRevision=1},p))
assert(f:contract().movementAuthorized and f:contract().missionPhase=='DEPARTURE')
assert(f:view().recordingStarted==false,'accepted plan is not recording start')
local X=require('domination_blackbox');local pending=X.snapshot(f:view(),true,false,nil,1)
assert(pending.recordingPending and not pending.recordingStarted)
assert(f:markRecordingStarted() and not f:markRecordingStarted(),'recording start is one-shot')
local begun=X.snapshot(f:view(),true,false,nil,1)
assert(begun.recordingStarted and not begun.recordingPending and X.key(begun)~=X.key(pending),'start authorization persisted independently')
local gen=f.generation;local goal={x=1,y=2,z=3}
assert(f:publishIntent(goal,gen,1,7));goal.x=999
local intent=f:intent(1.1);assert(intent.goal.x==1 and intent.sensorRevision==7);intent.goal.x=100
assert(f:intent(1.1).goal.x==1 and not f:intent(9))
local restored=F.new((f:snapshot()));assert(restored.bootResume and not restored.awaitingResume and not restored:contract().movementAuthorized)
assert(restored:resume(p) and restored:contract().movementAuthorized)
local held=F.new({phase='HOLD'});assert(not held.bootResume and not held:contract().movementAuthorized)
f:hold(p,'hold',true);assert(not f:contract().movementAuthorized and not f:intent(1.1))
assert(not f:publishIntent(goal,gen,1,7))
assert(f:fault(p,'fault') and f.faultLatched);f:hold(p,'hold',false);assert(f.faultLatched)
print('PASS: Flight Manager authority, snapshot isolation, revision, intent expiry and generation fencing')
