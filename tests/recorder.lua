-- Standalone lifecycle/queue fault-injection test; mocked CC filesystem and codec.
package.path='core/?.lua;'..package.path
local now=0;os.clock=function()return now end;os.getComputerID=function()return 2 end
os.epoch=function()return 100000+math.floor(now*1000)end
local files,dirs={},{};local space=100000000;local reclaim=false
local function under(p,d)return p==d or p:sub(1,#d+1)==d..'/' end
fs={exists=function(p)return files[p]~=nil or dirs[p]~=nil end,
 makeDir=function(p)dirs[p]=true end,getFreeSpace=function()return space end,
 delete=function(p)if reclaim and p=='/data/flight_recorder/latest' then space=100000000 end;for k in pairs(files)do if under(k,p)then files[k]=nil end end;for k in pairs(dirs)do if under(k,p)then dirs[k]=nil end end end,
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
local encoded={};textutils={serializeJSON=function(v)local key='token'..(#encoded+1);encoded[#encoded+1]=v;return key end,
 unserializeJSON=function(s)return encoded[tonumber(s:match('^token(%d+)$'))]end}
local path='/data/flight_recorder/latest/'
local function manifest()return textutils.unserializeJSON(assert(files[path..'manifest.json']))end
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
now=13;package.loaded.domination_recorder=nil;R=require('domination_recorder')
R.begin('one',{x=1},{gain=2},{},true);R.tick()
assert(#manifest().segments==2 and manifest().flightId=='one','same-flight continuation')
now=14;R.begin('two',{x=5},{},{},false);R.tick()
assert(manifest().flightId=='two' and not files[path..'pose.jsonl'],'new flight replaces latest')
fs.getCapacity=function()return 2000000000 end
fs.getDrive=function()return 'hdd' end
space=0;R.record('pose',{x=5});R.tick();assert(R.status().storagePaused and R.status().status=='DEGRADED','capacity pause isolated')
local storage=manifest().storage
assert(storage.initial.freeBytes==100000000 and storage.failure.freeBytes==0 and storage.failure.capacityBytes==2000000000 and storage.failure.drive=='hdd')
assert(storage.failure.requiredBytes>0 and storage.failure.stage=='flush_reserve' and storage.failure.path=='/data/flight_recorder/latest')
assert(R.status().storage.failure.freeBytes==0,'storage failure observable over telemetry')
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
-- A full previous recording must not prevent capture on the next accepted flight.
space=0;reclaim=true;now=15
R.begin('three',{x=5},{},{radars={down_0={0,0,0}},radarDirections={down={0,-1,0}},radarRayOffset=.51},false)
local hit={y=70};local row={raw=1,range=256,started=15,finished=15,kind='terrain',mount={0,0,0},direction={0,-1,0},hit=hit,ray={localOrigin={.5,-.01,.5},localDirection={0,-1,0},worldOrigin={1,71,1},worldDirection={0,-1,0}}}
R.record('radar',{snapshot={hits={down_0=hit},readings={down_0=row}}})
R.tick();assert(manifest().flightId=='three' and manifest().buildId and R.status().status=='ACTIVE','new flight reclaims full previous recording')
local data=textutils.unserializeJSON(files[path..'radar.jsonl']:match('token%d+')).data.snapshot
assert(data.readings.down_0.raw==1 and data.hits.down_0.y==70 and data.readings.down_0.ray.worldOrigin[2]==71)
assert(not data.readings.down_0.mount and not data.readings.down_0.hit and not data.readings.down_0.ray.localOrigin and row.mount and row.hit,'compact detached duplicate geometry')
print('recorder lifecycle/queue/failure tests passed')
