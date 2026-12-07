-- Append-only numbered segments. Never overwrite an earlier flight automatically.
-- Stop recording when disk reserve is reached; flight continues.
local C=require('domination_config');local Z=require('domination_balloons');local T={}
local motors={'M1','M2','T1','S1','S2','S3','S4'}
local columns={'time','phase','x','y','z','pitch','roll','heading','tilt','pitchRate','rollRate','yawRate','vx','vy','vz','pressure','angularSource','linearSource','dt','limit','learnedCap','precisionLimit','gyroUse','saturated','collective','pTrim','rTrim','yTrim','pitchDemand','rollDemand','gasMin','gasMax','targets500','fillReady','fillKnown','gasFault','healthFault','radarKind','clearance','measuredClearance','goalY','desiredV','goalX','goalZ','gasTotalTarget','gasVolume','gasPitchTrim','gasPitchFiltered','gasError','healthAge','gasAge','bearingAge','bearingLimited','bearingStalledCount','bearingMissingCount','qw','qx','qy','qz','nativeAngularX','nativeAngularY','nativeAngularZ','nativeLinearX','nativeLinearY','nativeLinearZ','poseAngularX','poseAngularY','poseAngularZ','poseLinearX','poseLinearY','poseLinearZ','speed','rate','dtUsed','pressureGain','warning','severe','driveCap','mainDemand','sideDemand','yawDemand','headingGoal','headingError','yawError','yawRateGoal','yawBudget','alignTurn','verticalError','vTrim','stableTime','stressTime','cruise','goalTravel','goalNoTranslate','arrivalClearance','radarRaw','radarSurfaceY','radarClosing','loopWorkSeconds','motorWriteSeconds','sampleWorkSeconds','freeBytes','loggedAt','sampleAge','message','gasReady','gasDegraded','gyroFault','healthDegraded','gasPlanTotal','gasWantedFORE','gasWantedMID_A','gasWantedMID_B','gasWantedAFT','pressureAge','throttleStage','episodeRPM','learningEvents','accelScale','mainFF','gasReserveCut','gasReserveAllowed','gasAllocatedTotal','descentLimit','climbLimit','verticalTarget','pitchSoft','gasMainFF','gasActualTrim','gasTrimLag','arrivalHeading','arrivalAligned'}
for _,key in ipairs(Z.order) do for _,suffix in ipairs({'_commanded','_volume','_targetVolume','_capacity','_lift','_volumeChange'}) do columns[#columns+1]=key..suffix end end
for _,n in ipairs(motors) do for _,suffix in ipairs({'_target','_networkRPM','_overstress','_hasSource'}) do columns[#columns+1]=n..suffix end end
local bearings={}
for _,n in ipairs({'fore_port','fore_starboard','aft_port','aft_starboard'}) do
 for i=0,(n:sub(1,3)=='aft' and 3 or 1) do
  local name=n..'_'..i;bearings[#bearings+1]=name;columns[#columns+1]=name..'_degPerTick';columns[#columns+1]=name..'_thrust'
 end
end
local function field(v)
 if v==nil then return '' end
 if type(v)=='number' then return string.format('%.9g',v) end
 if type(v)=='boolean' then return tostring(v) end
 return '"'..tostring(v):gsub('"','""'):gsub('[\r\n]',' ')..'"'
end
-- One directory per Core boot; no deletion or replacement of old logs.
-- Select the best available writable mount. Keep each session on its own mount.
-- Switch only when another mount offers a better logging tier, or the current one disappears.
-- A floppy is separate storage: never count its space as free space on the internal drive.
local active,volumes,lastScan=nil,{},nil
local rootMount={path='/',key='internal'}
local function mountFree(m)
 if m.path~='/' then
  local existsOk,exists=pcall(fs.exists,m.path);if not existsOk or not exists then return 0 end
  if fs.getDrive then local ok,v=pcall(fs.getDrive,m.path);if not ok or not v or v=='hdd' or v=='rom' then return 0 end end
 end
 local ok,n=pcall(fs.getFreeSpace,m.path)
 return ok and (n=='unlimited' and math.huge or tonumber(n) or 0) or 0
end
local function discover()
 local now=os.clock()
 if lastScan and now-lastScan<2 then return end
 lastScan=now;volumes={rootMount}
 if not disk or not disk.getMountPath or not peripheral or not peripheral.getNames then return end
 local ok,names=pcall(peripheral.getNames);if not ok then return end
 local seen={}
 for _,name in ipairs(names) do
  local good,isDrive=pcall(peripheral.hasType or function(n,t)return peripheral.getType(n)==t end,name,'drive')
  if good and isDrive then
   local valid,path=pcall(disk.getMountPath,name)
   if valid and type(path)=='string' and path~='' and path~='/' and path~='rom' and not seen[path] then
    local idOk,id=pcall(disk.getID or function()return nil end,name)
    local readonly=false
    if fs.isReadOnly then local r,v=pcall(fs.isReadOnly,path);readonly=not r or v end
    if not readonly then
     volumes[#volumes+1]={path=path,key='disk:'..path..':'..tostring(idOk and id or '?'),name=name}
     seen[path]=true
    end
   end
  end
 end
end
local function tier(n)
 if n>=C.telemetryLowSpace then return 5 end
 if n>=C.telemetryCompactSpace then return 4 end
 if n>=C.telemetryCriticalSpace then return 3 end
 if n>=C.telemetryReserve+8192 then return 2 end
 if n>=C.telemetryEventReserve+4096 then return 1 end
 return 0
end
local states={}
local function selectMount()
 discover()
 local best,bestFree,current,currentFree
 for _,m in ipairs(volumes) do
  local n=mountFree(m)
  if not best or n>bestFree then best,bestFree=m,n end
  if active and active.key==m.key then current,currentFree=m,n end
 end
 if current and tier(currentFree)>=tier(bestFree) then best,bestFree=current,currentFree end
 active=best or rootMount
 return active,bestFree or 0
end
local function free()
 local _,n=selectMount();return n
end
local function session(m)
 local st=states[m.key]
 if st then return st end
 local root=m.path=='/' and C.telemetryDirectory or m.path..'/'..C.telemetryDirectory
 if not fs.exists(root) then fs.makeDir(root) end
 local i,dir=1,nil
 repeat dir=string.format('%s/session_%04d',root,i);i=i+1 until not fs.exists(dir)
 fs.makeDir(dir);st={dir=dir,streams={}};states[m.key]=st;return st
end
local function appendOn(m,stream,header,lines)
 local payload=table.concat(lines,'\n')..'\n'
 local reserve=stream=='events' and C.telemetryEventReserve or C.telemetryReserve
 if mountFree(m)<reserve+#payload+#header+4096 then return false,'Disk reserve reached; export logs' end
 local sessionState=session(m);local streams=sessionState.streams
 local st=streams[stream] or {index=0};streams[stream]=st
 if not st.path or (fs.exists(st.path) and fs.getSize(st.path)+#payload>C.telemetryMaxBytes) then
  st.index=st.index+1;st.path=string.format('%s/%s_%04d.csv',sessionState.dir,stream,st.index)
 end
 local new=not fs.exists(st.path);local f=fs.open(st.path,'a');if not f then return false,'Cannot open '..st.path end
 local ok,err=pcall(function() if new then f.writeLine(header) end;f.write(payload) end)
 pcall(f.close);if not ok then return false,tostring(err) end;return true
end
local cachedMetadata,bootTag
local function append(stream,header,lines)
 local m=selectMount()
 -- No filesystem error may escape to the flight controller, including disk ejection.
 local ok,result,why=pcall(appendOn,m,stream,header,lines)
 if not ok then return false,tostring(result) end
 if result and stream~='metadata' and cachedMetadata then
  local st=states[m.key]
  if st and not st.metadata then
   local rows={table.unpack(cachedMetadata)}
   rows[#rows+1]=string.format('%.9g,"storageMount","%s"',os.clock(),m.path:gsub('"','""'))
   local good,written=pcall(appendOn,m,'metadata','time,key,value',rows)
   if good and written then st.metadata=true end
  end
 end
 return result,why
end
local function line(...)
 local row={};for i=1,select('#',...) do row[i]=field(select(i,...)) end;return table.concat(row,',')
end
function T.event(message)
 if free()<C.telemetryEventReserve+4096 then return end
 return append('events','time,event',{line(os.clock(),message)})
end
-- Compact mode keeps an independent, low-rate flight history rather than exhausting the disk.
local lastCompact,lastPhase,lastStage,lastCompactLearn,lastMode,lastMount
local compactHeader='time,phase,x,y,z,pitch,roll,heading,tilt,pitchRate,rollRate,yawRate,speed,vy,pressure,clearance,goalY,desiredV,limit,learnedCap,gyroUse,throttleStage,learningEvents,mainFF,gasVolume,FORE_volume,MID_A_volume,MID_B_volume,AFT_volume,gasPitchTrim,gasReserveCut,collective,M1,M2,T1,S1,S2,S3,S4,healthFault,gasFault,freeBytes,climbLimit,descentLimit,verticalTarget,arrivalHeading,arrivalAligned,gasMainFF,gasActualTrim'
local function compact(s,m,E,radar,space)
 local d,g,h=E.diag or {},E.gas or {},E.health or {};local goal=E.goal or {};local plan=E.gasPlan or {};local z=g.zones or {};radar=radar or {}
 local interval=space<C.telemetryCriticalSpace and C.telemetryCriticalInterval or C.telemetryCompactInterval
 local now=os.clock()
 if lastCompact and now-lastCompact<interval and lastPhase==m.phase and lastStage==d.throttleStage and lastCompactLearn==d.learningEvents then return end
 local function vol(key)return z[key] and z[key].volume end
 local row=line(s.time,m.phase,s.x,s.y,s.z,s.pitch,s.roll,s.heading,s.tilt,s.pitchRate,s.rollRate,s.yawRate,s.speed,s.vyWorld,s.pressure,radar.clearance,goal.y,d.desiredV,d.limit,d.learnedCap,d.utilization,d.throttleStage,d.learningEvents,d.mainFF,g.volume,vol('FORE'),vol('MID_A'),vol('MID_B'),vol('AFT'),plan.trim,plan.reserveCut,d.collective,E.cmd.M1,E.cmd.M2,E.cmd.T1,E.cmd.S1,E.cmd.S2,E.cmd.S3,E.cmd.S4,h.blockDrive,g.fault,space,goal.climbLimit,goal.descentLimit,d.verticalTarget,m.arrivalHeading,goal.arrivalAligned,plan.mainFF,plan.actualTrim)
 local ok,why=append('compact',compactHeader,{row})
 if ok then lastCompact,lastPhase,lastStage,lastCompactLearn=now,m.phase,d.throttleStage,d.learningEvents end
 E.telemetryWarning=not ok and why or ('Low disk: compact flight log '..interval..'s')
end
function T.write(s,m,E,radar)
 local space=free()
 local mode=space<C.telemetryReserve+8192 and 'events-only' or space<C.telemetryCriticalSpace and 'compact-critical' or space<C.telemetryCompactSpace and 'compact' or space<C.telemetryLowSpace and 'flight-only' or 'full'
 local mount=active and active.key or 'internal'
 if mode~=lastMode or mount~=lastMount then T.event('Telemetry mode '..mode..' mount='..(active and active.path or '/')..' freeBytes='..tostring(space));lastMode,lastMount=mode,mount end
 if space<C.telemetryReserve+8192 then E.telemetryWarning='Disk reserve reached; events only; export logs';return end
 if space<C.telemetryCompactSpace then compact(s,m,E,radar,space);return end
 local d,g,h=E.diag or {},E.gas,E.health;local goal=E.goal or {};local plan=E.gasPlan or {};local b=E.bearingState or {};radar=radar or {}
 local row={};local function add(...) for i=1,select('#',...) do row[#row+1]=field(select(i,...)) end end
 add(s.time,m.phase,s.x,s.y,s.z,s.pitch,s.roll,s.heading,s.tilt,s.pitchRate,s.rollRate,s.yawRate,s.vxWorld,s.vyWorld,s.vzWorld,s.pressure,s.angularSource,s.linearSource,s.rawDt,d.limit,d.learnedCap,d.precisionLimit,d.utilization,d.saturated,d.collective,d.pTrim,d.rTrim,d.yTrim,d.pitchDemand,d.rollDemand,g.min,g.max,g.targetsAt500,g.filled,g.knownFill,g.fault,h.blockDrive,radar.kind,radar.clearance,radar.measured,goal.y,d.desiredV,goal.x,goal.z,g.totalTarget,g.volume,plan.trim,plan.filtered,plan.error,h.time and os.clock()-h.time,g.time and os.clock()-g.time,b.time and os.clock()-b.time,b.limited,b.stalled and #b.stalled,b.missing and #b.missing)
 local q=s.q or {}
 add(q.w,q.x,q.y,q.z,s.nativeAngularX,s.nativeAngularY,s.nativeAngularZ,s.nativeLinearX,s.nativeLinearY,s.nativeLinearZ,s.poseAngularX,s.poseAngularY,s.poseAngularZ,s.poseLinearX,s.poseLinearY,s.poseLinearZ,s.speed,s.rate,s.dt,d.pressureGain,d.warning,d.severe,d.driveCap,d.mainDemand,d.sideDemand,d.yawDemand,d.headingGoal,d.headingError,d.yawError,d.yawRateGoal,d.yawBudget,d.alignTurn,d.verticalError,d.vTrim,d.stable,d.stressTime,d.cruise,goal.travel,goal.noTranslate,m.dest and m.dest.clearance,radar.raw,radar.surfaceRefY,radar.closing,E.loopWork,E.motorWork,E.sampleWork,free(),os.clock(),os.clock()-s.time,m.message,g.ready,g.degraded,h.gyroFault,h.degraded,plan.total,plan.wanted and plan.wanted.FORE,plan.wanted and plan.wanted.MID_A,plan.wanted and plan.wanted.MID_B,plan.wanted and plan.wanted.AFT,s.pressureAge,d.throttleStage,d.episodeRPM,d.learningEvents,d.accelScale,d.mainFF,plan.reserveCut,plan.reserveAllowed,plan.allocatedTotal,goal.descentLimit or goal.vlimit,goal.climbLimit or goal.vlimit,d.verticalTarget,d.pitchSoft,plan.mainFF,plan.actualTrim,plan.trimLag,m.arrivalHeading,goal.arrivalAligned)
 for _,key in ipairs(Z.order) do local z=g.zones and g.zones[key] or {};add(z.commanded,z.volume,z.targetVolume,z.capacity,z.lift,z.change) end
 for _,n in ipairs(motors) do local k=h.motors and h.motors[n] or {};add(E.cmd[n],k.speed,k.overstress,k.hasSource) end
 for _,n in ipairs(bearings) do local k=b.rows and b.rows['ship_propeller_bearing_'..n] or {};add(k.rotation,k.thrust) end
 assert(#row==#columns,'CSV schema mismatch');local ok,why=append('flight',table.concat(columns,','),{table.concat(row,',')});E.telemetryWarning=not ok and why or (free()<C.telemetryLowSpace and 'Low disk: detailed hardware logs paused' or nil)
end
local last={}
function T.hardware(E)
 -- At low space preserve flight/event telemetry rather than bulky hardware detail.
 if free()<C.telemetryLowSpace then return end
 local g,h,b=E.gas or {},E.health or {},E.bearingState or {}
 local function batch(key,t,header,rows)
  if not t or t==last[key] or #rows==0 then return end
  local ok,why=append(key,header,rows);if ok then last[key]=t else E.telemetryWarning=why end
 end
 local rows={}
 for _,key in ipairs(Z.order) do for _,name in ipairs(Z.zones[key].names) do
  local r=g.rows and g.rows[name] or {};rows[#rows+1]=line(g.time,name,key,r.target,r.expected,r.mismatch,r.active,r.attached,r.signal,r.output,r.capacity,r.volume,r.volumeTarget,r.lift,r.change,r.error)
 end end
 batch('burners',g.time,'time,name,candidateZone,readback,expected,mismatchCount,active,attached,signal,gasOutput,capacity,volume,targetVolume,rawLift,volumeChange,error',rows)
 rows={}
 for _,name in ipairs(motors) do local r=h.motors and h.motors[name] or {};rows[#rows+1]=line(h.time,name,r.expected,r.speed,r.hasSource,r.overstress,r.network,r.anchor,r.error) end
 batch('motors',h.time,'time,motor,commandAtPollStart,networkRPM,hasSource,overstress,networkId,anchorId,error',rows)
 rows={}
 for name,r in pairs(b.rows or {}) do rows[#rows+1]=line(b.time,name,r.rotation,r.thrust,r.anchor) end
 batch('bearings',b.time,'time,name,degPerTick,rawThrust,anchorId',rows)
end
function T.metadata()
 bootTag=tostring(os.getComputerID())..'-'..tostring(os.epoch and os.epoch('utc') or os.clock())
 local lines={line(os.clock(),'version','1.4.0'),line(os.clock(),'computerId',os.getComputerID()),line(os.clock(),'utcEpochMs',os.epoch and os.epoch('utc') or nil),line(os.clock(),'freeBytes',free()),line(os.clock(),'config',textutils.serialize(C)),line(os.clock(),'zones',textutils.serialize(Z.zones))}
 for _,name in ipairs({'getMass','getCenterOfMass','getInertiaTensor','getLogicalPose'}) do
  if sublevel and type(sublevel[name])=='function' then local ok,v=pcall(sublevel[name]);lines[#lines+1]=line(os.clock(),name,ok and textutils.serialize(v) or tostring(v)) end
 end
 lines[#lines+1]=line(os.clock(),'bootId',bootTag)
 cachedMetadata=lines
 local m=selectMount();local rows={table.unpack(lines)};rows[#rows+1]=line(os.clock(),'storageMount',m.path)
 if free()<C.telemetryReserve+8192 then return end
 local ok,why=append('metadata','time,key,value',rows)
 if ok and states[m.key] then states[m.key].metadata=true end
 return ok,why
end
return T
