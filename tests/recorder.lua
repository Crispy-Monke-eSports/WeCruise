-- Standalone lifecycle/queue fault-injection test; mocked CC filesystem and codec.
package.path='core/?.lua;'..package.path
local now=0;os.clock=function()return now end;os.getComputerID=function()return 2 end
os.epoch=function()return 100000+math.floor(now*1000)end
local files,dirs={},{};local space=100000000
local function under(p,d)return p==d or p:sub(1,#d+1)==d..'/' end
fs={exists=function(p)return files[p]~=nil or dirs[p]~=nil end,
 makeDir=function(p)dirs[p]=true end,getFreeSpace=function()return space end,
 delete=function(p)for k in pairs(files)do if under(k,p)then files[k]=nil end end;for k in pairs(dirs)do if under(k,p)then dirs[k]=nil end end end,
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
space=0;R.record('pose',{x=5});R.tick();assert(R.status().status=='FAILED','capacity failure isolated')
print('recorder lifecycle/queue/failure tests passed')
