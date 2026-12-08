-- WeCruise 2.0 migration, stage 1: non-authoritative recorder.
-- Producers never access the filesystem. Only run() may write files.
local R={};local C=require('domination_config')
local root='/data/flight_recorder'
local latest=root..'/latest'
local staging=root..'/staging'
local previous=root..'/previous'
local reserve=C.recorderStorageReserve
local maxNormal,maxCritical=C.recorderNormalQueue,C.recorderCriticalQueue
local batchSize=C.recorderBatchSize
local session
local active,lastStatus
local streams={'pose','control','motors','motor_health','balloons','burners','radar','physics','navigation','arrival','safety','timing','events','bearings'}
local known={}
for _,name in ipairs(streams) do known[name]=true end
local function utc() return os.epoch and os.epoch('utc') or nil end
-- Locally selected commit, never the current remote main.
local function commitHash(value)
 if type(value)=='string' and #value==40 and value:match('^[0-9a-fA-F]+
-- Make a detached JSON-compatible snapshot without following cycles or userdata.
local function copy(v,seen,depth)
 local t=type(v)
 if t=='number' then if v==v and math.abs(v)<math.huge then return v end
 elseif t=='string' or t=='boolean' then return v
 elseif t=='table' and depth<16 and not seen[v] then
  seen[v]=true
  local o={};local array=true;local n=0;local max=0
  for k in pairs(v) do
   if type(k)~='number' or k<1 or k%1~=0 then array=false else n=n+1;max=math.max(max,k) end
  end
  array=array and max==n
  for k,w in pairs(v) do
   if type(k)=='string' or type(k)=='number' then
    local x=copy(w,seen,depth+1)
    if x~=nil then o[array and k or tostring(k)]=x end
   end
  end
  -- Sparse arrays caused by unknown readings are represented as keyed objects.
  if array then
   for i=1,max do if o[i]==nil then local map={};for k,w in pairs(o) do map[tostring(k)]=w end;o=map;break end end
  end
  seen[v]=nil;return o
 end
end
local function snapshot(v) return copy(v,{},0) end
local function queue() return {first=1,last=0,items={}} end
local function count(q) return q.last-q.first+1 end
local function pendingCount(a)
 local n=0;for _,g in pairs(a.pending or {}) do n=n+#g end;return n
end
local function push(q,row) q.last=q.last+1;q.items[q.last]=row end
local function pop(q)
 local row=q.items[q.first];q.items[q.first]=nil;q.first=q.first+1
 if q.first>q.last then q.first,q.last=1,0 end
 return row
end
local function drop(a,name,n)
 a.dropped[name]=(a.dropped[name] or 0)+(n or 1)
 if a.status~='FAILED' and a.status~='COMPLETED' then a.status='DEGRADED' end
end
function R.record(name,data,critical)
 local a=active
 if not a or a.closed or a.finishing or not known[name] then return end
 a.sequence=a.sequence+1
 if a.status=='FAILED' then drop(a,name);return end
 local q=critical and a.critical or a.normal
 if count(q)>=(critical and maxCritical or maxNormal) then drop(a,name);return end
 local ok,row=pcall(snapshot,data)
 if not ok or row==nil then drop(a,name);return end
 -- Static mount/direction and duplicated hit geometry are reconstructible
 -- from hardware metadata and snapshot.hits. Preserve every raw observation,
 -- acquisition timestamp, world ray, hit, clearance and source pose.
 if name=='radar' and a.hardware and a.hardware.radars and type(row.snapshot)=='table' then
  local scan=row.snapshot
  for n,reading in pairs(scan.readings or {}) do
   if a.hardware.radars[n] then
    reading.mount=nil
    if a.hardware.radarDirections then
     reading.direction=nil
     if reading.ray and a.hardware.radarRayOffset then reading.ray.localOrigin=nil;reading.ray.localDirection=nil end
    end
    if scan.hits and scan.hits[n] then reading.hit=nil end
   end
  end
 end
 push(q,{stream=name,flightId=a.flightId,sessionId=session,sequence=a.sequence,time=os.clock(),utc=utc(),data=row})
end
function R.event(name,data) R.record('events',{event=name,details=data},true) end
local function begin(id,plan,config,hardware,resume)
 if type(id)~='string' or id=='' or (active and active.flightId==id) then return end
 session=session or tostring(os.getComputerID and os.getComputerID() or 0)..'-'..tostring(os.epoch and os.epoch('utc') or os.clock())
 active={flightId=id,plan=snapshot(plan),config=snapshot(config),hardware=snapshot(hardware),
  resume=resume,normal=queue(),critical=queue(),sequence=0,dropped={},written={},status='STARTING',
  startedUtc=utc(),started=os.clock(),bytes=0}
 active.gitCommit=bootCommit
 if resume then
  R.event('core.restart',{previousGitCommit='unknown',newGitCommit=bootCommit,newSessionId=session,bootUtc=bootUtc})
  active.restartRow=active.critical.items[active.critical.last]
 end
 R.event(resume and 'flight.resume_segment' or 'flight.departed',{plan=plan,gitCommit=bootCommit,coreBootUtc=bootUtc,buildId=C.buildId})
end
function R.begin(...) local ok,err=pcall(begin,...);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.finish(reason)
 local a=active;if not a or a.closed or a.finishAt then return end
 a.finishAt=os.clock()+C.recorderPostFlightSeconds;a.finishReason=reason;R.event('flight.finish_requested',{reason=reason})
end
function R.cancelFinish()
 if active and not active.closed and not active.finishing and active.finishReason=='ARRIVED' then active.finishAt=nil;active.finishReason=nil;R.event('flight.arrival_reopened',{}) end
end
function R.status()
 local a=active
 if not a then return lastStatus or {status='IDLE'} end
 return {status=a.status,flightId=a.flightId,queued=count(a.normal)+count(a.critical)+pendingCount(a),bytes=a.bytes,storagePaused=a.storagePaused or false,
  dropped=snapshot(a.dropped),error=a.error,freeSpace=a.freeSpace and a.freeSpace<math.huge and a.freeSpace or nil,storage=snapshot(a.storage)}
end
local function readJSON(path)
 if not fs.exists(path) then return nil end
 local h=assert(fs.open(path,'r'));local ok,s=pcall(h.readAll);h.close();assert(ok,s)
 return textutils.unserializeJSON(s)
end
local function write(path,s)
 local h=assert(fs.open(path,'w'),'Cannot open '..path)
 local ok,err=pcall(h.write,s);local closed,why=pcall(h.close)
 assert(ok,err);assert(closed,why)
end
local function json(v) return textutils.serializeJSON(v) end
local function manifestAt(dir)
 if not fs.exists(dir) then return nil end
 local m=readJSON(dir..'/manifest.json') or readJSON(dir..'/manifest.json.bak')
 return type(m)=='table' and m or nil
end
local function manifest(a)
 local m={formatVersion=1,format='jsonl',programVersion='1.6.1',buildId=C.buildId,gitCommit=a.gitCommit,
  flightId=a.flightId,startedUtc=a.startedUtc,status=a.status,segments=a.segments,
  streams=streams,written=a.written,dropped=a.dropped,bytes=a.bytes,finishReason=a.finishReason,
  endedUtc=a.closed and utc() or nil,completed=a.closed or false,updatedUtc=utc(),error=a.error,storage=a.storage,storagePaused=a.storagePaused or false}
 return m
end
local function saveManifest(a,dir)
 local p=dir..'/manifest.json';local tmp=p..'.tmp';local bak=p..'.bak'
 write(tmp,json(manifest(a)))
 if fs.exists(p) then if fs.exists(bak) then fs.delete(bak) end;fs.move(p,bak) end
 fs.move(tmp,p)
 if fs.exists(bak) then fs.delete(bak) end
end
local function promote()
 if fs.exists(latest) then
  if fs.exists(previous) then fs.delete(previous) end
  fs.move(latest,previous)
 end
 fs.move(staging,latest)
 if fs.exists(previous) then fs.delete(previous) end
end
-- Record the exact values behind a capacity decision. The API reports the
-- mounted computer filesystem, not the physical server disk. Do not guess its quota.
local function freeSpace(a,path,stage,required)
 local raw=assert(fs.getFreeSpace,'Filesystem capacity API unavailable')(path)
 local st=a.storage or {reserveBytes=reserve};a.storage=st
 local function optional(fn)
  if type(fn)~='function' then return nil end
  local ok,value=pcall(fn,path);if ok then return value end
 end
 local observed={path=path,stage=stage,freeBytes=raw,capacityBytes=optional(fs.getCapacity),drive=optional(fs.getDrive),requiredBytes=required,utc=utc()}
 st.last=observed
 if not st.initial then st.initial=observed end
 local free=raw=='unlimited' and math.huge or raw
 if type(free)~='number' or free<0 or free~=free then
  st.failure=observed;error('Invalid filesystem capacity: '..tostring(raw))
 end
 a.freeSpace=free
 if required and free<required then
  st.failure=observed
  return free,false
 end
 return free,true
end
local function requireSpace(a,path,stage,required)
 local free,ok=freeSpace(a,path,stage,required)
 if not ok then
  error(('Recorder storage reserve reached: path=%s free=%s required=%s capacity=%s drive=%s'):format(path,tostring(a.storage.last.freeBytes),tostring(required),tostring(a.storage.last.capacityBytes),tostring(a.storage.last.drive)))
 end
 return free
end
local function appendSegment(a,m)
 local last=a.segments[#a.segments]
 local segment={sessionId=session,startedUtc=utc(),coreBootUtc=bootUtc,resumed=a.resume or false,
  buildId=C.buildId,gitCommit=a.gitCommit}
 if a.resume then
  local old=commitHash((last and last.gitCommit) or (m and m.gitCommit))
  local restart={previousGitCommit=old,newGitCommit=a.gitCommit,
   previousSessionId=last and last.sessionId or nil,newSessionId=session,
   bootUtc=bootUtc,computerId=os.getComputerID and os.getComputerID() or nil,
   previousRecordingFound=m~=nil}
  if old~='unknown' and a.gitCommit~='unknown' then restart.commitChanged=old~=a.gitCommit end
  -- Keep metadata in the manifest even if event flushing fails.
  segment.restart=restart
  if a.restartRow then a.restartRow.data.details=snapshot(restart);a.restartRow=nil end
 end
 a.segments[#a.segments+1]=segment
end
local function setup(a)
 fs.makeDir(root)
 a.freeSpace=freeSpace(a,root,'setup')
 -- A new accepted clearance is the only permission to replace a recording.
 -- If the previous flight filled the disk, release its space before staging
 -- metadata; never do this on same-flight recovery.
 if not a.resume and a.freeSpace<=reserve+C.recorderStartHeadroom then
  for _,dir in ipairs({staging,previous,latest}) do if fs.exists(dir) then fs.delete(dir) end end
  a.freeSpace=freeSpace(a,root,'after_reclaim')
  R.event('recorder.previous_reclaimed',{freeSpace=a.freeSpace<math.huge and a.freeSpace or nil})
 end
 requireSpace(a,root,'setup_reserve',reserve+1)
 local m=manifestAt(latest);local staged=manifestAt(staging)
 if a.resume and staged and staged.flightId==a.flightId and (not m or m.flightId~=a.flightId) then promote();m=manifestAt(latest) end
 if m and m.flightId==a.flightId and fs.exists(previous) then fs.delete(previous) end
 if a.resume and not m and fs.exists(previous) then
  local old=manifestAt(previous)
  if old and old.flightId==a.flightId then fs.move(previous,latest);m=old end
 end
 if a.resume and m and m.flightId==a.flightId then
  assert(m.formatVersion==1,'Unsupported recorder format')
  a.startedUtc=m.startedUtc;a.segments=m.segments or {};a.bytes=m.bytes or 0;a.written=m.written or {}
  for k,v in pairs(m.dropped or {}) do a.dropped[k]=(a.dropped[k] or 0)+v end
  appendSegment(a,m)
  if next(a.dropped) then a.status='DEGRADED' else a.status='ACTIVE' end
  -- A new segment begins on a fresh line even after a truncated last write.
  for _,name in ipairs(streams) do
   local p=latest..'/'..name..'.jsonl'
   if fs.exists(p) then local h=assert(fs.open(p,'a'));h.writeLine('');h.close() end
  end
  write(latest..'/configuration-'..session..'.json',json(a.config or {}))
  saveManifest(a,latest)
 else
  -- Never destroy an unrelated latest recording simply because a checkpoint
  -- cannot be matched. A genuine new clearance is the only replacement trigger.
  assert(not a.resume or not fs.exists(latest),'Restored flight does not match readable latest recording')
  if fs.exists(staging) then fs.delete(staging) end
  fs.makeDir(staging)
  a.segments={};appendSegment(a,nil)
  if a.resume then drop(a,'unrecorded_before_migration') end
  if a.status=='STARTING' then a.status='ACTIVE' end
  write(staging..'/flight_plan.json',json(a.plan or {}))
  write(staging..'/configuration.json',json(a.config or {}))
  write(staging..'/hardware.json',json(a.hardware or {}))
  write(staging..'/schema.json',json({version=1,format='jsonl',time='seconds since Core session boot',utc='Unix milliseconds',unknown='omitted',streams=streams,units={pose='blocks, degrees, seconds, blocks/s, degrees/s',motors='RPM',burners='m3',radar='blocks',physics='API native mass and inertia',timing='seconds'}}))
  saveManifest(a,staging);promote()
 end
 a.ready=true
end
-- Reserve-check failures are retryable, unlike ambiguous partial writes.
-- Keep at most one encoded batch in addition to the bounded producer queues.
local function hasSpace(a,stage,required)
 local _,enough=freeSpace(a,latest,stage,required)
 if enough then return true end
 local first=not a.storagePaused
 a.storagePaused=true;a.status='DEGRADED'
 if first then
  a.storage.pauseCount=(a.storage.pauseCount or 0)+1
  a.storage.pausedAt=utc()
  a.error='Recorder storage reserve reached; retrying'
  -- Best effort once per pause, not a write on every low-space tick.
  pcall(saveManifest,a,latest)
 end
 return false
end
local function flush(a)
 if not hasSpace(a,'flush_reserve',reserve+1) then return false end
 local groups=a.pending
 if not groups then
  groups={};a.pending=groups
  for i=1,batchSize do
   local n,c=a.normal.items[a.normal.first],a.critical.items[a.critical.first]
   if not n and not c then break end
   local row=pop(c and (not n or c.sequence<n.sequence) and a.critical or a.normal)
   local ok,line=pcall(json,row)
   if ok then local g=groups[row.stream] or {};groups[row.stream]=g;g[#g+1]=line
   else drop(a,row.stream) end
  end
 end
 -- Events are written first; storage failure in a later stream cannot lose them.
 for _,name in ipairs({'events','safety','pose','control','motors','radar','navigation','arrival','motor_health','balloons','burners','physics','timing','bearings'}) do
  local g=groups[name]
  if g then
   local data=table.concat(g,'\n')..'\n'
   if not hasSpace(a,'append:'..name,#data+reserve) then return false end
   local ok,err=pcall(function()
    local h=assert(fs.open(latest..'/'..name..'.jsonl','a'))
    local written,why=pcall(h.write,data);local closed,closeWhy=pcall(h.close)
    assert(written,why);assert(closed,closeWhy)
   end)
   if not ok then error(err) end
   a.bytes=a.bytes+#data;a.written[name]=(a.written[name] or 0)+#g;groups[name]=nil
  end
 end
 a.pending=nil
 if a.storagePaused then
  a.storagePaused=false;a.storage.resumedAt=utc();a.error=nil
  a.status=next(a.dropped) and 'DEGRADED' or 'ACTIVE'
 end
 return true
end
local function tick()
 local a=active
 if not a then
  if not lastStatus then
   -- If the previous process stopped during promotion, a complete staged
   -- recording represents the newest accepted clearance, even after HOLD.
   local staged=manifestAt(staging)
   if staged and staged.flightId and staged.formatVersion==1 then promote() end
   if not fs.exists(latest) and fs.exists(previous) then fs.move(previous,latest) end
   local m=manifestAt(latest)
   if m and fs.exists(previous) then fs.delete(previous) end
   lastStatus=m and {status=m.status,flightId=m.flightId,bytes=m.bytes,dropped=m.dropped} or {status='IDLE'}
  end
  return
 end
 if a.closed or a.status=='FAILED' then return end
 local ok,err=pcall(function()
  if not a.ready then setup(a) end
  if a.finishAt and os.clock()>=a.finishAt and not a.finishing then
   R.event('flight.recording_ended',{reason=a.finishReason});a.finishing=true
  end
  -- Stop accepting samples once post-flight capture ends, but drain the queue.
  if not flush(a) then return end
  if a.finishing and count(a.normal)+count(a.critical)==0 then
   a.status=next(a.dropped) and 'DEGRADED' or 'COMPLETED';a.closed=true
  end
  saveManifest(a,latest)
 end)
 if not ok then
  a.status='FAILED';a.error=tostring(err);a.storagePaused=false
  for k,v in pairs(a.pending or {}) do drop(a,k,#v) end;a.pending=nil
  while count(a.normal)>0 do drop(a,pop(a.normal).stream) end
  while count(a.critical)>0 do drop(a,pop(a.critical).stream) end
  if a.ready then pcall(saveManifest,a,latest) end
 end
end
function R.tick() local ok,err=pcall(tick);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.run() while true do R.tick();sleep(C.recorderFlushInterval) end end
return R
) then return value:lower() end
 return 'unknown'
end
local bootCommit=commitHash(wecruise_program_commit)
local bootUtc=utc()
-- Make a detached JSON-compatible snapshot without following cycles or userdata.
local function copy(v,seen,depth)
 local t=type(v)
 if t=='number' then if v==v and math.abs(v)<math.huge then return v end
 elseif t=='string' or t=='boolean' then return v
 elseif t=='table' and depth<16 and not seen[v] then
  seen[v]=true
  local o={};local array=true;local n=0;local max=0
  for k in pairs(v) do
   if type(k)~='number' or k<1 or k%1~=0 then array=false else n=n+1;max=math.max(max,k) end
  end
  array=array and max==n
  for k,w in pairs(v) do
   if type(k)=='string' or type(k)=='number' then
    local x=copy(w,seen,depth+1)
    if x~=nil then o[array and k or tostring(k)]=x end
   end
  end
  -- Sparse arrays caused by unknown readings are represented as keyed objects.
  if array then
   for i=1,max do if o[i]==nil then local map={};for k,w in pairs(o) do map[tostring(k)]=w end;o=map;break end end
  end
  seen[v]=nil;return o
 end
end
local function snapshot(v) return copy(v,{},0) end
local function queue() return {first=1,last=0,items={}} end
local function count(q) return q.last-q.first+1 end
local function pendingCount(a)
 local n=0;for _,g in pairs(a.pending or {}) do n=n+#g end;return n
end
local function push(q,row) q.last=q.last+1;q.items[q.last]=row end
local function pop(q)
 local row=q.items[q.first];q.items[q.first]=nil;q.first=q.first+1
 if q.first>q.last then q.first,q.last=1,0 end
 return row
end
local function drop(a,name,n)
 a.dropped[name]=(a.dropped[name] or 0)+(n or 1)
 if a.status~='FAILED' and a.status~='COMPLETED' then a.status='DEGRADED' end
end
function R.record(name,data,critical)
 local a=active
 if not a or a.closed or a.finishing or not known[name] then return end
 a.sequence=a.sequence+1
 if a.status=='FAILED' then drop(a,name);return end
 local q=critical and a.critical or a.normal
 if count(q)>=(critical and maxCritical or maxNormal) then drop(a,name);return end
 local ok,row=pcall(snapshot,data)
 if not ok or row==nil then drop(a,name);return end
 -- Static mount/direction and duplicated hit geometry are reconstructible
 -- from hardware metadata and snapshot.hits. Preserve every raw observation,
 -- acquisition timestamp, world ray, hit, clearance and source pose.
 if name=='radar' and a.hardware and a.hardware.radars and type(row.snapshot)=='table' then
  local scan=row.snapshot
  for n,reading in pairs(scan.readings or {}) do
   if a.hardware.radars[n] then
    reading.mount=nil
    if a.hardware.radarDirections then
     reading.direction=nil
     if reading.ray and a.hardware.radarRayOffset then reading.ray.localOrigin=nil;reading.ray.localDirection=nil end
    end
    if scan.hits and scan.hits[n] then reading.hit=nil end
   end
  end
 end
 push(q,{stream=name,flightId=a.flightId,sessionId=session,sequence=a.sequence,time=os.clock(),utc=utc(),data=row})
end
function R.event(name,data) R.record('events',{event=name,details=data},true) end
local function begin(id,plan,config,hardware,resume)
 if type(id)~='string' or id=='' or (active and active.flightId==id) then return end
 session=session or tostring(os.getComputerID and os.getComputerID() or 0)..'-'..tostring(os.epoch and os.epoch('utc') or os.clock())
 active={flightId=id,plan=snapshot(plan),config=snapshot(config),hardware=snapshot(hardware),
  resume=resume,normal=queue(),critical=queue(),sequence=0,dropped={},written={},status='STARTING',
  startedUtc=utc(),started=os.clock(),bytes=0}
 R.event(resume and 'flight.resume_segment' or 'flight.departed',{plan=plan})
end
function R.begin(...) local ok,err=pcall(begin,...);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.finish(reason)
 local a=active;if not a or a.closed or a.finishAt then return end
 a.finishAt=os.clock()+C.recorderPostFlightSeconds;a.finishReason=reason;R.event('flight.finish_requested',{reason=reason})
end
function R.cancelFinish()
 if active and not active.closed and not active.finishing and active.finishReason=='ARRIVED' then active.finishAt=nil;active.finishReason=nil;R.event('flight.arrival_reopened',{}) end
end
function R.status()
 local a=active
 if not a then return lastStatus or {status='IDLE'} end
 return {status=a.status,flightId=a.flightId,queued=count(a.normal)+count(a.critical)+pendingCount(a),bytes=a.bytes,storagePaused=a.storagePaused or false,
  dropped=snapshot(a.dropped),error=a.error,freeSpace=a.freeSpace and a.freeSpace<math.huge and a.freeSpace or nil,storage=snapshot(a.storage)}
end
local function readJSON(path)
 if not fs.exists(path) then return nil end
 local h=assert(fs.open(path,'r'));local ok,s=pcall(h.readAll);h.close();assert(ok,s)
 return textutils.unserializeJSON(s)
end
local function write(path,s)
 local h=assert(fs.open(path,'w'),'Cannot open '..path)
 local ok,err=pcall(h.write,s);local closed,why=pcall(h.close)
 assert(ok,err);assert(closed,why)
end
local function json(v) return textutils.serializeJSON(v) end
local function manifestAt(dir)
 if not fs.exists(dir) then return nil end
 local m=readJSON(dir..'/manifest.json') or readJSON(dir..'/manifest.json.bak')
 return type(m)=='table' and m or nil
end
local function manifest(a)
 local m={formatVersion=1,format='jsonl',programVersion='1.6.1',buildId=C.buildId,gitCommit=wecruise_program_commit,
  flightId=a.flightId,startedUtc=a.startedUtc,status=a.status,segments=a.segments,
  streams=streams,written=a.written,dropped=a.dropped,bytes=a.bytes,finishReason=a.finishReason,
  endedUtc=a.closed and utc() or nil,completed=a.closed or false,updatedUtc=utc(),error=a.error,storage=a.storage,storagePaused=a.storagePaused or false}
 return m
end
local function saveManifest(a,dir)
 local p=dir..'/manifest.json';local tmp=p..'.tmp';local bak=p..'.bak'
 write(tmp,json(manifest(a)))
 if fs.exists(p) then if fs.exists(bak) then fs.delete(bak) end;fs.move(p,bak) end
 fs.move(tmp,p)
 if fs.exists(bak) then fs.delete(bak) end
end
local function promote()
 if fs.exists(latest) then
  if fs.exists(previous) then fs.delete(previous) end
  fs.move(latest,previous)
 end
 fs.move(staging,latest)
 if fs.exists(previous) then fs.delete(previous) end
end
-- Record the exact values behind a capacity decision. The API reports the
-- mounted computer filesystem, not the physical server disk. Do not guess its quota.
local function freeSpace(a,path,stage,required)
 local raw=assert(fs.getFreeSpace,'Filesystem capacity API unavailable')(path)
 local st=a.storage or {reserveBytes=reserve};a.storage=st
 local function optional(fn)
  if type(fn)~='function' then return nil end
  local ok,value=pcall(fn,path);if ok then return value end
 end
 local observed={path=path,stage=stage,freeBytes=raw,capacityBytes=optional(fs.getCapacity),drive=optional(fs.getDrive),requiredBytes=required,utc=utc()}
 st.last=observed
 if not st.initial then st.initial=observed end
 local free=raw=='unlimited' and math.huge or raw
 if type(free)~='number' or free<0 or free~=free then
  st.failure=observed;error('Invalid filesystem capacity: '..tostring(raw))
 end
 a.freeSpace=free
 if required and free<required then
  st.failure=observed
  return free,false
 end
 return free,true
end
local function requireSpace(a,path,stage,required)
 local free,ok=freeSpace(a,path,stage,required)
 if not ok then
  error(('Recorder storage reserve reached: path=%s free=%s required=%s capacity=%s drive=%s'):format(path,tostring(a.storage.last.freeBytes),tostring(required),tostring(a.storage.last.capacityBytes),tostring(a.storage.last.drive)))
 end
 return free
end
local function setup(a)
 fs.makeDir(root)
 a.freeSpace=freeSpace(a,root,'setup')
 -- A new accepted clearance is the only permission to replace a recording.
 -- If the previous flight filled the disk, release its space before staging
 -- metadata; never do this on same-flight recovery.
 if not a.resume and a.freeSpace<=reserve+C.recorderStartHeadroom then
  for _,dir in ipairs({staging,previous,latest}) do if fs.exists(dir) then fs.delete(dir) end end
  a.freeSpace=freeSpace(a,root,'after_reclaim')
  R.event('recorder.previous_reclaimed',{freeSpace=a.freeSpace<math.huge and a.freeSpace or nil})
 end
 requireSpace(a,root,'setup_reserve',reserve+1)
 local m=manifestAt(latest);local staged=manifestAt(staging)
 if a.resume and staged and staged.flightId==a.flightId and (not m or m.flightId~=a.flightId) then promote();m=manifestAt(latest) end
 if m and m.flightId==a.flightId and fs.exists(previous) then fs.delete(previous) end
 if a.resume and not m and fs.exists(previous) then
  local old=manifestAt(previous)
  if old and old.flightId==a.flightId then fs.move(previous,latest);m=old end
 end
 if a.resume and m and m.flightId==a.flightId then
  assert(m.formatVersion==1,'Unsupported recorder format')
  a.startedUtc=m.startedUtc;a.segments=m.segments or {};a.bytes=m.bytes or 0;a.written=m.written or {}
  for k,v in pairs(m.dropped or {}) do a.dropped[k]=(a.dropped[k] or 0)+v end
  a.segments[#a.segments+1]={sessionId=session,startedUtc=utc(),resumed=true,buildId=C.buildId,gitCommit=wecruise_program_commit}
  if next(a.dropped) then a.status='DEGRADED' else a.status='ACTIVE' end
  -- A new segment begins on a fresh line even after a truncated last write.
  for _,name in ipairs(streams) do
   local p=latest..'/'..name..'.jsonl'
   if fs.exists(p) then local h=assert(fs.open(p,'a'));h.writeLine('');h.close() end
  end
  write(latest..'/configuration-'..session..'.json',json(a.config or {}))
  saveManifest(a,latest)
 else
  -- Never destroy an unrelated latest recording simply because a checkpoint
  -- cannot be matched. A genuine new clearance is the only replacement trigger.
  assert(not a.resume or not fs.exists(latest),'Restored flight does not match readable latest recording')
  if fs.exists(staging) then fs.delete(staging) end
  fs.makeDir(staging)
  a.segments={{sessionId=session,startedUtc=utc(),resumed=a.resume or false,buildId=C.buildId,gitCommit=wecruise_program_commit}}
  if a.resume then drop(a,'unrecorded_before_migration') end
  if a.status=='STARTING' then a.status='ACTIVE' end
  write(staging..'/flight_plan.json',json(a.plan or {}))
  write(staging..'/configuration.json',json(a.config or {}))
  write(staging..'/hardware.json',json(a.hardware or {}))
  write(staging..'/schema.json',json({version=1,format='jsonl',time='seconds since Core session boot',utc='Unix milliseconds',unknown='omitted',streams=streams,units={pose='blocks, degrees, seconds, blocks/s, degrees/s',motors='RPM',burners='m3',radar='blocks',physics='API native mass and inertia',timing='seconds'}}))
  saveManifest(a,staging);promote()
 end
 a.ready=true
end
-- Reserve-check failures are retryable, unlike ambiguous partial writes.
-- Keep at most one encoded batch in addition to the bounded producer queues.
local function hasSpace(a,stage,required)
 local _,enough=freeSpace(a,latest,stage,required)
 if enough then return true end
 local first=not a.storagePaused
 a.storagePaused=true;a.status='DEGRADED'
 if first then
  a.storage.pauseCount=(a.storage.pauseCount or 0)+1
  a.storage.pausedAt=utc()
  a.error='Recorder storage reserve reached; retrying'
  -- Best effort once per pause, not a write on every low-space tick.
  pcall(saveManifest,a,latest)
 end
 return false
end
local function flush(a)
 if not hasSpace(a,'flush_reserve',reserve+1) then return false end
 local groups=a.pending
 if not groups then
  groups={};a.pending=groups
  for i=1,batchSize do
   local n,c=a.normal.items[a.normal.first],a.critical.items[a.critical.first]
   if not n and not c then break end
   local row=pop(c and (not n or c.sequence<n.sequence) and a.critical or a.normal)
   local ok,line=pcall(json,row)
   if ok then local g=groups[row.stream] or {};groups[row.stream]=g;g[#g+1]=line
   else drop(a,row.stream) end
  end
 end
 -- Events are written first; storage failure in a later stream cannot lose them.
 for _,name in ipairs({'events','safety','pose','control','motors','radar','navigation','arrival','motor_health','balloons','burners','physics','timing','bearings'}) do
  local g=groups[name]
  if g then
   local data=table.concat(g,'\n')..'\n'
   if not hasSpace(a,'append:'..name,#data+reserve) then return false end
   local ok,err=pcall(function()
    local h=assert(fs.open(latest..'/'..name..'.jsonl','a'))
    local written,why=pcall(h.write,data);local closed,closeWhy=pcall(h.close)
    assert(written,why);assert(closed,closeWhy)
   end)
   if not ok then error(err) end
   a.bytes=a.bytes+#data;a.written[name]=(a.written[name] or 0)+#g;groups[name]=nil
  end
 end
 a.pending=nil
 if a.storagePaused then
  a.storagePaused=false;a.storage.resumedAt=utc();a.error=nil
  a.status=next(a.dropped) and 'DEGRADED' or 'ACTIVE'
 end
 return true
end
local function tick()
 local a=active
 if not a then
  if not lastStatus then
   -- If the previous process stopped during promotion, a complete staged
   -- recording represents the newest accepted clearance, even after HOLD.
   local staged=manifestAt(staging)
   if staged and staged.flightId and staged.formatVersion==1 then promote() end
   if not fs.exists(latest) and fs.exists(previous) then fs.move(previous,latest) end
   local m=manifestAt(latest)
   if m and fs.exists(previous) then fs.delete(previous) end
   lastStatus=m and {status=m.status,flightId=m.flightId,bytes=m.bytes,dropped=m.dropped} or {status='IDLE'}
  end
  return
 end
 if a.closed or a.status=='FAILED' then return end
 local ok,err=pcall(function()
  if not a.ready then setup(a) end
  if a.finishAt and os.clock()>=a.finishAt and not a.finishing then
   R.event('flight.recording_ended',{reason=a.finishReason});a.finishing=true
  end
  -- Stop accepting samples once post-flight capture ends, but drain the queue.
  if not flush(a) then return end
  if a.finishing and count(a.normal)+count(a.critical)==0 then
   a.status=next(a.dropped) and 'DEGRADED' or 'COMPLETED';a.closed=true
  end
  saveManifest(a,latest)
 end)
 if not ok then
  a.status='FAILED';a.error=tostring(err);a.storagePaused=false
  for k,v in pairs(a.pending or {}) do drop(a,k,#v) end;a.pending=nil
  while count(a.normal)>0 do drop(a,pop(a.normal).stream) end
  while count(a.critical)>0 do drop(a,pop(a.critical).stream) end
  if a.ready then pcall(saveManifest,a,latest) end
 end
end
function R.tick() local ok,err=pcall(tick);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.run() while true do R.tick();sleep(C.recorderFlushInterval) end end
return R
