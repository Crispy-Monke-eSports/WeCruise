-- Desktop Lua 5.3+ only. Input is a bounded typed data stream, not code.
-- There are no peripheral APIs, filesystem writes or network sends here.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local A=require('domination_math')
local C=require('domination_config')
local E=require('domination_environment')
local G=require('domination_geometry')
local L=require('domination_arrival')
local V=require('domination_vertical')
local F=require('domination_control')
local P=require('domination_performance')
local Flight=require('domination_flight_manager');local Safety=require('domination_safety');local State=require('domination_state');local Gas=require('domination_balloons')
local function read(n)
 local s=io.stdin:read(n);assert(s and #s==n,'Truncated replay frame');return s
end
local function decode(raw)
 local at=1
 local function take(n)
  assert(n>=0 and at+n-1<=#raw,'Invalid replay length')
  local s=raw:sub(at,at+n-1);at=at+n;return s
 end
 local function u32() return (string.unpack('>I4',take(4))) end
 local function value(depth)
  assert(depth<=64,'Replay depth exceeded')
  local tag=take(1)
  if tag=='n' then return nil elseif tag=='t' then return true elseif tag=='f' then return false
  elseif tag=='d' then local x=string.unpack('>d',take(8));assert(A.finite(x),'Nonfinite replay value');return x
  elseif tag=='s' then return take(u32())
  elseif tag=='a' or tag=='o' then
   local n=u32();assert(n<=#raw-at+1,'Replay container length exceeded')
   local out={}
   for i=1,n do
    local k=i;if tag=='o' then k=value(depth+1);assert(type(k)=='string','Nonstring replay key') end
    out[k]=value(depth+1)
   end
   return out
  end
  error('Invalid replay tag')
 end
 local v=value(0);assert(at==#raw+1,'Trailing replay bytes');return v
end
local function copy(t)local v={};for k,x in pairs(t or {})do v[k]=x end;return v end
local counts,phases,errors={},{},{}
local function inc(t,k)t[k]=(t[k] or 0)+1 end
local function stats(t,k,v)
 if not A.finite(v) then return end
 local a=t[k] or {samples=0,mean=0,min=v,max=v};t[k]=a
 a.samples=a.samples+1;a.mean=a.mean+(v-a.mean)/a.samples;a.min=math.min(a.min,v);a.max=math.max(a.max,v)
end
local session,controller,poses,poseOrder,latest,radar,physics,brakeFactor,brakeUnavailable,mission,lastControl,routeGen
local radars,radarOrder;local replayResults={navigation={},safety={},gas={},continuousNavigation={}}
local chain,chainRef
local function reset()
 chain=nil;chainRef=nil
 controller=F.new();poses={};poseOrder={};radars={};radarOrder={};latest=nil;radar=nil;physics=nil;brakeFactor=nil;brakeUnavailable=nil;mission=nil;lastControl=nil;routeGen=nil
end
local function bucket()
 local name=mission and mission.phase or 'UNKNOWN'
 if type(name)~='string' then name='UNKNOWN' end
 phases[name]=phases[name] or {counts={},measurements={}}
 return phases[name]
end
local function current(p)
 local s=copy(p);s.physics=physics;s.brakeFactor=brakeFactor;s.brakeUnavailable=brakeUnavailable
 if radar then
  s.radar=copy(radar)
  local low=G.lowest(s)
  if low and s.radar.surfaceWorldY then s.radar.surfaceRefY=s.radar.surfaceWorldY-low;s.radar.clearance=s.y-s.radar.surfaceRefY end
 end
 return s
end
local function validPose(p)
 if type(p)~='table' or p.poseValid==false or not G.validPose(p) then return false end
 for _,k in ipairs({'time','x','y','z','heading','tilt','pitch','roll','rate','pitchRate','rollRate','yawRate','speed','vxWorld','vyWorld','vzWorld','dt'}) do if not A.finite(p[k]) then return false end end
 return p.dt>0 and p.dt<=1
end
-- Exact recorded revisions, never the pose latest at record publication.
-- Use the current geometry projected from the recorded raw radar observations.
local function replayPose(ref)
 if type(ref)~='table' then return nil,'pose reference missing' end
 local p=poses[ref.poseRevision]
 if not p or p.time~=ref.poseTime then return nil,'source pose missing' end
 local s=copy(p)
 for _,k in ipairs({'poseValid','sensorRevision','performanceRevision','physics','brakeFactor','brakeUnavailable','braking','liftReserve','liftGeneration'}) do s[k]=ref[k] end
 s.radarRevision=ref.radarRevision;s.radar=nil
 if ref.radarRevision~=nil then
  local r=radars[ref.radarRevision]
  if not r then return nil,'source radar missing' end
  s.radar=copy(r)
  local low=G.lowest(s)
  if low and r.surfaceWorldY then s.radar.surfaceRefY=r.surfaceWorldY-low end
  if A.finite(s.radar.surfaceRefY) then s.radar.clearance=s.y-s.radar.surfaceRefY end
 end
 return s
end
-- First differing field, stable key order, finite numeric tolerance.
-- Recorder omits nonfinite values, so do not equate an omitted value with zero.
local function difference(a,b,path)
 if type(a)=='number' and not A.finite(a) then a=nil end
 if type(b)=='number' and not A.finite(b) then b=nil end
 if type(a)~=type(b) then return path end
 if type(a)=='number' then if math.abs(a-b)>1e-8*math.max(1,math.abs(a),math.abs(b)) then return path end
 elseif type(a)=='table' then
  local keys={};for k in pairs(a)do keys[k]=true end;for k in pairs(b)do keys[k]=true end
  local ordered={};for k in pairs(keys)do ordered[#ordered+1]=k end
  table.sort(ordered,function(x,y)return tostring(x)<tostring(y)end)
  for _,k in ipairs(ordered)do local d=difference(a[k],b[k],path..'.'..tostring(k));if d then return d end end
 elseif a~=b then return path end
end
local function clearChain() chain=nil;chainRef=nil end
local function anchorFlight(ref)
 local f=Flight.new(ref.before,nil,ref.faultReason)
 f.progressWatch=State.copy(ref.progressWatch)
 f.generation=ref.generation;f.bootResume=ref.bootResume==true;f.holdPending=ref.holdPending==true;f.faultLatched=ref.faultLatched==true
 return f
end
local function evaluated(kind,row,ref)
 local results=replayResults[kind]
 local function skip(why) inc(results,why);if kind=='navigation' then clearChain() end end
 if type(ref)~='table' or ref.version~=1 then skip('contextMissing');return end
 local s,why=replayPose(ref.pose)
 if not s then skip(why);return end
 if not A.finite(ref.now) then skip('clockMissing');return end
 local delta
 if kind=='navigation' then
  if type(ref.before)~='table' or type(ref.after)~='table' or not A.finite(ref.generation) then skip('missionContextMissing');return end
  local function step(f)
   local goal,_,proposal=f:step(s,ref.gas,ref.diag,ref.now,function()return ref.searchUtc end)
   return difference(f:view(),ref.after,'mission') or difference(goal,ref.goal,'goal') or (ref.proposal and difference(proposal,ref.proposal,'proposal')) or difference(f.generation,ref.afterGeneration,'generation')
  end
  local f=anchorFlight(ref);delta=step(f)
  -- A second replay follows its own computed mission state across contiguous
  -- recorded navigation cycles. Only re-anchor at an explicit gap or an
  -- externally changed recorded draft/authority. Never invent an operator
  -- command or sensor-recovery transition to bridge a missing row.
  local cr=replayResults.continuousNavigation
  if not A.finite(ref.ordinal) then clearChain();inc(cr,'ordinalMissing')
  else
   local same=chainRef and ref.ordinal==chainRef.ordinal+1 and ref.generation==chainRef.afterGeneration
    and not difference(chainRef.after,ref.before,'mission') and chainRef.bootResume==ref.bootResume
    and chainRef.holdPending==ref.holdPending and chainRef.faultLatched==ref.faultLatched
   local chainDelta
   if same and chain then chainDelta=step(chain);inc(cr,'continued')
   else
    if chainRef then inc(cr,ref.ordinal~=chainRef.ordinal+1 and 'gapAnchors' or 'externalChangeAnchors') end
    inc(cr,'anchors');chain=f;chainDelta=delta
   end
   chainRef=ref;inc(cr,'evaluated')
   if chainDelta then inc(cr,'different');cr.firstDifference=cr.firstDifference or (row.sessionId..':'..tostring(row.sequence)..' '..chainDelta)
   else inc(cr,'matching') end
  end
 elseif kind=='gas' then
  if type(ref.state)~='table' or type(ref.state.zones)~='table' or type(ref.goal)~='table' or not A.finite(ref.dt) or ref.dt<.05 or ref.dt>3 then skip('gasContextMissing');return end
  local targets,plan=Gas.plan(State.copy(ref.state),s,State.copy(ref.goal),ref.diag,State.copy(ref.previous),ref.dt)
  if targets then
   local count=0
   for name,rpm in pairs(targets) do assert(Gas.lookup[name] and A.finite(rpm) and rpm%1==0 and rpm>=0 and rpm<=C.gasMax,'Replay burner target limit');count=count+1 end
   assert(count==C.burnerCount,'Replay burner target count')
   results.targetCount=(results.targetCount or 0)+count
  end
  delta=difference(targets,ref.targets,'targets') or difference(plan,row.data.plan,'plan')
 else
  if type(ref.context)~='table' or type(row.data.decision)~='table' then inc(results,'safetyContextMissing');return end
  local sv=Safety.new();local _,actual=sv:evaluate(s,ref.intent,ref.context,ref.now)
  -- The monotonically increasing diagnostic revision is not a policy input.
  local expected=copy(row.data.decision);expected.revision=nil;actual.revision=nil
  delta=difference(actual,expected,'decision')
 end
 inc(results,'evaluated')
 if delta then
  inc(results,'different');results.firstDifference=results.firstDifference or (row.sessionId..':'..tostring(row.sequence)..' '..delta)
 else inc(results,'matching') end
end
local function process(row)
 local d=row.data;local stream=row.stream
 if session~=row.sessionId then reset();session=row.sessionId;inc(counts,'sessions') end
 inc(counts,'input:'..stream)
 if stream=='pose' then
  if validPose(d) and A.finite(d.poseRevision) then
   latest=d;poses[d.poseRevision]=d;poseOrder[#poseOrder+1]=d.poseRevision
   if #poseOrder>128 then local old=table.remove(poseOrder,1);poses[old]=nil end
  else latest=nil;inc(counts,'invalidPose') end
 elseif stream=='physics' then
  physics=d.physics;brakeFactor=d.brakeFactor;brakeUnavailable=d.brakeUnavailable
 elseif stream=='radar' then
  if d.discarded then inc(counts,'recordedRadarDiscarded');return end
  local p=poses[d.poseRevision]
  if not p or p.time~=d.poseTime then radar=nil;inc(counts,'radarSourcePoseMissing');return end
  if not next(d.rows or {}) then radar=nil;inc(counts,'radarRowsMissing');return end
  radar=E.project(p,d.rows);radar.generation=d.generation;radar.poseRevision=d.poseRevision;radar.time=d.poseTime
  if d.downSource then
   local src=poses[d.downSource.poseRevision]
   if not src then for _,q in pairs(poses) do if q.time==d.downSource.time then src=q;break end end end
   if src and src.time==d.downSource.time then
    local down=E.project(src,d.rows)
    radar.downSource={time=src.time,x=src.x,y=src.y,z=src.z,q=src.q,lowest=down.lowest,poseRevision=src.poseRevision}
    for _,k in ipairs({'ready','kind','surfaceRefY','surfaceWorldY','clearance','measured','range','localClearance','hullProfileId','limitingRadar','localLimitingRadar','down0Distance','downReadings'}) do radar[k]=down[k] end
    if radar.groups and down.groups then radar.groups.down=down.groups.down end
    for n in pairs(G.layout) do if n:match('^down_') then radar.readings[n]=down.readings and down.readings[n];radar.hits[n]=down.hits and down.hits[n] end end
    if p.time-src.time>1 then radar.ready=false;radar.kind='DOWN RADAR STALE';radar.clearance=nil;radar.surfaceRefY=nil;radar.localClearance=nil end
   else
    radar.downSource=d.downSource;radar.ready=false;radar.kind='DOWN RADAR STALE';radar.clearance=nil;radar.surfaceRefY=nil;radar.localClearance=nil;radar.groups.down=nil
    inc(counts,'downSourcePoseMissing')
   end
  end
  radar.radarRevision=d.radarRevision;radar.measurementStarted=d.measurementStarted;radar.measurementFinished=d.measurementFinished
  radar.localMemory=d.localMemory
  if A.finite(d.radarRevision) then
   radars[d.radarRevision]=radar;radarOrder[#radarOrder+1]=d.radarRevision
   if #radarOrder>128 then radars[table.remove(radarOrder,1)]=nil end
  end
  inc(counts,'radarReprojected')
  local b=bucket();if radar.kind~=d.referenceKind then inc(b.counts,'radarKindChanged') end
  if A.finite(radar.clearance) and A.finite(d.referenceClearance) then stats(b.measurements,'clearanceDelta',radar.clearance-d.referenceClearance) end
 elseif stream=='balloons' then
  evaluated('gas',row,d.replay)
 elseif stream=='safety' then
  evaluated('safety',row,d.replay)
 elseif stream=='navigation' then
  evaluated('navigation',row,d.replay)
  if routeGen and d.generation~=routeGen then controller=F.new();lastControl=nil;inc(counts,'controllerResetGeneration') end
  if radar and radar.generation~=d.generation then radar=nil end
  routeGen=d.generation;mission=d
  if latest and type(d.target)=='table' and A.finite(d.heading) and (d.phase=='ALIGN' or d.phase=='DESCEND' or d.phase=='ARRIVED' or d.phase=='WAIT_CAPTAIN_DECISION') then
   local s=current(latest)
   local a=L.assess(s,d.target,d.heading,s.time);local b=bucket()
   inc(counts,'arrivalReevaluated');inc(b.counts,'arrival:'..a.assessmentStatus)
   if d.referenceAssessment and d.referenceAssessment~=a.assessmentStatus then inc(b.counts,'arrivalAssessmentChanged') end
   stats(b.measurements,'approvedArrivalY',a.approvedArrivalY)
  end
 elseif stream=='control' then
  local b=bucket()
  -- Use exact recorded control pose, never a future sample. Missing input
  -- resets the controller rather than pretending its integrators advanced.
  if not latest or latest.time~=d.time or not validPose(latest) then
   controller=F.new();lastControl=nil;inc(counts,'controlPoseMissing');return
  end
  if not radar or radar.time>latest.time or latest.time-radar.time>1 or not P.physics(current(latest)) then
   controller=F.new();lastControl=nil;inc(counts,'controlRadarOrPhysicsMissing');return
  end
  if type(d.health)~='table' or (d.goal~=nil and type(d.goal)~='table') then
   controller=F.new();lastControl=nil;inc(counts,'controlContextMissing');return
  end
  if lastControl and (latest.time<=lastControl or latest.time-lastControl>1) then controller=F.new();inc(counts,'controllerResetGap') end
  lastControl=latest.time
  local s=current(latest);local goal=d.goal
  if d.braking then s.braking=d.braking
  elseif not s.braking then
   -- For older rows use only health/headroom/learning recorded with this
   -- command. Never assign a later model to an earlier navigation decision.
   local old=d.health.flightModel and d.health.flightModel.brake
   if A.finite(old) or d.health.stressCaps or d.health.kinetic or d.health.availability or d.health.degraded
    or d.health.blockDrive or d.health.gyroFault then
    s.braking=P.brakingEnvelope(d.health,old,false,d.health.degraded)
    s.braking.legacy=true
   end
  end
  local out,diag=F.step(controller,s,goal,d.health)
  inc(counts,'controlReplayed');inc(b.counts,'controlReplayed')
  for _,motor in ipairs({'M1','M2','T1','S1','S2','S3','S4'}) do
   local v=out[motor];assert(A.finite(v) and v%1==0 and math.abs(v)<=256,'Replay motor hard limit')
   local old=d.requested and d.requested[motor]
   stats(b.measurements,motor..':newRPM',v)
   if A.finite(old) then stats(b.measurements,motor..':recordedRPM',old);stats(b.measurements,motor..':deltaRPM',v-old) end
  end
  for _,name in ipairs({'speedGoal','driveCap','appliedMain','desiredV','collective','radarSpeedLimit'}) do
   stats(b.measurements,name..':new',diag[name])
   local old=d.diagnostics and d.diagnostics[name]
   if A.finite(old) then stats(b.measurements,name..':recorded',old) end
  end
  if diag.radarHold then inc(b.counts,'newRadarHold') end
  if d.diagnostics and d.diagnostics.radarHold then inc(b.counts,'recordedRadarHold') end
 end
end
-- Minimal JSON output for the fixed report schema. Strings are escaped,
-- never inserted into executable code. Sort keys for deterministic reports.
local function quote(s)
 return '"'..s:gsub('[%z\1-\31\\"]',function(c)
  if c=='"' then return '\\"' elseif c=='\\' then return '\\\\' end
  return string.format('\\u%04x',c:byte())
 end)..'"'
end
local function json(v)
 local t=type(v)
 if t=='string' then return quote(v) elseif t=='number' then assert(A.finite(v));return string.format('%.17g',v)
 elseif t=='boolean' then return tostring(v) elseif t=='nil' then return 'null' end
 local keys={};for k in pairs(v)do keys[#keys+1]=k end;table.sort(keys)
 local parts={};for _,k in ipairs(keys)do parts[#parts+1]=quote(k)..':'..json(v[k]) end
 return '{'..table.concat(parts,',')..'}'
end
while true do
 local prefix=io.stdin:read(4);if not prefix then break end
 assert(#prefix==4,'Truncated replay prefix')
 local n=string.unpack('>I4',prefix);assert(n>0 and n<=8388608,'Replay frame too large')
 local row=decode(read(n));assert(type(row)=='table' and type(row.stream)=='string' and type(row.data)=='table')
 local ok,why=pcall(process,row)
 if not ok then
  inc(counts,'evaluationErrors')
  if #errors<10 then errors[#errors+1]=row.stream..':'..tostring(row.sequence)..': '..tostring(why) end
  controller=F.new();lastControl=nil
  if row.stream=='radar' then radar=nil end
  if row.stream=='navigation' then clearChain() end
 end
end
local errorExamples={};for i,v in ipairs(errors)do errorExamples[tostring(i)]=v end
io.write(json({counts=counts,phases=phases,policyReplay=replayResults,errorExamples=errorExamples})..'\n')
