-- WeCruise 2.0 migration, stage 1: non-authoritative recorder.
-- Producers never access the filesystem. Only run() may write files.
local R={};local C=require('domination_config')
local root='/data/flight_recorder'
local latest=root..'/latest'
local staging=root..'/staging'
local previous=root..'/previous'
local reserve=C.recorderStorageReserve
-- Keep enough room to stage the next recording before releasing this one.
local captureReserve=reserve+C.recorderStartHeadroom
local minAllocation=500 -- CC:Tweaked writable mounts charge at least this per file/directory.
local maxNormal,maxCritical=C.recorderNormalQueue,C.recorderCriticalQueue
local batchSize=C.recorderBatchSize
local segmentBytes=C.recorderSegmentBytes or 16*1024*1024
local segmentLimit=C.recorderSegmentLimit or 8
local function detailName(name,index)
 if name=='events' or index==0 then return name..'.jsonl' end
 return name..'-detail-'..index..'.jsonl'
end
local session
local active,lastStatus
local streams={'pose','control','motors','motor_health','balloons','burners','radar','physics','navigation','arrival','safety','timing','events','bearings'}
local known={}
for _,name in ipairs(streams) do known[name]=true end
local function utc() return os.epoch and os.epoch('utc') or nil end
-- Locally selected commit, never the current remote main.
local function commitHash(value)
 if type(value)=='string' and #value==40 and not value:find('[^0-9a-fA-F]') then return value:lower() end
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
-- Only remove exact aliases, on the detached record. Each row remains
-- independently decodable even after a truncated write or dropped sample.
local function equal(a,b)
 if a==b then return true end
 if type(a)~='table' or type(b)~='table' then return false end
 for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end
local stamps={'started','finished','rangeStarted','rangeFinished','contactStarted','contactFinished'}
local function compactRadar(scan)
 local groups,readings=scan.groups,scan.readings
 if groups and scan.obstacles then
  local expected={}
  for n,v in pairs(groups) do if n~='down' then expected[n]=v end end
  if equal(expected,scan.obstacles) then scan.obstacles=nil;scan.obstaclesFromGroups=true end
 end
 if readings and scan.downReadings then
  local expected={}
  for n,row in pairs(readings) do
   if n:match('^down_') and row.raw~=nil then
    expected[n]={kind=row.kind,raw=row.raw,clearance=row.clearance,localClearance=row.localClearance}
   end
  end
  if equal(expected,scan.downReadings) then scan.downReadings=nil;scan.downReadingsFromRows=true end
 end
 for _,row in pairs(readings or {}) do
  local same=type(row.started)=='number'
  for _,k in ipairs(stamps) do if row[k]~=row.started then same=false end end
  if same then
   for _,k in ipairs(stamps) do if k~='started' then row[k]=nil end end
   row.sameAcquisitionTime=true
  end
 end
end
-- Same-stream revision references are created ONLY by the writer, after
-- dequeue. A dropped producer row can therefore never become a source.
-- One full source per path, no chains, bounded keyframe distance; critical
-- events/rows remain self-contained. New sessions always start from full rows.
local revisionPaths={
 control={'goal','health','braking','diagnostics.allocation.observedPhysical'},
 navigation={'mission.dest','mission.originalTarget','mission.depart','mission.testFlight','mission.arrivalAssessment','replay.pose.physics','replay.before.testFlight'},
 safety={'decision.goal','replay.intent.goal','replay.pose.physics','replay.context.health','health'},
 radar={'snapshot.groups','snapshot.hits','snapshot.downReadings','snapshot.downSource'},
 balloons={'replay.pose.physics','replay.goal'},
 arrival={'target','originalTarget','assessment','siteSearch'},
 motors={'requested','commanded'}
}
local function pathParent(data,path)
 local parts={};for part in path:gmatch('[^.]+') do parts[#parts+1]=part end
 local parent=data
 for i=1,#parts-1 do
  if type(parent)~='table' then return end
  parent=parent[parts[i]]
 end
 if type(parent)=='table' then return parent,parts[#parts] end
end
local function revisionRow(a,row)
 local paths=revisionPaths[row.stream]
 local independent=row.independent;row.independent=nil
 if not paths then return nil end
 local stores=a.revisions or {};a.revisions=stores
 local old=stores[row.stream] or {count=0,fields={}}
 local nextState={count=old.count+1,fields={}}
 local keyframe=independent or old.count%32==0
 local refs={}
 for _,path in ipairs(paths) do
  local parent,key=pathParent(row.data,path)
  local value=parent and parent[key]
  if type(value)=='table' and next(value) then
   local prior=old.fields[path]
   if not keyframe and prior and equal(prior.value,value) then
    refs[path]=prior.sequence;parent[key]=nil;nextState.fields[path]=prior
   else nextState.fields[path]={sequence=row.sequence,value=value} end
  end
 end
 if next(refs) then row.revisionRefs=refs end
 return nextState
end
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
local function drop(a,name,n,event)
 a.dropped[name]=(a.dropped[name] or 0)+(n or 1)
 if event then a.droppedEvents[event]=(a.droppedEvents[event] or 0)+(n or 1) end
 if a.status~='FAILED' and a.status~='COMPLETED' then a.status='DEGRADED' end
end
function R.record(name,data,critical)
 local a=active
 if not a or a.closed or a.finishing or a.parkedBoot or not known[name] then return end
 a.sequence=a.sequence+1
 local event=name=='events' and type(data)=='table' and type(data.event)=='string' and data.event or nil
 if a.status=='FAILED' then drop(a,name,nil,event);return end
 -- Repetitive actuator diagnostics must not consume the bounded reserve
 -- for flight lifecycle, operator decisions, restart and runtime faults.
 local key=event and not event:match('^actuator%.') and 'lifecycle' or critical and 'critical' or 'normal'
 local q=a[key]
 if count(q)>=(key=='normal' and maxNormal or maxCritical) then drop(a,name,nil,event);return end
 local ok,row=pcall(snapshot,data)
 if not ok or row==nil then drop(a,name,nil,event);return end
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
 if name=='radar' and type(row.snapshot)=='table' then compactRadar(row.snapshot) end
 if name=='navigation' and type(row.mission)=='table' and type(row.replay)=='table' and type(row.replay.before)=='table' then
  local before=row.replay.before;local aliases={}
  -- The large arrival assessment and accumulated test results often match
  -- exactly. Encode each unchanged top-level field once, never across rows.
  for k,v in pairs(before) do
   if type(k)=='string' and row.mission[k]~=nil and equal(v,row.mission[k]) then aliases[#aliases+1]=k end
  end
  if #aliases>0 then
   table.sort(aliases);for _,k in ipairs(aliases) do before[k]=nil end
   row.replay.beforeFromMission=aliases
  end
 end
 if name=='control' and type(row.requested)=='table' and type(row.diagnostics)=='table' then
  local a=row.diagnostics.allocation
  if type(a)=='table' and type(a.motors)=='table' then
   local aliases={}
   for k,v in pairs(a.motors) do
    if type(k)=='string' and row.requested[k]~=nil and equal(v,row.requested[k]) then aliases[#aliases+1]=k end
   end
   if #aliases>0 then
    table.sort(aliases);for _,k in ipairs(aliases) do a.motors[k]=nil end
    if not next(a.motors) then a.motors=nil end
    if a.motors==nil and #aliases==3 and aliases[1]=='M1' and aliases[2]=='M2' and aliases[3]=='T1' then
     a.driveFromRequested=true
    else a.motorsFromRequested=aliases end
   end
  end
 end
 if name=='safety' and type(row.decision)=='table' then
  local d=row.decision;local intent=row.replay and row.replay.intent
  if row.goal~=nil and equal(row.goal,d.goal) then row.goal=nil;row.goalFromDecision=true end
  if intent and d.requestedGoal~=nil and equal(d.requestedGoal,intent.goal) then
   d.requestedGoal=nil;d.requestedGoalFromIntent=true
  end
 end
 push(q,{stream=name,flightId=a.flightId,sessionId=session,sequence=a.sequence,time=os.clock(),utc=utc(),data=row,independent=key~='normal' or nil})
 a.queuePeak[key]=math.max(a.queuePeak[key] or 0,count(q))
end
function R.event(name,data) R.record('events',{event=name,details=data},true) end
local function begin(id,plan,config,hardware,resume,parked,allowReplace)
 if type(id)~='string' or id=='' or (active and active.flightId==id) then return end
 session=session or tostring(os.getComputerID and os.getComputerID() or 0)..'-'..tostring(os.epoch and os.epoch('utc') or os.clock())
 active={flightId=id,plan=snapshot(plan),config=snapshot(config),hardware=snapshot(hardware),
  resume=resume,allowReplace=allowReplace==true and not parked,normal=queue(),critical=queue(),lifecycle=queue(),sequence=0,dropped={},droppedEvents={},queuePeak={},written={},status='STARTING',
  startedUtc=utc(),started=os.clock(),bytes=0,detailSegments={{index=0,bytes=0,written={}}},evicted={},evictedBytes=0,evictedSegments=0}
 active.gitCommit=bootCommit
 if resume then
  R.event('core.restart',{previousGitCommit='unknown',newGitCommit=bootCommit,newSessionId=session,bootUtc=bootUtc})
  active.restartRow=active.lifecycle.items[active.lifecycle.last]
 end
 R.event(resume and 'flight.resume_segment' or 'flight.departed',{plan=plan,gitCommit=bootCommit,coreBootUtc=bootUtc,buildId=C.buildId})
 -- A restart while docked records provenance only, not a new telemetry tail.
 if parked then
  active.parkedBoot=true;active.finishAt=os.clock();active.finishReason='ARRIVED'
  local test=plan and plan.testFlight
  if test and test.stage=='RETURN' then active.testOutcome={status=test.reason=='COMPLETE' and 'COMPLETED' or 'INTERRUPTED_RETURNED',reason=test.reason,campaign=test.campaign} end
 end
end
function R.begin(...) local ok,err=pcall(begin,...);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.finish(reason,id,testOutcome)
 local a=active;if not a or (id and a.flightId~=id) or a.closed or a.finishAt then return end
 a.finishAt=os.clock()+C.recorderPostFlightSeconds;a.finishReason=reason;a.testOutcome=testOutcome and snapshot(testOutcome) or nil
 R.event('flight.finish_requested',{reason=reason,testOutcome=a.testOutcome})
end
function R.cancelFinish(id,details)
 local a=active
 if a and (not id or a.flightId==id) and a.status~='FAILED' and a.finishReason=='ARRIVED' then
  local wasClosed=a.closed or false
  a.closed=false;a.finishing=false;a.parkedBoot=false;a.finishAt=nil;a.finishReason=nil;a.testOutcome=nil;a.endedUtc=nil
  if wasClosed then a.status=next(a.dropped) and 'DEGRADED' or 'ACTIVE' end
  R.event('flight.arrival_reopened',{previouslyClosed=wasClosed,correction=details});return true
 end
end
function R.sessionFor(id)
 if active and active.flightId==id then return session end
end
function R.status()
 local a=active
 if not a then return lastStatus or {status='IDLE'} end
 return {status=a.status,flightId=a.flightId,queued=count(a.normal)+count(a.critical)+count(a.lifecycle)+pendingCount(a),bytes=a.bytes,storagePaused=a.storagePaused or false,
  evicted=snapshot(a.evicted),evictedBytes=a.evictedBytes,evictedSegments=a.evictedSegments,
  dropped=snapshot(a.dropped),droppedEvents=snapshot(a.droppedEvents),queuePeak=snapshot(a.queuePeak),error=a.error,freeSpace=a.freeSpace and a.freeSpace<math.huge and a.freeSpace or nil,storage=snapshot(a.storage)}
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
 local m={formatVersion=1,format='jsonl',buildId=C.buildId,gitCommit=a.gitCommit,
  flightId=a.flightId,startedUtc=a.startedUtc,status=a.status,segments=a.segments,
  streams=streams,written=a.written,dropped=a.dropped,droppedEvents=a.droppedEvents,queuePeak=a.queuePeak,queuePeakSessionId=session,bytes=a.bytes,finishReason=a.finishReason,testOutcome=a.testOutcome,
  detailSegments=a.detailSegments,evicted=a.evicted,evictedBytes=a.evictedBytes,evictedSegments=a.evictedSegments,summary=a.summary,
  endedUtc=a.closed and (a.endedUtc or utc()) or nil,completed=a.closed or false,updatedUtc=utc(),error=a.error,storage=a.storage,storagePaused=a.storagePaused or false}
 return m
end
local function saveManifest(a,dir,writer)
 local p=dir..'/manifest.json';local tmp=p..'.tmp';local bak=p..'.bak'
 local data=json(manifest(a))
 if writer then writer(tmp,data)
 else
  -- The temporary file must fit without using checkpoint space. Once the
  -- old manifest is removed, growth must not eat the next-flight headroom.
  local free=fs.getFreeSpace(dir)
  if free~='unlimited' then
   local bytes=math.max(#data,minAllocation)
   local oldPath=fs.exists(p) and p or bak
   local old=fs.exists(oldPath) and math.max(fs.getSize(oldPath),minAllocation) or 0
   if type(free)~='number' or not (free>=reserve+bytes and bytes-old<=math.max(0,free-captureReserve)) then
    return false
   end
  end
  write(tmp,data)
 end
 if fs.exists(p) then if fs.exists(bak) then fs.delete(bak) end;fs.move(p,bak) end
 fs.move(tmp,p)
 if fs.exists(bak) then fs.delete(bak) end
 return true
end
local function promote()
 if fs.exists(latest) then
  if fs.exists(previous) then fs.delete(previous) end
  fs.move(latest,previous)
 end
 local ok,err=pcall(fs.move,staging,latest)
 if not ok then
  -- Keep the old recording at its usual path if promotion fails. If the
  -- mount no longer allows a move, recovery can still find it in previous.
  if not fs.exists(latest) and fs.exists(previous) then pcall(fs.move,previous,latest) end
  error(err)
 end
 if fs.exists(previous) then pcall(fs.delete,previous) end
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
local function schema()
 return {version=1,replayContextVersion=1,exactAliasesVersion=3,revisionRefsVersion=1,format='jsonl',time='seconds since Core session boot',utc='Unix milliseconds',unknown='omitted',streams=streams,units={pose='blocks, degrees, seconds, blocks/s, degrees/s',motors='RPM',burners='m3',radar='blocks',physics='API native mass and inertia',timing='seconds'}}
end
-- JSON object key order is not a property of the recorded values.
local function sameMetadata(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~='table' then return a==b end
 for k,v in pairs(a) do if not sameMetadata(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end
local function writeSegmentMetadata(a,dir,first,writer)
 local count=#a.segments
 local segment,prior=a.segments[count],a.segments[count-1]
 local suffix=first and '' or '-'..session
 segment.metadata={}
 for _,item in ipairs({{'configuration',a.config or {}},{'hardware',a.hardware or {}},{'schema',schema()}}) do
  local kind,value=item[1],item[2]
  local name=prior and type(prior.metadata)=='table' and prior.metadata[kind]
  if prior and a.gitCommit~='unknown' and a.gitCommit==prior.gitCommit
      and type(name)=='string' and (name==kind..'.json' or name:match('^'..kind..'%-[%w_.%-]+%.json$')) then
   local ok,recorded=pcall(readJSON,dir..'/'..name)
   if ok and sameMetadata(value,recorded) then segment.metadata[kind]=name end
  end
  if not segment.metadata[kind] then
   name=kind..suffix..'.json'
   local put=writer or write;put(dir..'/'..name,json(value))
   segment.metadata[kind]=name
  end
 end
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
  a.evicted=m.evicted or {};a.evictedBytes=m.evictedBytes or 0;a.evictedSegments=m.evictedSegments or 0;a.summary=m.summary
  if type(m.detailSegments)=='table' and #m.detailSegments>0 then a.detailSegments=m.detailSegments
  else
   local base={index=0,bytes=0,written={}}
   for _,name in ipairs(streams) do if name~='events' then
    local path=latest..'/'..name..'.jsonl';if fs.exists(path) then base.bytes=base.bytes+fs.getSize(path) end
    base.written[name]=a.written[name]
   end end
   a.detailSegments={base}
  end
  -- A committed manifest is authoritative. Remove only unreferenced detail
  -- files left by a crash after the manifest switch, never lifecycle events.
  if fs.list then
   local keep={};for _,seg in ipairs(a.detailSegments) do keep[seg.index]=true end
   for _,name in ipairs(fs.list(latest)) do
    local stream,idx=name:match('^([%w_]+)%-detail%-(%d+)%.jsonl
  if a.parkedBoot then a.endedUtc=m.endedUtc end
  for k,v in pairs(m.dropped or {}) do a.dropped[k]=(a.dropped[k] or 0)+v end
  for k,v in pairs(m.droppedEvents or {}) do a.droppedEvents[k]=(a.droppedEvents[k] or 0)+v end
  appendSegment(a,m)
  if next(a.dropped) then a.status='DEGRADED' else a.status='ACTIVE' end
  -- A new segment begins on a fresh line even after a truncated last write.
  for _,name in ipairs(streams) do
   local p=latest..'/'..detailName(name,a.detailSegments[#a.detailSegments].index)
   if fs.exists(p) then local h=assert(fs.open(p,'a'));h.writeLine('');h.close() end
  end
  writeSegmentMetadata(a,latest,false)
  assert(saveManifest(a,latest),'Not enough space to save resumed Recorder metadata')
 else
  -- Never destroy an unrelated latest recording simply because a checkpoint
  -- cannot be matched. A genuine new clearance is the only replacement trigger.
  assert(not a.resume or not fs.exists(latest) or a.allowReplace,'Restored flight does not match readable latest recording')
  if fs.exists(staging) then fs.delete(staging) end
  requireSpace(a,root,'stage_directory',reserve+minAllocation)
  fs.makeDir(staging)
  local function stageWrite(path,data)
   requireSpace(a,root,'stage_metadata',reserve+math.max(#data,minAllocation))
   write(path,data)
  end
  a.segments={};appendSegment(a,nil)
  if a.resume then drop(a,a.allowReplace and 'recording_start_interrupted' or 'unrecorded_before_migration') end
  if a.status=='STARTING' then a.status='ACTIVE' end
  stageWrite(staging..'/flight_plan.json',json(a.plan or {}))
  writeSegmentMetadata(a,staging,true,stageWrite)
  -- A complete candidate must exist before we touch the sole good recording.
  saveManifest(a,staging,stageWrite);promote()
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
-- Rotate only between complete encoded batches. The next batch starts with
-- independent keyframes. Commit the new index/counts before deleting files;
-- a restart can remove orphaned files without losing referenced evidence.
local function rotate(a)
 local old=a.detailSegments;local current=old[#old]
 if current.bytes<segmentBytes then return true end
 local segments=snapshot(old)
 local nextSegment={index=current.index+1,bytes=0,written={},pinned=current.pinNext or nil}
 segments[#segments+1]=nextSegment
 local removed
 if #segments>segmentLimit then
  local victim=1
  for i=1,#segments-1 do if not segments[i].pinned then victim=i;break end end
  removed=table.remove(segments,victim)
 end
 local oldWritten,oldEvicted,oldBytes,oldCount=a.written,a.evicted,a.evictedBytes,a.evictedSegments
 a.detailSegments=segments
 if removed then
  a.written=snapshot(a.written);a.evicted=snapshot(a.evicted)
  for n,count in pairs(removed.written) do
   a.written[n]=math.max(0,(a.written[n] or 0)-count)
   a.evicted[n]=(a.evicted[n] or 0)+count
  end
  a.evictedBytes=a.evictedBytes+removed.bytes;a.evictedSegments=a.evictedSegments+1
 end
 if not saveManifest(a,latest) then
  a.detailSegments=old;a.written=oldWritten;a.evicted=oldEvicted;a.evictedBytes=oldBytes;a.evictedSegments=oldCount
  return false
 end
 if removed then for _,n in ipairs(streams) do if n~='events' then
  local path=latest..'/'..detailName(n,removed.index);if fs.exists(path) then fs.delete(path) end
 end end end
 a.revisions={}
 return true
end
local function flush(a)
 if not a.pending and count(a.normal)+count(a.critical)+count(a.lifecycle)>0 and not rotate(a) then return false end
 if not hasSpace(a,'flush_reserve',captureReserve+1) then return false end
 local groups=a.pending
 if not groups then
  groups={};a.pending=groups
  for i=1,batchSize do
   local q,first
   for _,candidate in ipairs({a.normal,a.critical,a.lifecycle}) do
    local row=candidate.items[candidate.first]
    if row and (not first or row.sequence<first.sequence) then q,first=candidate,row end
   end
   if not q then break end
   local row=pop(q)
   local seg=a.detailSegments[#a.detailSegments]
   if row.stream=='events' then
    local event=row.data.event or ''
    if type(event)=='string' and (event:match('^safety%.') or event=='runtime.worker_failed' or event=='flight.no_progress') then
     seg.pinned=true;seg.pinNext=true
     local prev=a.detailSegments[#a.detailSegments-1];if prev then prev.pinned=true end
    end
   elseif row.stream=='pose' then
    local d=row.data;local summary=a.summary or {poseSamples=0,distance=0}
    summary.poseSamples=summary.poseSamples+1
    if type(d.speed)=='number' then summary.maxSpeed=math.max(summary.maxSpeed or 0,d.speed) end
    if type(d.x)=='number' and type(d.y)=='number' and type(d.z)=='number' then
     summary.minY=math.min(summary.minY or d.y,d.y);summary.maxY=math.max(summary.maxY or d.y,d.y)
     local prior=summary.lastPose
     if prior and prior.session==session and row.time>prior.time and row.time-prior.time<=1 then
      summary.distance=summary.distance+math.sqrt((d.x-prior.x)^2+(d.y-prior.y)^2+(d.z-prior.z)^2)
     end
     summary.lastPose={x=d.x,y=d.y,z=d.z,time=row.time,session=session}
    end
    a.summary=summary
   end
   local revision=revisionRow(a,row)
   local ok,line=pcall(json,row)
   if ok then
    if revision then a.revisions[row.stream]=revision end
    local g=groups[row.stream] or {};groups[row.stream]=g;g[#g+1]=line
   else drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
 end
 -- Events are written first; storage failure in a later stream cannot lose them.
 for _,name in ipairs({'events','safety','pose','control','motors','radar','navigation','arrival','motor_health','balloons','burners','physics','timing','bearings'}) do
  local g=groups[name]
  if g then
   local data=table.concat(g,'\n')..'\n'
   local seg=a.detailSegments[#a.detailSegments]
   local path=latest..'/'..detailName(name,seg.index)
   local bytes=fs.exists(path) and #data or math.max(#data,minAllocation)
   if not hasSpace(a,'append:'..name,bytes+captureReserve) then return false end
   local ok,err=pcall(function()
    local h=assert(fs.open(path,'a'))
    local written,why=pcall(h.write,data);local closed,closeWhy=pcall(h.close)
    assert(written,why);assert(closed,closeWhy)
   end)
   if not ok then error(err) end
   a.bytes=a.bytes+#data;a.written[name]=(a.written[name] or 0)+#g;groups[name]=nil
   if name~='events' then seg.bytes=seg.bytes+#data;seg.written[name]=(seg.written[name] or 0)+#g end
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
  if a.finishing and count(a.normal)+count(a.critical)+count(a.lifecycle)==0 then
   local prior=a.status
   a.status=next(a.dropped) and 'DEGRADED' or 'COMPLETED';a.closed=true;a.endedUtc=a.endedUtc or utc()
   if not saveManifest(a,latest) then a.status=prior;a.closed=false end
  else
   saveManifest(a,latest)
  end
 end)
 if not ok then
  a.status='FAILED';a.error=tostring(err);a.storagePaused=false
  for k,v in pairs(a.pending or {}) do drop(a,k,#v) end;a.pending=nil
  for _,q in ipairs({a.normal,a.critical,a.lifecycle}) do
   while count(q)>0 do local row=pop(q);drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
  if a.ready then pcall(saveManifest,a,latest) end
 end
end
function R.tick() local ok,err=pcall(tick);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.run() while true do R.tick();sleep(C.recorderFlushInterval) end end
return R
)
    if not stream then stream=name:match('^([%w_]+)%.jsonl
  if a.parkedBoot then a.endedUtc=m.endedUtc end
  for k,v in pairs(m.dropped or {}) do a.dropped[k]=(a.dropped[k] or 0)+v end
  for k,v in pairs(m.droppedEvents or {}) do a.droppedEvents[k]=(a.droppedEvents[k] or 0)+v end
  appendSegment(a,m)
  if next(a.dropped) then a.status='DEGRADED' else a.status='ACTIVE' end
  -- A new segment begins on a fresh line even after a truncated last write.
  for _,name in ipairs(streams) do
   local p=latest..'/'..name..'.jsonl'
   if fs.exists(p) then local h=assert(fs.open(p,'a'));h.writeLine('');h.close() end
  end
  writeSegmentMetadata(a,latest,false)
  assert(saveManifest(a,latest),'Not enough space to save resumed Recorder metadata')
 else
  -- Never destroy an unrelated latest recording simply because a checkpoint
  -- cannot be matched. A genuine new clearance is the only replacement trigger.
  assert(not a.resume or not fs.exists(latest) or a.allowReplace,'Restored flight does not match readable latest recording')
  if fs.exists(staging) then fs.delete(staging) end
  requireSpace(a,root,'stage_directory',reserve+minAllocation)
  fs.makeDir(staging)
  local function stageWrite(path,data)
   requireSpace(a,root,'stage_metadata',reserve+math.max(#data,minAllocation))
   write(path,data)
  end
  a.segments={};appendSegment(a,nil)
  if a.resume then drop(a,a.allowReplace and 'recording_start_interrupted' or 'unrecorded_before_migration') end
  if a.status=='STARTING' then a.status='ACTIVE' end
  stageWrite(staging..'/flight_plan.json',json(a.plan or {}))
  writeSegmentMetadata(a,staging,true,stageWrite)
  -- A complete candidate must exist before we touch the sole good recording.
  saveManifest(a,staging,stageWrite);promote()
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
 if not hasSpace(a,'flush_reserve',captureReserve+1) then return false end
 local groups=a.pending
 if not groups then
  groups={};a.pending=groups
  for i=1,batchSize do
   local q,first
   for _,candidate in ipairs({a.normal,a.critical,a.lifecycle}) do
    local row=candidate.items[candidate.first]
    if row and (not first or row.sequence<first.sequence) then q,first=candidate,row end
   end
   if not q then break end
   local row=pop(q)
   local revision=revisionRow(a,row)
   local ok,line=pcall(json,row)
   if ok then
    if revision then a.revisions[row.stream]=revision end
    local g=groups[row.stream] or {};groups[row.stream]=g;g[#g+1]=line
   else drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
 end
 -- Events are written first; storage failure in a later stream cannot lose them.
 for _,name in ipairs({'events','safety','pose','control','motors','radar','navigation','arrival','motor_health','balloons','burners','physics','timing','bearings'}) do
  local g=groups[name]
  if g then
   local data=table.concat(g,'\n')..'\n'
   local path=latest..'/'..name..'.jsonl'
   local bytes=fs.exists(path) and #data or math.max(#data,minAllocation)
   if not hasSpace(a,'append:'..name,bytes+captureReserve) then return false end
   local ok,err=pcall(function()
    local h=assert(fs.open(path,'a'))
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
  if a.finishing and count(a.normal)+count(a.critical)+count(a.lifecycle)==0 then
   local prior=a.status
   a.status=next(a.dropped) and 'DEGRADED' or 'COMPLETED';a.closed=true;a.endedUtc=a.endedUtc or utc()
   if not saveManifest(a,latest) then a.status=prior;a.closed=false end
  else
   saveManifest(a,latest)
  end
 end)
 if not ok then
  a.status='FAILED';a.error=tostring(err);a.storagePaused=false
  for k,v in pairs(a.pending or {}) do drop(a,k,#v) end;a.pending=nil
  for _,q in ipairs({a.normal,a.critical,a.lifecycle}) do
   while count(q)>0 do local row=pop(q);drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
  if a.ready then pcall(saveManifest,a,latest) end
 end
end
function R.tick() local ok,err=pcall(tick);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.run() while true do R.tick();sleep(C.recorderFlushInterval) end end
return R
);idx=0 end
    if stream and known[stream] and stream~='events' and not keep[tonumber(idx)] then fs.delete(latest..'/'..name) end
   end
  end
  if a.parkedBoot then a.endedUtc=m.endedUtc end
  for k,v in pairs(m.dropped or {}) do a.dropped[k]=(a.dropped[k] or 0)+v end
  for k,v in pairs(m.droppedEvents or {}) do a.droppedEvents[k]=(a.droppedEvents[k] or 0)+v end
  appendSegment(a,m)
  if next(a.dropped) then a.status='DEGRADED' else a.status='ACTIVE' end
  -- A new segment begins on a fresh line even after a truncated last write.
  for _,name in ipairs(streams) do
   local p=latest..'/'..name..'.jsonl'
   if fs.exists(p) then local h=assert(fs.open(p,'a'));h.writeLine('');h.close() end
  end
  writeSegmentMetadata(a,latest,false)
  assert(saveManifest(a,latest),'Not enough space to save resumed Recorder metadata')
 else
  -- Never destroy an unrelated latest recording simply because a checkpoint
  -- cannot be matched. A genuine new clearance is the only replacement trigger.
  assert(not a.resume or not fs.exists(latest) or a.allowReplace,'Restored flight does not match readable latest recording')
  if fs.exists(staging) then fs.delete(staging) end
  requireSpace(a,root,'stage_directory',reserve+minAllocation)
  fs.makeDir(staging)
  local function stageWrite(path,data)
   requireSpace(a,root,'stage_metadata',reserve+math.max(#data,minAllocation))
   write(path,data)
  end
  a.segments={};appendSegment(a,nil)
  if a.resume then drop(a,a.allowReplace and 'recording_start_interrupted' or 'unrecorded_before_migration') end
  if a.status=='STARTING' then a.status='ACTIVE' end
  stageWrite(staging..'/flight_plan.json',json(a.plan or {}))
  writeSegmentMetadata(a,staging,true,stageWrite)
  -- A complete candidate must exist before we touch the sole good recording.
  saveManifest(a,staging,stageWrite);promote()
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
 if not hasSpace(a,'flush_reserve',captureReserve+1) then return false end
 local groups=a.pending
 if not groups then
  groups={};a.pending=groups
  for i=1,batchSize do
   local q,first
   for _,candidate in ipairs({a.normal,a.critical,a.lifecycle}) do
    local row=candidate.items[candidate.first]
    if row and (not first or row.sequence<first.sequence) then q,first=candidate,row end
   end
   if not q then break end
   local row=pop(q)
   local revision=revisionRow(a,row)
   local ok,line=pcall(json,row)
   if ok then
    if revision then a.revisions[row.stream]=revision end
    local g=groups[row.stream] or {};groups[row.stream]=g;g[#g+1]=line
   else drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
 end
 -- Events are written first; storage failure in a later stream cannot lose them.
 for _,name in ipairs({'events','safety','pose','control','motors','radar','navigation','arrival','motor_health','balloons','burners','physics','timing','bearings'}) do
  local g=groups[name]
  if g then
   local data=table.concat(g,'\n')..'\n'
   local path=latest..'/'..name..'.jsonl'
   local bytes=fs.exists(path) and #data or math.max(#data,minAllocation)
   if not hasSpace(a,'append:'..name,bytes+captureReserve) then return false end
   local ok,err=pcall(function()
    local h=assert(fs.open(path,'a'))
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
  if a.finishing and count(a.normal)+count(a.critical)+count(a.lifecycle)==0 then
   local prior=a.status
   a.status=next(a.dropped) and 'DEGRADED' or 'COMPLETED';a.closed=true;a.endedUtc=a.endedUtc or utc()
   if not saveManifest(a,latest) then a.status=prior;a.closed=false end
  else
   saveManifest(a,latest)
  end
 end)
 if not ok then
  a.status='FAILED';a.error=tostring(err);a.storagePaused=false
  for k,v in pairs(a.pending or {}) do drop(a,k,#v) end;a.pending=nil
  for _,q in ipairs({a.normal,a.critical,a.lifecycle}) do
   while count(q)>0 do local row=pop(q);drop(a,row.stream,nil,row.stream=='events' and row.data.event or nil) end
  end
  if a.ready then pcall(saveManifest,a,latest) end
 end
end
function R.tick() local ok,err=pcall(tick);if not ok then lastStatus={status='FAILED',error=tostring(err)} end end
function R.run() while true do R.tick();sleep(C.recorderFlushInterval) end end
return R
