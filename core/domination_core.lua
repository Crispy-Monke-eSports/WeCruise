-- Only Core writes propulsion and burner targets.
local B=require('domination_bus')
local E=require('domination_engine')
local M=require('domination_mission')
local R=require('domination_radar')
local S=require('domination_sensors')
local C=require('domination_config')
local T=require('domination_telemetry')
local V=require('domination_vertical')
local args={...}
local captain=tonumber(args[1])
assert(captain and captain>=0 and captain==math.floor(captain),'Usage: domination_core CAPTAIN_ID')
assert(captain~=os.getComputerID(),'Captain ID must differ from Core ID')

local mission=M.new()
local sample,link,radar,goal,goalTime
local generation=0
local faultLatched=false
local issues={}
local replies,history={},{}
local received,rawCount,netCount,rejected=0,0,0,0

local function log(line)
 pcall(T.event,line)
end

local function report(component,why)
 if issues[component]~=why then
  issues[component]=why
  log(component..' '..(why or 'OK'))
 end
end

-- All propulsion commands are written from a single loop. Slow I/O is isolated.
local function clearGoal()
 generation=generation+1;goal,goalTime=nil,nil
end
local function fault(reason)
 if not faultLatched then
  faultLatched=true;clearGoal();E.controller.holdHeading=sample and sample.heading or nil;M.hold(mission,sample,reason);mission.phase='FAULT';log('FAULT '..reason)
 end
end
local function stabilize()
  while true do
  local start=os.clock()
  local ok,s=pcall(E.sample)
  E.sampleWork=os.clock()-start
  if not ok or os.clock()-s.time>C.sensorTimeout then
   report('Level',not ok and tostring(s) or 'Stale pose after sensor read');fault('Pose lost - propulsion stopped');mission.hold=nil;pcall(E.stopDrive)
  else
   sample=s
   if s.discontinuity then fault('Pose timing discontinuity') end
   local g=goalTime and s.time-goalTime<=C.goalTimeout and goal or nil
   if mission.dest and not g and goalTime then fault('Flight goal stale') end
   if faultLatched and g then g.noTranslate=true end
   -- Latch loss of arrival permission in the fast loop, not just at radar cadence.
   if g and g.arrivalAligned and not V.arrivalSafe(s,g) then
    mission.arrivalAligned=false;mission.arrivalAlignSince=nil;mission.dwell=nil
    mission.phase='ALIGN';mission.message='Arrival alignment lost - descent inhibited'
    g.arrivalAligned=false;g.y=math.min(C.guardY,math.max(s.y,s.y+math.max(0,-s.vyWorld)*2));g.climbLimit=0.35;g.descentLimit=0;g.vlimit=0.35
   end
   local motorStart=os.clock()
   local ran,good,why,h=pcall(E.update,s,g)
   E.motorWork=os.clock()-motorStart
   if not ran or not good then
    report('Level',tostring(ran and why or good));fault('Motor write failed - propulsion stopped');pcall(E.stopDrive)
   elseif h.gyroFault then
    report('Level','Gyro health unavailable or failed');if mission.dest then fault('Gyro fault - propulsion stopped') end
   else report('Level',nil) end
   if ran and good and h.blockDrive and mission.dest and E.health.time and (E.health.blockDrive or E.gas.fault or (E.gas.time and s.time-E.gas.time>math.max(4,C.gasInterval*4))) then fault('Hardware fault - propulsion stopped');pcall(E.stopDrive) end
  end
  -- Main-thread peripheral writes may already have yielded for a tick.
  -- Do not add a second mandatory tick to an iteration that already took one.
  E.loopWork=os.clock()-start
  local remaining=0.05-E.loopWork
  if remaining>0.005 then sleep(remaining) end
 end
end
local function navigate()
 while true do
  local s=sample;local gen=generation
  if s and os.clock()-s.time<C.sensorTimeout then
   local ok,result=pcall(R.sample,s)
   radar=ok and result or {kind='RADAR ERROR',ready=false}
   if generation==gen then
    local current=sample
    if current and os.clock()-current.time<C.sensorTimeout then
     if radar and radar.kind=='terrain' then radar.clearance=current.y-radar.surfaceRefY end
     current.radar=radar
     local passed,g=pcall(M.step,mission,current,E.gas)
     if not passed then report('Drive',tostring(g));fault('Navigation error')
     else
      goal,goalTime=g,os.clock();report('Drive',nil)
      if faultLatched and goal then goal.noTranslate=true end
     end
    end
   end
  end
  sleep(0.1)
 end
end
local function monitorHealth()
 while true do
  local ok,h=pcall(E.pollHealth)
  if ok then report('Hardware',#h.issues>0 and table.concat(h.issues,'; ') or h.degraded and 'Kinetic telemetry incomplete - limited cruise' or nil)
  else report('Hardware',tostring(h)) end
  sleep(C.healthInterval)
 end
end
local function gasLoop()
 while true do
  local s=sample;local gen=generation
  if s and os.clock()-s.time<C.sensorTimeout then
   local g=not E.health.gyroFault and not E.health.blockDrive and goalTime and os.clock()-goalTime<C.goalTimeout and goal or nil
   local descentAuthorized=g and g.arrivalAligned
   local ok,gas=pcall(E.setGas,g,s,function() return not E.health.gyroFault and not E.health.blockDrive and gen==generation and sample and os.clock()-sample.time<C.sensorTimeout and goalTime and os.clock()-goalTime<C.goalTimeout and (not descentAuthorized or (goal and goal.arrivalAligned and V.arrivalSafe(sample,g))) end)
   if not ok then report('Gas',tostring(gas));E.gas.fault=true
   else report('Gas',#gas.issues>0 and table.concat(gas.issues,'; ') or gas.degraded and 'Balloon telemetry incomplete - limited cruise' or nil) end
  end
  sleep(C.gasInterval)
 end
end

local function receive()
 while true do
  local ev,a,b,c,d=os.pullEvent()
  local id,p,transport=B.decode(ev,a,b,c,d)
  if transport and type(p)=='table' and p.kind=='command' and p.system=='LZ01_DOMINATION' then
   if transport=='RAW' then rawCount=rawCount+1 else netCount=netCount+1 end
   if id==captain and B.valid(p,'command') and type(p.body.id)=='string' and #p.body.id<=100 then
    local cmd=p.body
    local reply=replies[cmd.id]
    if not reply then
     received=received+1
     local ok,msg
     if cmd.command=='ping' then ok,msg=true,'Core online | '..mission.phase
     elseif cmd.command=='stop' or cmd.command=='hold' then
      clearGoal();faultLatched=false;E.controller.holdHeading=sample and sample.heading or nil;M.hold(mission,sample,'Captain hold - braking and holding');ok,msg=true,'Holding position; gyro remains active'
     elseif cmd.command~='go' and cmd.command~='plan' and cmd.command~='depart' then ok,msg=false,'Unknown command'
     elseif not sample or os.clock()-sample.time>=C.sensorTimeout then ok,msg=false,'Waiting for ship pose'
     elseif cmd.command=='go' or cmd.command=='plan' then
      ok,msg=M.plan(mission,cmd.data,sample,cmd.id)
      if ok then clearGoal();E.controller.holdHeading=sample.heading end
     elseif type(cmd.data)~='table' or not mission.pending or cmd.data.planId~=mission.flightId then ok,msg=false,'No matching pending flight plan'
     elseif E.health.blockDrive or not E.health.time or os.clock()-E.health.time>C.healthTimeout then ok,msg=false,'Motor health not ready'
     elseif E.gas.fault or not E.gas.time or os.clock()-E.gas.time>math.max(4,C.gasInterval*4) then ok,msg=false,'Burner health not ready'
     else
      ok,msg=M.clearance(mission,cmd.data.planId,sample)
      if ok then clearGoal();faultLatched=false;E.controller.holdHeading=sample.heading;E.controller.limit=0;E.controller.stable=0;E.controller.precision=false;E.controller.precisionLimit=0;E.controller.episode=nil;E.controller.stressTime=0 end
     end
     reply={id=cmd.id,ok=ok,message=msg or 'Flight accepted'}
     replies[cmd.id]=reply
     history[#history+1]=cmd.id
     if #history>32 then replies[table.remove(history,1)]=nil end
     log('Order '..cmd.id..' '..tostring(cmd.command)..' '..reply.message)
     if ok and (cmd.command=='go' or cmd.command=='plan') and mission.pending then local d=mission.pending;log(string.format('Planned destination x=%.3f z=%.3f clearance=%.3f',d.x,d.z,d.clearance)) end
     if ok and cmd.command=='depart' and mission.dest then local d=mission.dest;log(string.format('Departure cleared x=%.3f z=%.3f clearance=%.3f heading=%.3f',d.x,d.z,d.clearance,mission.arrivalHeading)) end
    end
    pcall(B.send,captain,'ack',reply)
   else rejected=rejected+1 end
  end
 end
end

local function status()
 local s=sample
 if not s then return end
 local st=M.status(mission,s,radar)
 st.x,st.y,st.z=s.x,s.y,s.z
 st.heading,st.speed,st.vy=s.heading,s.speed,s.vyWorld
 st.pitch,st.roll,st.tilt=s.pitch,s.roll,s.tilt
 st.leveling=E.lastMotorOK==true and not issues.Level and os.clock()-s.time<C.sensorTimeout
 st.version='1.5.0';st.yawRate,st.pitchRate,st.rollRate=s.yawRate,s.pitchRate,s.rollRate
 st.pressure,st.angularSource,st.linearSource=s.pressure,s.angularSource,s.linearSource
 st.driveLimit=E.diag and E.diag.limit;st.learnedCap=E.diag and E.diag.learnedCap;st.gyroUse=E.diag and E.diag.utilization
 st.gyroSaturated=E.diag and E.diag.saturated;st.burnersFilled=E.gas.filled;st.burnersFillKnown=E.gas.knownFill
 st.gasFull=E.gas.full;st.burnerCount=E.gas.count;st.gasVolume=E.gas.volume;st.gasZones=E.gas.zones;st.faultLatched=faultLatched;st.regHz=s.rawDt>0 and 1/s.rawDt or 0
 st.collective,st.motors=E.collective,E.cmd
 st.gasMin,st.gasMax=E.gasMin,E.gasMax
 st.burnersAt500=E.burnersAt500
 st.armed=mission.dest~=nil
 st.operator,st.group,st.ship=B.operator,B.group,B.ship
 st.captainId,st.coreId=captain,os.getComputerID()
 st.linkRx,st.linkRaw,st.linkRednet,st.linkRejected=received,rawCount,netCount,rejected
 st.issue=issues.Level or issues.Hardware or issues.Drive or issues.Gas or issues.Bearings or issues.Pressure
 return st
end

local function display()
 local lastPhase,lastLearning
 while true do
  if not link then
   local ok,res=pcall(B.open)
   if ok then link=res end
   report('Link',not ok and tostring(res) or nil)
  end
  local st=status()
  term.clear()
  term.setCursorPos(1,1)
  print(B.ship..' | CORE v1.5.0')
  print('Captain #'..captain..' | '..(link or 'No modem'))
  print(mission.phase..' | '..mission.message)
  if st then
   if link then
    local ok,why=pcall(B.broadcast,'status',st)
    if not ok then link=nil;report('Link',tostring(why)) end
   end
   print(string.format('Pitch %.2f  Roll %.2f  |  %s',st.pitch,st.roll,st.leveling and 'Level control on' or 'Level data delayed'))
   local motors=st.motors
   print(string.format('S1/S2/S3/S4: %s/%s/%s/%s',B.num(motors.S1,'%.0f'),B.num(motors.S2,'%.0f'),B.num(motors.S3,'%.0f'),B.num(motors.S4,'%.0f')))
   print(string.format('M1/M2: %s/%s RPM',B.num(motors.M1,'%.0f'),B.num(motors.M2,'%.0f')))
   print(string.format('XYZ %.1f %.1f %.1f',st.x,st.y,st.z))
   print('Radar: '..st.radarKind..' | AGL '..B.num(st.groundClearance,'%.2f'))
   print('Burner targets (m3): '..B.num(st.gasMin,'%.0f')..' / '..B.num(st.gasMax,'%.0f'))
   print('Burners '..B.num(st.burnerCount,'%.0f')..'/'..C.burnerCount..' | Gas '..B.num(st.gasVolume,'%.0f')..'/13500')
   local z=st.gasZones or {};local fore,ma,mb,aft=z.FORE or {},z.MID_A or {},z.MID_B or {},z.AFT or {}
   print('FORE/MID/AFT: '..B.num(fore.volume,'%.0f')..'/'..B.num(ma.volume and mb.volume and ma.volume+mb.volume,'%.0f')..'/'..B.num(aft.volume,'%.0f'))
   print('Drive cap '..B.num(st.driveLimit,'%.0f')..' | Gyro '..B.num(st.gyroUse and st.gyroUse*100,'%.0f')..'%')
   print('Pressure '..B.num(st.pressure,'%.3f')..' | Loop '..B.num(st.regHz,'%.1f')..' Hz')
   if E.telemetryWarning then print(E.telemetryWarning) end
  end
  for _,key in ipairs({'Level','Hardware','Drive','Gas','Bearings','Pressure','Link'}) do
   if issues[key] then print(key..': '..issues[key]) end
  end
  if mission.phase~=lastPhase then log(mission.phase..' '..mission.message);lastPhase=mission.phase end
  local d=E.diag
  if d and d.learningEvents and d.learningEvents~=(lastLearning or 0) then
   log(string.format('Cruise learning episode %d: onset %.1f RPM; new cap %.1f RPM',d.learningEvents,d.episodeRPM or 0,d.learnedCap))
  end
  lastLearning=d and d.learningEvents or lastLearning
  sleep(0.5)
 end
end

-- A failed modem/UI task must never tear down the leveling coroutine.
local function retry(name,run)
 return function()
  while true do
   local ok,why=pcall(run)
   if not ok then
    if why=='Terminated' then error(why,0) end
    log(name..' '..tostring(why))
   end
   sleep(0.25)
  end
 end
end

local function pressure()
 while true do
  local ok,why=S.pollPressure(sample)
  if ok==true then report('Pressure',nil) elseif ok==false then report('Pressure',why or 'Pressure read failed') end
  sleep(C.pressureInterval)
 end
end
local function bearings()
 while true do
  local b=E.pollBearings()
  report('Bearings',b.limited and ('Sustained propeller stop - limited cruise: '..table.concat(b.stalled,', ')) or nil)
  sleep(1)
 end
end
local function telemetry()
 local nextHardware=0
 pcall(T.metadata)
 while true do
  if sample then T.write(sample,mission,E,radar) end
  if os.clock()>=nextHardware then T.hardware(E);nextHardware=os.clock()+C.telemetryHardwareInterval end
  sleep(C.telemetryInterval)
 end
end
local ok,why=pcall(parallel.waitForAny,retry('Health',monitorHealth),retry('Level',stabilize),retry('Navigation',navigate),
 retry('Gas',gasLoop),retry('Receiver',receive),retry('Display',display),retry('Telemetry',telemetry),retry('Bearings',bearings),retry('Pressure',pressure))
pcall(E.stopDrive) -- best effort on normal termination; S motors and gas retain last commands.
if not ok then error(why,0) end
