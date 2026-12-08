-- Flight data recorder. Never owns motors or the recovery checkpoint.
-- Producers only copy bounded snapshots into RAM; one slow worker owns disk.
local F={path="/data/flight_recorder",maxBytes=100000000,reserveBytes=262144}
local names={"events","timeline","control","radar","systems","final"}
local weights={events=.06,timeline=.12,control=.46,radar=.20,systems=.14,final=.02}
local intervals={timeline=1,control=.1,radar=.5,systems=1}
local function path(n)return F.path.."/"..n..".jsonl" end
local function finite(n)return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function utc()return os.epoch and os.epoch("utc") or nil end
-- Bound depth, strings and entries, remove native userdata and non-finite
-- numbers. Mark truncation instead of encoding an invalid JSON value.
local function copy(v,depth)
 local t=type(v)
 if t=="number" then return finite(v) and v or nil end
 if t=="string" then return v:sub(1,1024) end
 if t=="boolean" then return v end
 if t~="table" or depth<=0 then return nil end
 local out,n={},0
 for k,x in pairs(v) do
  if type(k)=="string" or (finite(k) and k>=1 and k%1==0) then
   n=n+1;if n>192 then out._truncated=true;break end
   out[k]=copy(x,depth-1)
  end
 end
 return out
end
local function encode(r)
 -- CC JSON serializer refuses sparse/mixed arrays; represent all non-dense
 -- numeric maps using string keys. Empty tables are valid JSON objects/arrays.
 local function normalize(v)
  if type(v)~="table" then return v end
  local count,max,array=0,0,true
  for k in pairs(v) do count=count+1;if type(k)~="number" or k<1 or k%1~=0 then array=false else max=math.max(max,k) end end
  array=array and max==count
  local o={};for k,x in pairs(v) do o[array and k or tostring(k)]=normalize(x) end;return o
 end
 local line=textutils.serializeJSON(normalize(r)).."\n"
 assert(#line<=65536,"record exceeds 64 KiB")
 return line
end
local function free()
 local n=fs.getFreeSpace(F.path)
 if n=="unlimited" then return F.maxBytes end
 return finite(n) and math.max(0,n-F.reserveBytes) or 0
end
local function read(p)
 local h=assert(fs.open(p,"r"));local ok,v=pcall(h.readAll);pcall(h.close);assert(ok,v);return v
end
local function size(p)return fs.exists(p) and fs.getSize(p) or 0 end
-- Pose is sampled at high rate; radar and slow physics have their own
-- timestamped streams. Avoid serializing a 19-beam scan ten times per second.
function F.pose(s)
 if not s then return nil end
 local p={}
 for k,v in pairs(s) do if k~="radar" and k~="nativePosition" and k~="physics" then p[k]=v end end
 p.radarTime=s.radar and s.radar.time;p.physicsTime=s.physics and s.physics.time
 return p
end
function F.new()
 return {queue={},urgent={},seq=0,dropped=0,omitted={},sizes={},limits={},next={},active=false,used=0,state="IDLE"}
end
local function record(f,kind,data)
 f.seq=f.seq+1
 return {schema=1,flightId=f.id,session=f.session,seq=f.seq,t=os.clock(),utc=utc(),kind=kind,data=copy(data,8)}
end
function F.event(f,kind,data)
 if not f.active then return end
 if #f.urgent>=128 then f.dropped=f.dropped+1;return end
 f.urgent[#f.urgent+1]={stream="events",record=record(f,kind,data)}
end
function F.sample(f,stream,data)
 if not f.active or not intervals[stream] then return end
 local now=os.clock()
 if now<(f.next[stream] or 0) then return end
 local ratio=(f.sizes[stream] or 0)/math.max(1,f.limits[stream] or 1)
 -- Start slowing at half the budget, then progressively increase intervals.
 local scale=ratio<.5 and 1 or math.min(1024,2^math.ceil((ratio-.5)*16))
 f.next[stream]=now+intervals[stream]*scale
 if ratio>=1 or #f.queue>=64 then f.dropped=f.dropped+1;return end
 f.queue[#f.queue+1]={stream=stream,record=record(f,stream,data)}
end
function F.begin(f,id,header)
 if type(id)~="string" or id=="" then return end
 f.id=id;f.session=tostring(utc() or os.clock());f.seq=0;f.queue={};f.urgent={};f.next={};f.sizes={};f.limits={};f.omitted={};f.dropped=0
 f.active=true;f.state="STARTING";f.error=nil;f.pending={resume=false,header=copy(header,8)};f.finish=nil;f.partial=false
 -- Before disk allocation, still capture initial samples.
 for _,n in ipairs(names) do f.limits[n]=math.floor(F.maxBytes*weights[n]) end
 F.event(f,"plan",header)
end
function F.resume(f,id,header,arrived)
 if type(id)~="string" or id=="" then return end
 F.begin(f,id,header);f.urgent={};f.pending.resume=true;f.pending.arrived=arrived
 F.event(f,"core_restart",header)
end
function F.complete(f,reason,data,delay)
 if not f.active then return end
 if f.finish then
  -- A real fault/cancellation during the post-arrival window is material.
  if reason~="arrival" and reason~="arrival_revalidated" then
   f.finish={at=os.clock(),reason=reason,data=copy(data,8)}
   F.event(f,"post_arrival_"..reason,data)
  end
  return
 end
 f.finish={at=os.clock()+(delay or 0),reason=reason,data=copy(data,8)}
 F.event(f,"completion_requested",{reason=reason,postSeconds=delay or 0,data=data})
end
-- Only finish after a continuously valid arrival. Revoke the finish timer
-- on a loss of arrival permission, retaining all subsequent correction data.
function F.arrival(f,arrived,data)
 if not f.active then return end
 if arrived then
  F.complete(f,"arrival",data,30)
 elseif f.finish and (f.finish.reason=="arrival" or f.finish.reason=="arrival_revalidated") then
  f.finish=nil;F.event(f,"arrival_revoked",data)
 end
end
local function append(f,stream,r)
 local ok,line=pcall(encode,r)
 if not ok then f.omitted[stream]=(f.omitted[stream] or 0)+1;return false end
 local p=path(stream);local n=#line
 -- Check physical size every write (including partial writes on error).
 local old=size(p)
 local remaining=math.min(f.limits[stream]-old,F.maxBytes-f.used,free())
 if n>remaining then f.omitted[stream]=(f.omitted[stream] or 0)+1;return false end
 local handle=assert(fs.open(p,"a"),"Cannot append "..p)
 local wrote,why=pcall(handle.write,line);local closed,e=pcall(handle.close)
 local actual=size(p);f.used=f.used+actual-old;f.sizes[stream]=actual
 assert(wrote,why);assert(closed,e);assert(actual==old+n,"Incomplete recorder write")
 return true
end
local function initialize(f)
 fs.makeDir(F.path)
 local meta=F.path.."/flight.json"
 local pending=f.pending
 local previous
 if fs.exists(meta) and size(meta)<=65536 then
  local ok,v=pcall(function()return textutils.unserializeJSON(read(meta))end)
  if ok and type(v)=="table" then previous=v end
 end
 local resume=pending.resume and previous and previous.flightId==f.id
 if pending.resume and not resume then
  -- Missing/mismatched recording after upgrade: start a clearly marked partial
  -- recording, rather than pretending the planning phase was captured.
  pending.header.partial=true;f.partial=true
 end
 if not resume then
  for _,n in ipairs(names) do local p=path(n);if fs.exists(p) then fs.delete(p) end end
  if fs.exists(meta) then fs.delete(meta) end
  local budget=math.min(F.maxBytes,free())
  -- Reserve room for metadata; budgets sum to at most the remaining space.
  budget=math.max(0,budget-65536)
  for _,n in ipairs(names) do f.limits[n]=math.floor(budget*weights[n]) end
  local header={schema=1,flightId=f.id,createdUtc=utc(),budget=budget,limits=f.limits,header=pending.header}
  local line=encode(header)
  assert(#line<=free() and #line<=F.maxBytes,"Insufficient recorder space")
  local handle=assert(fs.open(meta,"w"),"Cannot create recorder header")
  local ok,e=pcall(handle.write,line);local closed,why=pcall(handle.close);assert(ok,e);assert(closed,why)
  assert(size(meta)==#line,"Incomplete recorder header")
 else
  f.partial=previous.header and previous.header.partial==true or false
  for _,n in ipairs(names) do
   local limit=previous.limits and previous.limits[n]
   assert(finite(limit) and limit>=0 and limit<=F.maxBytes,"Invalid recorder budget")
   f.limits[n]=math.floor(limit)
  end
 end
 f.used=size(meta)
 for _,n in ipairs(names) do f.sizes[n]=size(path(n));f.used=f.used+f.sizes[n] end
 assert(f.used<=F.maxBytes,"Recorder already exceeds maximum size")
 f.pending=nil;f.state="RECORDING"
 if resume and pending.arrived and size(path("final"))>0 then
  -- A later reboot while parked must not alter a completed recording.
  f.queue={};f.urgent={};f.active=false;f.finish=nil;f.state="COMPLETE"
 end
end
-- Called in a dedicated slow coroutine. Failures are diagnostic only.
function F.flush(f,finalSnapshot)
 if not f.active then return end
 if f.pending then initialize(f) end
 if not f.active then return end
 -- Bound each scheduler slice; events take precedence over periodic samples.
 for i=1,16 do
  local item=table.remove(f.urgent,1) or table.remove(f.queue,1)
  if not item then break end
  append(f,item.stream,item.record)
 end
 if f.finish and os.clock()>=f.finish.at and #f.urgent==0 and #f.queue==0 then
  local final=record(f,"end",{reason=f.finish.reason,completion=f.finish.data,last=finalSnapshot,
   dropped=f.dropped,omitted=f.omitted,bytes=f.used,limits=f.limits})
  local written=append(f,"final",final)
  if not written then
   -- Keep a compact outcome record when the disk has a small CC quota.
   written=append(f,"final",record(f,"end",{reason=f.finish.reason,dropped=f.dropped,omitted=f.omitted,partial=true}))
  end
  local partial=f.partial or f.dropped>0 or next(f.omitted)~=nil
  f.active=false;f.state=written and (partial and "PARTIAL" or "COMPLETE") or "LIMIT";f.finish=nil
 end
end
function F.guard(f,fn,...)
 local ok,e=pcall(fn,f,...)
 if not ok then
  f.active=false;f.pending=nil;f.queue={};f.urgent={};f.state="ERROR";f.error=tostring(e):sub(1,240)
 end
 return ok
end
function F.status(f)
 return {state=f.state,bytes=f.used,dropped=f.dropped,omitted=copy(f.omitted,2),error=f.error,flightId=f.id}
end
return F
