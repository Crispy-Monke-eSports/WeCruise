-- Single replaceable checkpoint. Never executes saved data or restores motor commands.
-- wecruise-checkpoint-readable: 1,2
-- wecruise-checkpoint-write: 2
local A=require('domination_math')
local C=require('domination_config')
local M=require('domination_mission');local Search=require('domination_site_search');local Test=require('domination_test_flight')
local X={path='/data/blackbox.txt',version=2};local State=require('domination_state')
local phases={STANDBY=true,WAIT_CLEARANCE=true,HOLD=true,FAULT=true,DEPART=true,REALIGN=true,CRUISE=true,ALT_HOLD=true,ALIGN=true,SEARCH_SITE=true,WAIT_CAPTAIN_DECISION=true,DESCEND=true,ARRIVED=true}
local active={DEPART=true,REALIGN=true,CRUISE=true,ALT_HOLD=true,ALIGN=true,SEARCH_SITE=true,WAIT_CAPTAIN_DECISION=true,DESCEND=true,ARRIVED=true}
local Events=require('domination_flight_events')
local function pose(p)
 if type(p)~='table' or not A.finite(p.x) or not A.finite(p.y) or not A.finite(p.z) or not A.finite(p.heading) or math.abs(p.x)>30000000 or math.abs(p.z)>30000000 then return nil end
 return {x=p.x,y=p.y,z=p.z,heading=p.heading}
end
function X.migrate(raw)
 if type(raw)~='table' then return nil,'Invalid checkpoint object' end
 if raw.schema~=1 and raw.schema~=X.version then return nil,'Unsupported checkpoint schema '..tostring(raw.schema) end
 local d=State.copy(raw)
 if d.schema==1 then
  d.schema=X.version
  if d.flightId then d.planRevision=d.planRevision or 1 end
  if d.authorized==true and d.destination then
   d.originalTarget=d.originalTarget or State.copy(d.destination)
   if not d.recordingPending then d.recorderFlightId=d.flightId end
  elseif d.pending then d.originalTarget=d.originalTarget or State.copy(d.pending) end
  d.authorized=d.authorized==true
 end
 return d
end
local function valid(d)
 if type(d)~='table' or d.schema~=X.version or not phases[d.resumePhase] or (d.phase~=d.resumePhase and d.phase~='SENSOR_RECOVERY') then return nil,'Invalid blackbox schema or phase' end
 if type(d.authorized)~='boolean' then return nil,'Invalid authorization flag' end
 if type(d.announcementsEnabled)~='boolean' or type(d.announcements)~='table' then return nil,'Invalid blackbox audio state' end
 local p=d.resumePhase
 if d.departureMode~=nil and (d.departureMode~='direct' or not active[p]) then return nil,'Invalid departure mode' end
 local m=M.new();m.phase=p;m.message=type(d.message)=='string' and d.message or p
 if d.hold~=nil then m.hold=pose(d.hold);if not m.hold then return nil,'Invalid hold pose' end end
 if d.pending~=nil then m.pending=M.validate(d.pending);if not m.pending or (p~='WAIT_CLEARANCE' and p~='FAULT') then return nil,'Invalid pending plan' end end
 if p=='WAIT_CLEARANCE' and not m.pending then return nil,'Pending plan missing' end
 if m.pending then
  m.originalTarget=M.validate(d.originalTarget or d.pending)
  if not m.originalTarget or m.originalTarget.x~=m.pending.x or m.originalTarget.z~=m.pending.z or m.originalTarget.clearance~=m.pending.clearance or m.originalTarget.heading~=m.pending.heading then return nil,'Invalid pending original target' end
 end
 if active[p] then
  m.dest=M.validate(d.destination);m.depart=pose(d.depart)
  if not m.dest or not m.depart or m.pending or d.authorized~=true or not A.finite(d.arrivalHeading) or not A.finite(d.departY) or d.departY<C.minY or d.departY>C.guardY or not A.finite(d.distanceTotal) or d.distanceTotal<0 or not A.finite(d.elapsed) or d.elapsed<0 then return nil,'Invalid authorized flight' end
  if d.effectiveCruiseY~=nil then if not A.finite(d.effectiveCruiseY) or d.effectiveCruiseY<C.minY or d.effectiveCruiseY>C.guardY then return nil,'Invalid effective cruise altitude' end;m.effectiveCruiseY=d.effectiveCruiseY end
  if d.avoidAttempts~=nil then if not A.finite(d.avoidAttempts) or d.avoidAttempts<0 or d.avoidAttempts%1~=0 or d.avoidAttempts>C.avoidMaxAttempts then return nil,'Invalid detour attempts' end;m.avoidAttempts=d.avoidAttempts end
  if d.avoidBlocked~=nil then if type(d.avoidBlocked)~='boolean' then return nil,'Invalid detour latch' end;m.avoidBlocked=d.avoidBlocked end
  m.originalTarget=M.validate(d.originalTarget)
  if not m.originalTarget then return nil,'Invalid original target' end
  if d.arrivalDecisionSerial~=nil then
   if not A.finite(d.arrivalDecisionSerial) or d.arrivalDecisionSerial<1 or d.arrivalDecisionSerial%1~=0 then return nil,'Invalid arrival decision serial' end
   m.arrivalDecisionSerial=d.arrivalDecisionSerial
  end
  if p=='WAIT_CAPTAIN_DECISION' then
   if type(d.arrivalDecisionId)~='string' or #d.arrivalDecisionId>140 or not m.arrivalDecisionSerial then return nil,'Missing arrival decision' end
   m.arrivalDecisionId=d.arrivalDecisionId
  end
  if d.localManeuver~=nil and type(d.localManeuver)~='boolean' then return nil,'Invalid local maneuver state' end
  m.localManeuver=d.localManeuver
  if d.balloonCruise~=nil and d.balloonCruise~='FILL' and d.balloonCruise~='CRUISE' then return nil,'Invalid balloon cruise state' end
  m.balloonCruise=d.balloonCruise
  if d.dynamicCruise~=nil and type(d.dynamicCruise)~='boolean' then return nil,'Invalid dynamic cruise state' end
  m.dynamicCruise=d.dynamicCruise
   if d.approachTransitY~=nil then
    if not A.finite(d.approachTransitY) or d.approachTransitY<C.minY or d.approachTransitY>C.guardY then return nil,'Invalid transit approach altitude' end
    m.approachTransitY=d.approachTransitY
   end
  if d.testFlight~=nil then
   if not Test.valid(d.testFlight) or m.originalTarget.x~=433 or m.originalTarget.z~=63 or m.originalTarget.clearance~=1 then return nil,'Invalid test mission' end
   m.testFlight=d.testFlight
   if d.testElapsed~=nil then
    if not A.finite(d.testElapsed) or d.testElapsed<0 then return nil,'Invalid test elapsed time' end
    m.savedTestElapsed=d.testElapsed
   else
    m.savedTestElapsed=math.max(0,d.testFlight.stageSince-d.testFlight.started)
   end
  end
  if d.recordingStarted~=nil and type(d.recordingStarted)~='boolean' then return nil,'Invalid recording start state' end
  if d.recordingPending~=nil and type(d.recordingPending)~='boolean' then return nil,'Invalid recording pending state' end
  if d.recordingPending then if d.recordingStarted then return nil,'Conflicting recording flags' end;m.recordingStarted=false else m.recordingStarted=d.recordingStarted end
  m.departY=d.departY;m.arrivalHeading=d.arrivalHeading;m.distanceTotal=d.distanceTotal
  if d.siteSearch~=nil then if not Search.valid(d.siteSearch,m) then return nil,'Invalid site search authorization' end;m.siteSearch=d.siteSearch end
  if p=='SEARCH_SITE' and not m.siteSearch then return nil,'Missing site search authorization' end
  m.savedElapsed=d.elapsed;m.savedArrived=d.arrived==true or p=='ARRIVED';m.returning=d.returning==true or (m.savedArrived and p~='ARRIVED')
  if d.arrivalY~=nil then if not A.finite(d.arrivalY) or d.arrivalY<C.minY or d.arrivalY>C.guardY then return nil,'Invalid arrival altitude' end;m.arrivalY=d.arrivalY end
 elseif d.destination~=nil or d.authorized or d.testFlight~=nil or d.siteSearch~=nil or d.recorderFlightId~=nil or d.recordingStarted or d.recordingPending then return nil,'Unauthorized destination or recorder authority in blackbox' end
 if m.dest or m.pending then
  if type(d.flightId)~='string' or #d.flightId==0 or #d.flightId>100 then return nil,'Invalid flight ID' end
  if not A.finite(d.planRevision) or d.planRevision<1 or d.planRevision%1~=0 then return nil,'Invalid plan revision' end
  if m.dest then
   if m.recordingStarted==false then
    if d.recorderFlightId~=nil then return nil,'Recorder assigned before start' end
   elseif d.recorderFlightId~=d.flightId then return nil,'Recorder flight identity mismatch' end
  end
  if d.departureMode~=nil then
   if d.departureMode~='direct' or not m.dest then return nil,'Invalid departure mode' end
   m.departureMode=d.departureMode
  end
  m.flightId=d.flightId;m.planRevision=d.planRevision;m.announcements={};local seen={}
  local n=#d.announcements
  if n>Events.maxAnnouncements then return nil,'Invalid announcement ledger' end
  for i,e in pairs(d.announcements) do
   if type(i)~='number' or i%1~=0 or i<1 or i>n or not Events.validName(e) then return nil,'Invalid announcement ledger' end
   seen[e]=true;m.announcements[i]=e
  end
  for i=1,n do if not m.announcements[i] then return nil,'Invalid announcement ledger' end end
  if not seen.before_departure then return nil,'Missing plan event' end
  if m.returning and not m.savedArrived then return nil,'Return without completed arrival' end
  if m.savedArrived and not seen.arrival then return nil,'Missing arrival event' end
 end
 if p=='FAULT' and type(d.faultReason)~='string' then return nil,'Missing fault reason' end
 if p~='FAULT' and d.faultReason~=nil then return nil,'Fault reason outside fault phase' end
 if d.suspended~=nil then
  if (p~='FAULT' and p~='HOLD') or type(d.suspended)~='table' or d.suspended.suspended~=nil then return nil,'Invalid interrupted flight' end
  local prior=valid(d.suspended);if not prior or not (prior.dest or prior.pending) then return nil,'Invalid interrupted flight' end
  m.suspended=d.suspended
 end
 return m
end
X.restore=valid
function X.snapshot(m,enabled,recovering,fault,now)
 local elapsed=m.savedElapsed or (m.started and math.max(0,(m.arrivedAt or now)-m.started)) or 0
 local events={};for i,e in ipairs(m.announcements or {}) do events[i]=e end
 return {schema=X.version,phase=recovering and not fault and 'SENSOR_RECOVERY' or m.phase,resumePhase=m.phase,message=m.message,
  testFlight=m.dest and m.testFlight or nil,testElapsed=m.dest and m.testFlight and (m.savedTestElapsed or math.max(0,now-m.testFlight.started)) or nil,siteSearch=m.dest and m.siteSearch or nil,originalTarget=(m.dest or m.pending) and (m.originalTarget or m.dest or m.pending) or nil,
  recorderFlightId=m.dest and m.recordingStarted~=false and m.flightId or nil,arrivalDecisionId=m.arrivalDecisionId,arrivalDecisionSerial=m.arrivalDecisionSerial,
  recordingStarted=m.dest and m.recordingStarted==true or nil,recordingPending=m.dest~=nil and m.recordingStarted==false or nil,
  departureMode=m.dest and m.departureMode or nil,destination=m.dest,pending=m.pending,authorized=m.dest~=nil,flightId=m.flightId,planRevision=m.flightId and (m.planRevision or 1) or nil,depart=m.dest and m.depart or nil,departY=m.dest and m.departY or nil,
  avoidAttempts=m.dest and m.avoidAttempts or nil,avoidBlocked=m.dest and m.avoidBlocked or nil,
  balloonCruise=m.dest and m.balloonCruise or nil,localManeuver=m.dest and m.localManeuver or nil,dynamicCruise=m.dest and m.dynamicCruise or nil,approachTransitY=m.dest and m.approachTransitY or nil,effectiveCruiseY=m.dest and m.effectiveCruiseY or nil,arrivalHeading=m.dest and m.arrivalHeading or nil,arrivalY=m.dest and m.arrivalY or nil,distanceTotal=m.dest and m.distanceTotal or nil,
  hold=m.hold,elapsed=elapsed,arrived=m.savedArrived or m.arrivedAt~=nil,returning=m.returning==true,announcements=events,announcementsEnabled=enabled,faultReason=fault,
  suspended=m.suspended,updatedUtc=os.epoch and os.epoch('utc') or nil}
end
function X.key(d)
 return table.concat({tostring(d.schema),d.phase,d.resumePhase,d.testFlight and (d.testFlight.stage..':'..d.testFlight.index..':'..tostring(d.testFlight.journalRevision or 0)) or '',d.siteSearch and table.concat({d.siteSearch.stage,d.siteSearch.index,tostring(d.siteSearch.y),d.siteSearch.deadline},':') or '',d.flightId or '',d.arrivalDecisionId or '',tostring(d.arrivalDecisionSerial),tostring(d.planRevision or (d.flightId and 1)),tostring(d.authorized),tostring(d.departureMode),tostring(d.recordingStarted),tostring(d.recordingPending),tostring(d.announcementsEnabled),table.concat(d.announcements,','),d.faultReason or '',d.suspended and X.key(d.suspended) or '',tostring(d.returning),tostring(d.effectiveCruiseY),tostring(d.localManeuver),tostring(d.balloonCruise),tostring(d.dynamicCruise),tostring(d.approachTransitY),tostring(d.departY),tostring(d.avoidAttempts),tostring(d.avoidBlocked),d.hold and table.concat({d.hold.x,d.hold.y,d.hold.z,d.hold.heading},',') or ''},'|')
end
local function read(path)
 local f=assert(fs.open(path,'r'),'Cannot open '..path);local raw=f.readAll();f.close()
 assert(type(raw)=='string' and #raw<=32768,'Invalid checkpoint length')
 local rawData=textutils.unserialize(raw);local d,why=X.migrate(rawData);assert(d,why)
 local m,err=valid(d);assert(m,err);return rawData,m
end
function X.load()
 local ok,d,m=pcall(function()
  for _,suffix in ipairs({'.pending','.tmp','.bak','.invalid'}) do assert(not fs.exists(X.path..suffix),'Interrupted blackbox update; manual review required: '..suffix) end
  if fs.exists(X.path) then return read(X.path) end

 end)
 if not ok then return nil,nil,tostring(d) end
 return d,m,nil
end
local function serializable(v,ancestors)
 if type(v)~='table' then return v end
 ancestors=ancestors or {}
 assert(not ancestors[v],'Cyclic checkpoint table')
 ancestors[v]=true
 local out={}
 for k,value in pairs(v) do
  assert(type(k)=='string' or type(k)=='number' or type(k)=='boolean','Unsupported checkpoint key')
  out[k]=serializable(value,ancestors)
 end
 ancestors[v]=nil
 return out
end
function X.save(d,confirm)
 local ok,result=pcall(function()
  local m,invalid=valid(d);assert(m,'Refusing invalid checkpoint: '..tostring(invalid))
  local encoded=textutils.serialize(serializable(d))
  assert(#encoded<=32768,'Invalid checkpoint length')
  fs.makeDir('/data')
  local tmp,bak=X.path..'.tmp',X.path..'.bak'
  local mark=assert(fs.open(X.path..'.pending','w'),'Cannot mark checkpoint update');mark.write('Update in progress');mark.close()
  if fs.exists(tmp) then fs.delete(tmp) end
  local f=assert(fs.open(tmp,'w'),'Cannot write blackbox');f.write(encoded);f.close();read(tmp)
  if fs.exists(bak) then fs.delete(bak) end
  if fs.exists(X.path) then fs.move(X.path,bak) end
  fs.move(tmp,X.path)
  if fs.exists(bak) then fs.delete(bak) end
  if confirm and not confirm() then return false end
  fs.delete(X.path..'.pending')
  return true
 end)
 if not ok then
  pcall(function()
   if not fs.exists(X.path..'.pending') and fs.exists(X.path) then
    if fs.exists(X.path..'.invalid') then fs.delete(X.path..'.invalid') end
    fs.move(X.path,X.path..'.invalid')
   end
  end)
 end
 return ok,not ok and tostring(result) or nil,ok and result
end
function X.repair(d,confirm,fromDisk)
 local ok,why=pcall(function()
  assert(d.resumePhase=='FAULT' and not d.authorized,'Repair requires latched fault')
  if d.suspended and not valid(d.suspended) then d.suspended=nil end
  if not d.suspended and fromDisk and not fs.exists(X.path..'.pending') and not fs.exists(X.path..'.tmp') and not fs.exists(X.path..'.bak') then
   for _,path in ipairs({X.path,X.path..'.invalid'}) do
    local good,raw,m=pcall(read,path)
    if good then
     if m.dest or m.pending then d.suspended=X.migrate(raw)
     elseif m.suspended then d.suspended=m.suspended end
     break
    end
   end
  end
  assert(valid(d),'Invalid recovery checkpoint')
  local n=1;while fs.exists(X.path..'.recovery'..n) do n=n+1 end
  local archive=X.path..'.recovery'..n;fs.makeDir(archive)
  for _,suffix in ipairs({'','.tmp','.bak','.invalid','.pending'}) do
   if fs.exists(X.path..suffix) then fs.move(X.path..suffix,archive..'/checkpoint'..suffix) end
  end
  local saved,err,committed=X.save(d,confirm);assert(saved and committed,err or 'Repair superseded')
 end)
 return ok,not ok and tostring(why) or nil
end
return X
