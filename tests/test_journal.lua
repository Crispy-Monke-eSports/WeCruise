package.path='./core/?.lua;'..package.path
local mock=dofile('tests/mock_blackbox_fs.lua')
local J=require('domination_test_journal')
local dir='/data/test_results'
local move=fs.move
fs.list=function(path)
 local names={}
 for name in pairs(mock.files) do
  if name:sub(1,#path+1)==path..'/' then names[#names+1]=name:sub(#path+2) end
 end
 return names
end
local free=1000000
fs.getFreeSpace=function() return free end
fs.getSize=function(p) return #mock.files[p] end
local codec={serializeJSON=textutils.serialize,unserializeJSON=textutils.unserialize}
local source={sessionId='boot-1',gitCommit=string.rep('a',40),utc=300,recorderSession='rec-1'}
local m={flightId='test-flight',testFlight={version=3,stage='SIDE_PORT',faultResults={}}}
local s={x=432,y=183,z=63,heading=135,speed=0,vyWorld=0,tilt=0}
local a=J.new(fs,codec)
a:observe(m,s,source)
local pair={peak=0.25}
local r={name='SIDE_PORT',startDown=35,initial=pair,ending=pair}
r.self=r
m.testFlight.faultResults[1]=r
a:observe(m,s,source)
a:observe(m,s,source)
assert(a:status().pending==1)
local first=dir..'/000001.json'
-- Failure before rename: the candidate cannot look like committed evidence.
fs.move=function() error('before rename') end
a:tick(0)
assert(not mock.files[first] and a:status().pending==1 and a:status().error)
-- Failure after rename: rescan and deduplicate, never append it a second time.
fs.move=function(from,to) move(from,to);error('after rename') end
a:tick(5)
assert(mock.files[first] and a:status().pending==1)
fs.move=move
a:tick(10)
assert(a:status().stored==1 and a:status().pending==0 and not a:status().error)
local row=codec.unserializeJSON(mock.files[first])
assert(row.result.self==nil and row.result.initial.peak==row.result.ending.peak)
assert(row.lowAltitude and row.start.x==432 and row.gitCommit==source.gitCommit)
assert(row.recorder.sessionId=='rec-1' and row.outcome=='completed')

local b=J.new(fs,codec)
b:prime(m)
b:observe(m,s,source)
assert(b:status().pending==0)
-- An older result isn't attributed to a different build after restart.
m.testFlight.stage='FULL_LIFT'
local resumed={sessionId='boot-2',gitCommit=string.rep('b',40),utc=400}
b:observe(m,s,resumed)
b:interrupt(m,s,resumed,'HOLD')
b:interrupt(m,s,resumed,'HOLD')
free=1;b:tick(0)
assert(b:status().error and not mock.files[dir..'/000002.json'])
free=1000000;b:tick(5)
local second=codec.unserializeJSON(mock.files[dir..'/000002.json'])
assert(second.outcome=='interrupted' and second.result.reason=='HOLD' and second.gitCommit==resumed.gitCommit)

-- The same test name with a new variant/clearance is a separate result.
m={flightId='clearance-2',testFlight={version=4,stage='SIDE_PORT',faultResults={{name='SIDE_PORT',startDown=70}}}}
b:observe(m,s,resumed);b:tick(6)
local third=codec.unserializeJSON(mock.files[dir..'/000003.json'])
assert(third.id~=row.id and third.testVersion==4 and not third.lowAltitude)
-- An unknown schema is preserved, rather than silently reinterpreted.
local fourth=dir..'/000004.json'
mock.files[fourth]=codec.serializeJSON({schema=9,id='future'})
local c=J.new(fs,codec)
c:interrupt(m,s,resumed,'FAULT');c:tick(0)
assert(c:status().error:find('schema') and mock.files[fourth] and not mock.files[dir..'/000005.json'])
assert(not mock.files['/data/blackbox.txt'])
print('test journal: deduplication, disk reserve, interruptions, provenance and atomic writes verified')
-- Lose the entire queue between checkpoint commit and the first writer tick.
mock.files={};local writer=J.new(fs,codec)
m={flightId='checkpoint-window',testFlight={version=3,stage='SIDE_PORT',faultResults={}}}
writer:capture(m,s,source)
m.testFlight.faultResults[1]={name='SIDE_PORT',startDown=80,seconds=20}
writer:capture(m,s,source)
assert(m.testFlight.journalRevision==1 and m.testFlight.faultResults[1].journalEvidence.gitCommit==source.gitCommit)
assert(not mock.files[first] and writer:status().pending==1)
local restored=codec.unserializeJSON(codec.serializeJSON(m))
local afterCrash=J.new(fs,codec)
afterCrash:prime(restored)
afterCrash:capture(restored,s,resumed)
afterCrash:tick(0)
local savedRow=codec.unserializeJSON(mock.files[first])
assert(savedRow.gitCommit==source.gitCommit and savedRow.sessionId==source.sessionId)
assert(savedRow.id==m.testFlight.faultResults[1].journalEvidence.id and savedRow.outcome=='completed')
local twice=J.new(fs,codec);twice:prime(restored);twice:tick(0)
assert(not mock.files[dir..'/000002.json'] and twice:status().pending==0,'already durable summary must not duplicate')
-- Select remaining trials only from durable, comparable evidence on this build.
mock.files={};local inventory=J.new(fs,codec)
m={flightId='test-campaign',testFlight={version=3,stage='ROLL_PORT',campaign='free-air-followup',faultResults={
 {name='ROLL_PORT',startDown=80,seconds=20,startRadar=true,startSaturated=false},
 {name='ROLL_STARBOARD',startDown=10,seconds=20,startRadar=true,startSaturated=false},
 {name='FULL_LIFT',startDown=80,seconds=20,startRadar=true,startSaturated=false,interrupted=true},
}}}
inventory:capture(m,s,source)
assert(not inventory:completed(3,source.gitCommit).ROLL_PORT,'RAM queue alone cannot skip a trial')
for i=1,3 do inventory:tick(i) end
local done=inventory:completed(3,source.gitCommit)
assert(done.ROLL_PORT and not done.ROLL_STARBOARD and not done.FULL_LIFT)
assert(not inventory:completed(4,source.gitCommit).ROLL_PORT and not inventory:completed(3,resumed.gitCommit).ROLL_PORT)
local T=require('domination_test_flight')
local plan=T.remainingPlan(done)
s.time=1
local selected=T.new(s,true,plan)
assert(plan[1]==10 and selected.trial==10 and T.valid(selected))
selected.campaignPlan={22,9}; selected.trial=22
assert(not T.valid(selected),'journal/malformed checkpoint cannot reorder the authorized campaign')
print('test journal: restart window preserves original attribution; only durable comparable trials are skipped')
-- Real Blackbox boundary: evidence changes the checkpoint key even when
-- the test phase and index do not change; the loaded mission can refill RAM.
mock.files={};local X=require('domination_blackbox');local M=require('domination_mission')
local H=dofile('tests/fixtures/fixed_flight.lua')
s={x=433,y=185,z=63,time=10,heading=0,tilt=0,vyWorld=0,yawRate=0,speed=0}
H.pose(s);H.scan(s,80)
local flight=M.new()
assert(M.plan(flight,T.base(),s,'journal-checkpoint') and M.clearance(flight,'journal-checkpoint',s))
flight.testFlight=T.new(s,true);flight.testFlight.stage='TRIAL_RECOVER'
local oldKey=X.key(X.snapshot(flight,true,false,nil,s.time))
local boundary=J.new(fs,codec)
flight.testFlight.faultResults={{name='ROLL_PORT',startDown=80,seconds=20,startRadar=true,startSaturated=false}}
boundary:capture(flight,s,source)
local snapshot=X.snapshot(flight,true,false,nil,s.time)
assert(X.key(snapshot)~=oldKey and X.save(snapshot))
local _,loaded,err=X.load()
assert(loaded and not err and loaded.testFlight.journalRevision==1 and not mock.files[first])
local onReboot=J.new(fs,codec);onReboot:prime(loaded);onReboot:tick(0)
assert(codec.unserializeJSON(mock.files[first]).gitCommit==source.gitCommit)
