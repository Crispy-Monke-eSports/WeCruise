-- Run at project root, after flight.lua. Real Core with mock CC scheduler & peripherals.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local multi=arg and arg[1]=='multi';local direct=arg and arg[1]=='direct';local fixedSuite=arg and arg[1]=='fixed';local C=require('domination_config')
-- This fault/recovery matrix drives the mock pose to a fixed high cruise altitude.
-- Rolling low-altitude selection and departure are exercised separately in transport_regressions.
C.dynamicCruiseRolling=false;C.fullBalloonDeparture=false
local yielding=arg and (arg[1]=='yield' or arg[2]=='yield');local clock=0;local pose={position={x=0,y=80,z=0},orientation={w=1,x=0,y=0,z=0}}
local devices,targets,gas,connected,stress={},{},{},42,false
local badPose,badMotor,badGas,modem=false,nil,false,false
local readOffset,delayedRead,sourceLost,slowPressure,badPressure=0,false,false,false,false
local stallBearing=nil;local bearingNames={}
local surveyed=require('domination_rotor_profile').rotors
local impact={M1=224,M2=224,T1=64,S1=336,S2=336,S3=336,S4=336}
C.kineticMeters={['test-network']={name='test-meter',impact=impact,idle={T1=true}}}
devices['test-meter']={getNetworkId=function()return 'test-network' end,getStressCapacity=function()return 262144 end,getStress=function() local sum=1408;for n,v in pairs(targets) do sum=sum+math.abs(v)*impact[n] end;return sum end}
-- Terrain height in the pose reference (18 blocks above the physical surface).
local terrainRefY=80
local function attitude(axis,angle)
 pose.orientation={w=math.cos(math.rad(angle)/2),x=0,y=0,z=0};pose.orientation[axis]=math.sin(math.rad(angle)/2)
end
sublevel={getLogicalPose=function()assert(not badPose,'POSE OFFLINE');return pose end};aero={getAirPressure=function()if slowPressure and yielding then sleep(0.7) end;assert(not badPressure,'AIR PRESSURE OFFLINE');return 1 end}
do
 pose.position.y=100;pose.rotationPoint={x=20481039.5,y=119,z=20485128.5};pose.scale={x=1,y=1,z=1}
 sublevel.getMass=function()return C.referenceMass end;sublevel.getCenterOfMass=function()return pose.rotationPoint end
 sublevel.getInertiaTensor=function()return {{7518266,0,0},{0,C.referenceYawInertia,0},{0,0,2348893}} end
end
for n,id in pairs(C.motors) do
 local key=n;local path=C.motorPrefix..id;targets[n]=0
 devices[path]={getTargetSpeed=function()assert(badMotor~=key,'MOTOR OFFLINE');local v=targets[key];if delayedRead and yielding then sleep(0.1) end;return v+(key=='M1' and readOffset or 0)end,
 setTargetSpeed=function(v)assert(badMotor~=key,'MOTOR OFFLINE');assert(v==math.floor(v));if yielding then sleep(0.05) end;targets[key]=v end,
 getSpeed=function()return sourceLost and key=='M1' and 0 or key=='T1' and targets[key] or 64 end,hasSource=function()return not(sourceLost and key=='M1') and (key~='T1' or targets[key]~=0) end,isOverstressed=function()return stress and key=='S1' end,
 getNetworkId=function()if key~='T1' or targets[key]~=0 then return 'test-network' end end,getSubnetworkAnchorId=function()if yielding then sleep(0.05) end;return 'id-'..key end}
end
for motor,group in pairs(C.bearingGroups) do
 for _,suffix in ipairs(group) do local key=motor;local n='ship_propeller_bearing_'..suffix;bearingNames[#bearingNames+1]=n
  local kind=C.liftSign[key] and 'lift' or key=='T1' and 'side' or 'main';local normal=surveyed[suffix].axialMin>0 and 1 or -1
  local sg=C.liftSign[key] or (kind=='main' and C.forwardSign or C.sideSign)
  devices[n]={getRotationSpeed=function()return stallBearing==n and 0 or targets[key]*0.3 end,
   getThrust=function()return stallBearing==n and 0 or -normal*targets[key]*sg*C.bearingRotationPerRPM*C.rotorForcePerDegree[kind] end,getSubnetworkAnchorId=function()return 'test-bearing-'..key end}
 end
end
local Z=require('domination_balloons');local burnerNames={}
for _,zone in ipairs(Z.order) do for _,name in ipairs(Z.zones[zone].names) do burnerNames[#burnerNames+1]=name end end
local function volume(zone)
 local v=0;for i,name in ipairs(burnerNames) do if Z.lookup[name]==zone then v=v+gas[i] end end
 return math.min(v,Z.zones[zone].capacity)
end
for i,name in ipairs(burnerNames) do local k=i;local zone=Z.lookup[name];gas[k]=100;devices[name]={getTargetAmount=function()return gas[k]end,
 setTargetAmount=function(v)assert(not(badGas and k==1),'BURNER OFFLINE');if yielding then sleep(0.05) end;gas[k]=v end,
 isActive=function()return true end,hasBalloon=function()return not(badGas and k==1)end,getSignalStrength=function()return 15 end,
 getBalloonFilledVolume=function()return volume(zone)end,getBalloonTargetVolume=function()return volume(zone)end,getBalloonCapacity=function()return Z.zones[zone].capacity end,getBalloonLift=function()return volume(zone)*1.5 end} end
local radarName='ship_radar_down_0'
local obstacle,missingRadar,aftObstacle;local obstacleKind='ship'
for suffix,p in pairs(require('domination_radar').layout) do
 local n='ship_radar_'..suffix;local offset=p[2];local group=suffix:match('^(%a+)_')
 devices[n]={getRange=function()return 256 end,getContact=function()
  assert(missingRadar~=n,'RADAR OFFLINE')
  if group=='down' and terrainRefY then return {kind='terrain',distance=pose.position.y-terrainRefY+offset-.01} end
  if group=='fore' and obstacle then return {kind=obstacleKind,distance=obstacle} end
  if group=='aft' and aftObstacle then return {kind=obstacleKind,distance=aftObstacle} end
 end}
end
peripheral={getNames=function()local list={radarName};for i=1,connected do list[#list+1]=burnerNames[i] end;for _,id in pairs(C.motors)do list[#list+1]=C.motorPrefix..id end;for _,n in ipairs(bearingNames) do list[#list+1]=n end;return list end,
 wrap=function(n)return devices[n]end,call=function(n,m,...)return assert(devices[n],n)[m](...)end,
 getType=function(n)return n:match('^ship_radar_') and 'radar' or 'mock'end,isPresent=function(n)return devices[n]~=nil end}
local B=require('domination_bus');local status,acks=nil,{}
local disk=dofile('tests/mock_blackbox_fs.lua')
B.open=function()assert(modem,'NO MODEM');return 'TEST'end;B.broadcast=function(k,b)status=b end;B.send=function(to,k,b)if k=='ack' then acks[b.id]=b;acks[b.id].testRecipient=to else assert(k=='receipt') end end
term={clear=function()end,setCursorPos=function()end}
local console=print;print=function()end;os.clock=function()return clock end;os.getComputerID=function()return 2 end
local epochBase=100000;os.epoch=function()return epochBase+math.floor(clock*1000)end
sleep=function(t)coroutine.yield(math.max(0.05,t))end;os.pullEvent=function()return coroutine.yield('event')end
local tasks={};parallel={waitForAll=function(...)
 if not yielding then for _,job in ipairs({...})do job()end;return end
 local group={};for _,job in ipairs({...})do group[#group+1]={co=coroutine.create(job),wake=clock} end
 while #group>0 do
  for i=#group,1,-1 do local t=group[i];if t.wake<=clock+1e-8 then
   local ok,w=coroutine.resume(t.co);assert(ok,w)
   if coroutine.status(t.co)=='dead' then table.remove(group,i) else t.wake=clock+math.max(0.05,w) end
  end end
  if #group>0 then sleep(0.05) end
 end
end,waitForAny=function(...)for _,job in ipairs({...})do tasks[#tasks+1]={co=coroutine.create(job),wake=0}end end}
assert(loadfile('core/domination_core.lua'))()
local function resume(t,...)
 local ok,w=coroutine.resume(t.co,...);assert(ok,w);assert(w,'task unexpectedly ended');t.wake=type(w)=='number' and clock+w or nil
end
local function run(sec)
 for i=1,math.ceil(sec*20)do clock=clock+0.05;for _,t in ipairs(tasks)do if t.wake and clock+1e-8>=t.wake then resume(t)end end end
end
local sequence,commandPackets=0,{}
local function inject(id,cmd,data,sender,packetFields)
 local packet=B.packet('command',{id=id,command=cmd,data=data or {},commandVersion=B.commandVersion,coreSession=packetFields.coreSession or status.coreSession,
  sequence=packetFields.sequence,issuedAt=packetFields.issuedAt or os.epoch('utc'),clientStartedUtc=packetFields.clientStartedUtc or 1,
  orderRevision=packetFields.orderRevision},2)
 acks[id]=nil
 for _,t in ipairs(tasks)do if not t.wake then resume(t,'rednet_message',sender,packet,B.protocol) end end
end
local function awaitAck(id)
 for i=1,80 do if acks[id] then break end;run(.05) end
 return assert(acks[id],'Missing ack '..id)
end
local function command(id,cmd,data)
 if cmd=='depart' and data and not data.planRevision then data.planRevision=1 end
 local original=commandPackets[id]
 if not original then
  -- A Bridge can only act on the next broadcast, not on Core internals.
  if cmd~='ping' and cmd~='hold' then run(.55) end
  sequence=sequence+1;original={sequence=sequence,issuedAt=os.epoch('utc'),coreSession=status.coreSession,orderRevision=status.orderRevision};commandPackets[id]=original
 end
 inject(id,cmd,data,0,original)
 return awaitAck(id).ok
end
local function flight(id,data)
 if status.phase=='FAULT' then if not command(id..'-ack','ack_fault') then return false end;run(1) end
 if status.resumeAvailable then if not command(id..'-hold','hold') then return false end;run(1) end
 if not command(id,'plan',data) then return false end
 return command(id..'-clear','depart',{planId=id})
end
local checks=0;local function check(ok,msg)assert(ok,msg);checks=checks+1 end
local function noDrive()return targets.M1==0 and targets.M2==0 and targets.T1==0 end
if arg and arg[1]=='manual' then
 modem=true;run(5)
 check(status.manualOverrideAvailable,'Core advertises manual mode')
 check(flight('manual-route',{x=0,z=50000,clearance=1}),'route approved')
 run(1)
 local revision=status.planRevision
 check(not command('invalid-manual','manual_override',{direction='invalid'}),'invalid manual direction rejected')
 check(command('manual-forward','manual_override',{direction='forward'}),'full forward command accepted')
 obstacle=1;run(3)
 check(status.manualOverride=='forward' and status.flightId=='manual-route' and status.destination.z==50000,'manual mode reports paused route')
 check(targets.M1*C.forwardSign>0 and targets.M2*C.forwardSign>0,'forward thrust despite fore obstacle')
 check(not command('manual-new-route','plan',{x=10,z=20,clearance=1}),'new route cannot replace suspended route')
 check(command('manual-reverse','manual_override',{direction='reverse'}),'full reverse command accepted')
 aftObstacle=1;run(3)
 check(status.manualOverride=='reverse' and targets.M1*C.forwardSign<0 and targets.M2*C.forwardSign<0,'reverse thrust despite aft obstacle')
 obstacle=nil;aftObstacle=nil;run(1)
 check(command('manual-off','manual_override',{direction='off'}),'manual off accepted')
 run(2)
 check(not status.manualOverride and status.flightId=='manual-route' and status.planRevision==revision and status.destination.z==50000 and status.movementAuthorized,'same route resumed with same authority')
 check(command('manual-again','manual_override',{direction='forward'}),'re-enable manual')
 run(1)
 check(command('manual-hold','hold'),'urgent HOLD cancels manual and route')
 run(2)
 check(not status.manualOverride and not status.destination and noDrive(),'HOLD clears thrust and route')
 console('PASS: '..checks..' manual override Core integration assertions.');return
end
if multi then
 modem=true;run(5)
 check(type(status.orderRevision)=='number','Core advertises current order revision')
 local function request(sender,seq,action,data,revision,started)
  local id='test-'..sender..'-'..(started or 1)..'-'..seq
  inject(id,action,data,sender,{sequence=seq,orderRevision=revision,clientStartedUtc=started})
  return id
 end
 local function acknowledged(id,sender)
  local ack=awaitAck(id)
  check(ack.testRecipient==sender,'reply goes to originating Bridge')
  return ack.ok
 end
 local revision=status.orderRevision
 local X=require('domination_blackbox');local move=fs.move
 local blocked,release
 fs.move=function(from,to)
  if to==X.path and not blocked then
   blocked=true
   while not release do sleep(.05) end
  end
  return move(from,to)
 end
 local id=request(10,1,'plan',{x=0,z=50000,clearance=1},revision)
 run(.7)
 check(blocked and not acks[id] and status.orderBusy and status.orderRevision==revision,
  'old revision remains visible while first plan writes its checkpoint')
 local second=request(11,1,'plan',{x=1,z=50000,clearance=1},revision)
 release=true
 check(acknowledged(id,10),'first Bridge plans')
 check(not acknowledged(second,11),'concurrent stale plan rejected')
 run(1);check(status.flightId==id and status.departurePending,'Core retains winning plan')
 check(acknowledged(request(11,2,'depart',{planId=id,planRevision=status.planRevision},status.orderRevision),11),'second Bridge clears first Bridge plan')
 run(1);check(status.flightId==id and not status.departurePending,'single Core route authorized')
 blocked,release=false,false
 local setting=request(11,3,'set_announcements',{enabled=false},status.orderRevision)
 run(.7)
 check(blocked and not acks[setting],'active-flight checkpoint write can yield')
 local late=request(11,4,'depart',{planId=id,planRevision=status.planRevision},status.orderRevision)
 local rebooted=os.epoch('utc')
 local stop=request(10,1,'hold',{},0,rebooted)
 local open=fs.open
 local restartClosed
 fs.open=function(path,mode)
  if path==X.path..'.pending' and mode=='w' and not restartClosed then
   local saved,route,why=X.load()
   restartClosed=not saved and not route and type(why)=='string' and why:find('Interrupted blackbox update',1,true)~=nil
  end
  return open(path,mode)
 end
 release=true
 check(not acknowledged(setting,11),'HOLD supersedes in-flight order even while its save yields')
 check(acknowledged(stop,10),'Bridge restart has independent sequence; HOLD does not need order revision')
 check(restartClosed,'restart between superseded and HOLD checkpoint writes fails closed')
 check(not acknowledged(late,11),'HOLD flushes a queued order from the other Bridge')
 check(not acknowledged(request(10,3,'ping',{},0),10),'retired Bridge instance cannot advance sequence')
 run(1);check(not status.destination and noDrive(),'HOLD cancels shared route')
 local settled,route,why=X.load();check(settled and route and not route.dest and not why,'durable HOLD prevents automatic resume')
 console('PASS: '..checks..' multi-Bridge Core integration assertions.');return
end
if direct then
 modem=true;run(5)
 check(status.commandVersion==B.commandVersion,'Core advertises current protocol')
 local d={x=0,z=50000,clearance=1}
 check(not command('invalid-direct','plan_and_depart',{x=0,z=50000,clearance=0}),'invalid direct destination rejected')
 missingRadar='ship_radar_down_3';run(2)
 check(command('direct','plan_and_depart',d),'direct departure accepted with normal radar gate')
 run(3);check(status.phase=='DEPART' and status.flightId=='direct' and not status.departurePending and status.departureMode=='direct','one command commits direct route')
 local snapshot=disk.history[#disk.history]
 check(snapshot.authorized and snapshot.departureMode=='direct' and snapshot.recordingPending,'durable direct mode, no premature recorder start')
 check(noDrive(),'missing radar still inhibits forward movement')
 for _,name in ipairs(status.announcements or {}) do check(name~='before_departure','no predeparture sound') end
 check(command('direct','plan_and_depart',d),'exact duplicate returns cached success')
 check(not command('replace-direct','plan_and_depart',{x=5,z=6,clearance=1}),'active route cannot be replaced')
 missingRadar=nil;run(5)
 check(not status.recorder.flightId and status.recorder.canStart,'direct departure never starts recorder')
 check(command('record-direct','recording.start'),'captain starts capture during direct flight');run(2)
 local capture=status.recorder.flightId;check(capture and status.recorder.canStop,'manual recording active')
 check(table.concat(status.announcements,','):find('departure',1,true)~=nil and not table.concat(status.announcements,','):find('before_departure',1,true),'normal departure sound only')
 check(command('cancel-direct','hold'),'HOLD revokes direct flight');run(3)
 check(not status.destination and noDrive(),'direct flight cancelled')
 check(status.recorder.flightId==capture and status.recorder.canStop,'HOLD does not stop capture')
 check(command('stop-direct','recording.stop'),'captain stops capture');run(5)
 check(status.recorder.flightId==capture and status.recorder.canStart and not status.recorder.canStop,'capture saved independently of flight')
 disk.failMove=true;check(not command('direct-disk-failure','plan_and_depart',d),'direct approval refuses failed checkpoint');run(1)
 check(status.phase=='FAULT' and not status.destination and noDrive(),'direct checkpoint failure fails closed')
 check(not command('direct-ack-broken','ack_fault'),'still broken storage rejects acknowledgement');disk.failMove=false;run(1)
 check(command('direct-ack-repaired','ack_fault'),'restored storage permits acknowledgement');run(1);check(status.phase=='HOLD' and noDrive() and not status.movementAuthorized,'repair never authorizes departure')
 console('PASS: '..checks..' direct-departure Core integration assertions.');return
end
if fixedSuite then
 modem=true;run(5);check(status.mass==C.referenceMass and status.radarGroups.down.online==6 and status.radarGroups.aft.online==1,'fixed Core live physics and all down/aft radars')
 -- Approval alone, with an unavailable downward beam, cannot begin capture.
 missingRadar='ship_radar_down_3';run(2)
 check(flight('fixed',{x=0,z=50000,clearance=1}),'fixed layout authorized')
 run(3);check(status.phase=='DEPART' and disk.history[#disk.history].recordingPending and not disk.history[#disk.history].recordingStarted,'blocked departure preserves recorder boundary')
 missingRadar=nil;run(3)
 check(not status.recorder.flightId and status.recorder.canStart,'first permitted maneuver cannot start recorder')
 check(command('start-fixed','recording.start'),'captain starts recording');run(2)
 local capture=status.recorder.flightId;check(capture and status.recorder.canStop,'manual recording active')
 pose.position.y=C.cruiseY;run(50)
 check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and targets.M1<0,'fixed Core can cruise after reserve dwell')
 obstacle=20;run(3);check(status.safetyStatus=='RADAR_HOLD' and noDrive(),'ship ahead prevents forward commands')
 obstacle=nil;run(15);check(targets.M1<0,'clear radar releases same authorized route')
 missingRadar='ship_radar_down_3';run(3);check(targets.M1<0 and status.destination.z==50000,'missing downward radar does not stop airborne cruise')
 missingRadar=nil;run(15);check(targets.M1<0,'restored radar releases hold')
 missingRadar='ship_radar_aft_0';run(3);check(targets.M1<0 and status.destination.z==50000,'missing aft radar does not stop airborne cruise')
 missingRadar=nil;run(15);check(targets.M1<0,'restored aft radar releases hold')
 obstacleKind='terrain';obstacle=110;run(1);check(status.avoidanceStage=='BRAKE' and status.destination.z==50000 and noDrive(),'terrain starts bounded detour with same route')
 for n,sign in pairs(C.liftSign) do check(targets[n]*sign>=64,'detour lift '..n) end
 for i=1,connected do check(gas[i]==500,'immediate detour burner '..i) end
 run(4);check(status.avoidanceStage=='TURN_OUT' and targets.M1~=targets.M2,'settled ship commands yaw before detour')
 missingRadar='ship_radar_port_1';run(3);check(noDrive() and status.destination.z==50000,'missing side radar stops detour turn')
 missingRadar=nil;check(command('cancel-detour','hold'),'a Bridge can cancel detour');run(3);check(not status.avoidanceStage and not status.destination and noDrive(),'hold cancels detour and authorization')
 -- A new flight and HOLD must not replace or close a manual recording.
 missingRadar='ship_radar_down_3';run(2)
 check(flight('recorder-fence',{x=0,z=50000,clearance=1}),'new flight is authorized with radar blocked')
 check(status.recorder.flightId==capture and status.recorder.canStop,'same capture spans flights')
 check(not command('replace-capture','recording.start'),'second start rejected while recording')
 check(command('hold-before-recorder','hold'),'HOLD independently cancels route');run(3)
 check(status.recorder.flightId==capture and status.recorder.canStop and not status.destination and noDrive(),'HOLD preserves active recording')
 check(command('stop-fixed','recording.stop'),'captain stops capture');run(6)
 check(status.recorder.flightId==capture and status.recorder.canStart and not status.recorder.canStop,'capture saved')
 console('PASS: '..checks..' fixed-build Core integration assertions.');return
end
run(1);check(not status and targets.S1<0 and targets.S4<0,'gyro starts without modem');check(gas[1]==100,'standby gas untouched');check(noDrive(),'standby stops stale propulsion')
modem=true;run(1);check(status.phase=='STANDBY' and status.leveling,'standby telemetry')
check(command('evicted','ping'),'initial ping accepted')
for i=1,33 do check(command('cache-'..i,'ping'),'cache fill') end
check(not command('evicted','ping'),'evicted old request rejected by high-water sequence')
sequence=sequence+1;commandPackets['expired']={sequence=sequence,coreSession=status.coreSession,issuedAt=os.epoch('utc')-31000}
check(not command('expired','ping'),'expired unexecuted command rejected')
sequence=sequence+1;commandPackets['old-session']={sequence=sequence,coreSession='previous-core',issuedAt=os.epoch('utc')}
check(not command('old-session','hold'),'old session HOLD rejected')
check(command('post-fence','ping'),'new valid request after rejects')
attitude('z',-5);run(0.7);check(-targets.S1> -targets.S2,'correct new mapping and polarity');attitude('z',0);run(1)
local d={x=0,z=50000,clearance=1};check(not command('unplanned-clear','depart',{planId='none'}),'no clearance without plan');check(not command('legacy-plan','go',d),'obsolete go rejected');check(command('go','plan',d),'route planned');run(3);check(status.phase=='WAIT_CLEARANCE' and status.departurePending and status.destination.z==50000 and noDrive(),'planning alone holds position');check(#status.announcements==1 and status.announcements[1]=='before_departure','planned event');check(not command('stale-clear','depart',{planId='legacy-plan'}),'stale clearance refused');check(not command('wrong-revision','depart',{planId='go',planRevision=2}),'wrong revision rejected');check(command('go-clear','depart',{planId='go'}),'departure cleared');run(3);check(status.phase=='DEPART','departure gated by radar');check(status.announcements[2]=='departure','departure event after clearance');check(gas[1]>100,'gas rises');check(targets.M1==targets.M2,'no yaw at level')
-- Slow climb in mock pose; radar identifies same ground.
for i=1,12 do pose.position.y=100+i*0.5;run(1)end
check(status.phase=='DEPART' and noDrive(),'still climbing after initial clearance')
pose.position.y=C.cruiseY;run(50);check(status.phase=='ALT_HOLD','cruise after safe clearance and balanced gas');check(status.burnerCount==42,'42 mapped burners');check(status.gasVolume>4200,'gas volume increases toward cruise');check(targets.M1==-256 and targets.M2==-256,'full cruise with healthy mock: '..targets.M1..'/'..targets.M2..' '..tostring(require('domination_engine').health.kineticStatus)..' '..tostring(status.reserveReason))
check(command('go','plan',{x=100,z=200,clearance=1}),'duplicate ack');run(0.6);check(status.destination.z==50000,'duplicate command id does not reroute')
-- No false fault for quantization or a snapshot crossing a changed command.
readOffset=1;run(5);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'1 RPM ignored even on stable command')
readOffset=-2;run(5);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD'),'2 RPM ignored');readOffset=0
slowPressure=true;run(3);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'slow pressure never blocks gyro');slowPressure=false
badPressure=true;run(6);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling and status.pressure==nil and math.abs(targets.M1)<=C.degradedMax,'missing pressure degrades cruise without stopping gyro');badPressure=false;run(30);check(status.pressure==1 and targets.M1==-256,'pressure recovery restores cruise')
-- Stable persistent wrong target is a real control failure, not a transient RPM warning.
readOffset=12;run(5);check(status.phase=='FAULT' and noDrive(),'persistent target mismatch faults after dwell: '..tostring(status.phase)..' '..targets.M1..'/'..targets.M2..' '..tostring(require('domination_engine').health.kineticStatus))
readOffset=0;run(3);check(status.phase=='FAULT' and status.leveling,'mismatch recovery does not resume route')
pose.position.y=C.cruiseY;check(command('ack-mismatch','ack_fault'),'acknowledge mismatch');run(1);check(status.resumeAvailable and noDrive(),'acknowledgement holds with prior route saved');check(command('continue-mismatch','resume_fault'),'continue grants all movement authority');run(45);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and targets.M1==-256,'cruise restored')
sourceLost=true;run(4);check(status.phase=='FAULT' and noDrive(),'sustained loss of kinetic source faults: '..tostring(status.phase)..' '..targets.M1..'/'..targets.M2..' '..tostring(require('domination_engine').health.kineticStatus))
check(not command('ack-active-fault','ack_fault'),'active fault cannot be acknowledged')
check(command('hold-active-fault','hold'),'HOLD still accepted during fault');run(1)
check(status.phase=='FAULT' and not status.destination and noDrive(),'HOLD never clears fault')
sourceLost=false;run(3);check(status.faultAckReady,'healthy Core offers acknowledgement')
check(not command('plan-unacknowledged','plan',d),'new route cannot bypass fault acknowledgement')
check(command('ack-restored-fault','ack_fault'),'recovered fault can be acknowledged');run(1)
check(status.phase=='HOLD' and not status.faultLatched and not status.destination and noDrive(),'acknowledgement never restores old authority')
check(flight('go-source',d),'route rearmed after kinetic loss');run(45)
-- Change commands while target read yields; stale readbacks must not latch fault.
delayedRead=true
for i=1,30 do attitude('y',((i%5)-2)*0.4);run(0.2) end
attitude('y',0);run(4);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'changing commands with delayed readback tolerated');delayedRead=false
-- A genuine stopped propeller is different from minor controller readback drift.
stallBearing='ship_propeller_bearing_aft_port_1';run(12);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and math.abs(targets.M1)<=C.degradedMax,'sustained actual bearing stop caps cruise without false latching')
stallBearing=nil;run(30)
-- Healthy bearing readback, publication and the last few RPM of the
-- gradual re-acceleration may cross a yielding scheduler boundary.
for _=1,10 do
 if targets.M1==-256 and targets.M2==-256 then break end
 run(1)
end
check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and targets.M1==-256 and targets.M2==-256,
 'rotation recovery restores the complete cruise envelope')
-- Hardware fault: propulsion stopped, gyro remains best effort, no automatic route resume.
local stressFlight=status.flightId
stress=true;run(1.5);check(status.phase~='FAULT' and noDrive(),'temporary overload stops drive without losing route')
stress=false;run(8);check(not status.faultLatched and status.flightId==stressFlight and status.leveling,'temporary overload recovers automatically')
local learnedLift=require('domination_engine').health.stressCaps.lift
check(learnedLift and learnedLift>0 and learnedLift<C.liftMax and math.abs(targets.S1)<=learnedLift,'lift remains at learned non-overloaded ceiling')
stress=true;run(6.5);check(status.phase=='FAULT' and noDrive(),'persistent overstress still latches fault')
stress=false;run(2);check(status.phase=='FAULT' and status.leveling and noDrive(),'persistent fault does not auto-resume')
check(flight('go2',d),'re-arm after health recovery');run(45)
local priorEvents=table.concat(status.announcements,',');local priorId=status.flightId
clock=clock+0.8;run(0.7)
check(status.phase=='SENSOR_RECOVERY' and status.recovering and noDrive(),'actual timing gap pauses all drive')
check(status.destination.z==50000 and status.flightId==priorId and table.concat(status.announcements,',')==priorEvents,'timing gap retains route and audio history')
check(status.sensorReason:find('Pose timing discontinuity',1,true)~=nil,'timing reason exported to Bridge')
check(not command('during-recovery','plan',d),'plan blocked while sensor data recovering')
run(1);check(status.phase=='SENSOR_RECOVERY' and noDrive(),'three second dwell not shortened')
run(3);check((status.phase=='DEPART' or status.phase=='REALIGN' or status.phase=='ALT_HOLD' or status.phase=='CRUISE')
 and status.movementAuthorized and status.flightId==priorId and not status.faultLatched and status.sensorStats.recoveries==1,
 'timing gap automatically resumes the same authorized route')
-- The V2 mock has one shared network: overload may teach BOTH lift and
-- main ceilings. Allow the full 60-second quiet dwell plus the measured
-- one-RPM/second reprobe from the actual learned ceilings, not a lift-only
-- timeout. Still require full cruise and the same authorized mission.
local engine=require('domination_engine')
local caps=engine.health.stressCaps
local probeLimit=60+math.max(C.mainMax-(caps.main or C.mainMax),C.liftMax-(caps.lift or C.liftMax))+45
for second=1,probeLimit do
 if targets.M1==-256 and targets.M2==-256 then break end
 -- Unlike the static fixture used for short checks, advance the mock
 -- pose during this long recovery only when forward propulsion exists.
 -- The real no-progress watchdog remains active even in this test.
 for _=1,20 do
  if targets.M1<0 and targets.M2<0 then pose.position.z=pose.position.z+.005 end
  run(.05)
 end
 if second%30==0 then console('reprobe '..second..' '..tostring(status.phase)..' '..targets.M1..'/'..targets.M2..' mainCap='..tostring(engine.health.stressCaps.main)..' liftCap='..tostring(engine.health.stressCaps.lift)..' '..tostring(engine.health.kineticStatus)..' '..tostring(status.reserveReason)) end
end
check(targets.M1==-256 and targets.M2==-256 and status.flightId==priorId and not status.faultLatched,
 'automatic recovery ramps back to cruise after measured lift reserve recovers: '..tostring(status.phase)..' '..targets.M1..'/'..targets.M2..' mainCap='..tostring(engine.health.stressCaps.main)..' liftCap='..tostring(engine.health.stressCaps.lift)..' '..tostring(engine.health.kineticStatus))
local function snapshotGas()return table.concat(gas,',')end
badPose=true;run(1);check(status.phase=='SENSOR_RECOVERY' and not status.leveling and noDrive(),'short sensor failure pauses route');local gasBefore=snapshotGas()
run(.8);check(snapshotGas()==gasBefore,'gas commands frozen with missing pose')
badPose=false;run(1.2);check(status.phase=='SENSOR_RECOVERY' and noDrive(),'stable samples required before resuming');check(not status.movementAuthorized or status.phase=='SENSOR_RECOVERY','valid pose permits recovery regulation but not route navigation')
badPose=true;run(.6);badPose=false;run(1.4);check(status.phase=='SENSOR_RECOVERY' and noDrive(),'repeated invalid pose resets stable dwell')
run(3);check(not status.recovering and status.flightId==priorId and status.sensorStats.recoveries==2,'transient read failures recover without new clearance')
run(20);badPose=true;run(10.8);check(status.phase=='FAULT' and not status.leveling and noDrive() and not status.destination and status.sensorStats.timeouts==1,'persistent sensor failure latches fault')
check(status.faultReason:find('Sensor recovery timeout',1,true)~=nil,'persistent reason exported')
badPose=false;run(4);check(status.phase=='FAULT' and status.leveling and not status.destination and noDrive() and not status.recovering,'after timeout valid pose cannot resume cancelled route')
check(status.sensorStats.interruptions==3 and status.sensorStats.recoveries==2,'recovery counters separate successes and timeout')
local seenRecovery,seenFault=false,false;for _,snap in ipairs(disk.history) do seenRecovery=seenRecovery or snap.phase=='SENSOR_RECOVERY';seenFault=seenFault or (snap.phase=='FAULT' and (snap.faultReason or ''):find('Sensor recovery timeout',1,true)~=nil) end;check(seenRecovery and seenFault,'blackbox contains recovery and timeout checkpoints')
check(flight('go3',d),'re-arm');run(1);badMotor='S1';run(2);check(status.phase=='FAULT' and noDrive() and not status.leveling,'missing gyro controller');badMotor=nil;run(2);check(status.leveling,'gyro recovers')
check(flight('go4',d),'re-arm');run(1);badGas=true;run(2);check(status.phase=='FAULT' and noDrive(),'burner failure faults route');badGas=false;run(2)
check(command('ack-gas','ack_fault'),'recovered burner fault acknowledged');run(1);check(status.phase=='HOLD' and status.leveling and not status.destination and status.resumeAvailable,'ack retains attitude and previous mission');check(command('hold-after-gas','hold'),'captain elects to remain');run(1);check(not status.resumeAvailable and not status.destination,'HOLD discards saved mission')
connected=41;run(2);check(not flight('reject',d),'missing burner prevents new flight');connected=42;run(2)
-- Pending route never becomes cleared automatically; HÅLL can cancel recovery safely.
check(command('pending-recovery','plan',d),'pending route before recovery');run(.6);badPose=true;run(.9);check(status.phase=='SENSOR_RECOVERY' and status.departurePending,'pending plan retained');check(not command('recover-depart','depart',{planId='pending-recovery'}),'clearance refused during recovery');badPose=false;run(4);check(status.phase=='WAIT_CLEARANCE' and status.departurePending and noDrive(),'restored pending plan does not auto-depart')
check(command('pending-recovery-hold','hold'),'cancel pending route');run(.6)
check(flight('cancel-recovery',d),'armed route before recovery cancellation');run(2);badPose=true;run(.8);check(command('cancel-during-recovery','hold'),'hold cancels in recovery');badPose=false;run(4);check(status.phase=='HOLD' and not status.destination and not status.recovering and noDrive(),'no automatic resume after HOLD')
check(flight('hardware-recovery',d),'armed route before concurrent failure');run(2);badPose=true;run(.7);stress=true;run(6.5);check(status.phase=='FAULT' and noDrive() and not status.destination,'persistent hardware fault during sensor recovery stays fatal');stress=false;badPose=false;run(4);check(status.phase=='FAULT' and not status.recovering,'hardware fault requires new clearance')
-- Arrival on a separate short mission, with radar loss during descent.
-- The preceding deliberately sustained overload also taught a lower ceiling;
-- allow the real quiet-network probe to restore it before the arrival test.
for _=1,135 do
 if require('domination_engine').health.stressCaps.lift==nil then break end
 run(1)
end
check(require('domination_engine').health.stressCaps.lift==nil and status.faultLatched,
 'healthy lift capacity returns without automatically clearing the real fault')
check(flight('arrive',{x=pose.position.x,z=pose.position.z,clearance=1}),'arrival route');run(15);check(status.phase=='DESCEND','descent entered');badPose=true;run(.7);check(status.phase=='SENSOR_RECOVERY' and not status.arrivalAligned and noDrive(),'recovery invalidates descent permission');badPose=false;run(3.8);check(status.phase=='ALIGN' and not status.arrivalAligned,'fresh final alignment required after recovery');run(4);check(status.phase=='DESCEND','descent resumes only after fresh dwell');terrainRefY=nil;run(1);check(status.phase=='ALIGN','radar loss halts descent')
pose.position.y=82;terrainRefY=80;run(14);check(status.phase=='ARRIVED','arrival dwell and stable attitude');check(table.concat(status.announcements,',')=='before_departure,departure,descent,arrival','short mission announces each event once despite alignment loss')
-- A multi-second scheduler stall also makes health timestamps stale. Do not confuse stale with a confirmed hardware fault.
check(command('hold-after-arrival','hold'),'hold after arrival');run(1)
pose.position.y=C.cruiseY
check(flight('long-gap',d),'new route after arrival');run(45);clock=clock+4;run(.8)
check(status.phase=='SENSOR_RECOVERY' and not status.faultLatched and noDrive(),'four-second scheduler gap enters recovery, not hardware fault')
run(3.8);check(not status.recovering and not status.faultLatched and status.flightId=='long-gap','four-second gap recovers within total ten-second budget')
-- Bridge audio preference is independent of route, fault handling and motor control.
local savedId=status.flightId;local savedPhase=status.phase;local initialRevision=status.audioRevision
check(status.announcementsEnabled==true,'audio on by default')
check(not command('bad-audio','set_announcements',{enabled='false'}),'nonboolean audio command rejected')
local function outsider()
 local p=B.packet('command',{id='outsider-audio',command='set_announcements',data={enabled=false}},2)
 for _,t in ipairs(tasks)do if not t.wake then resume(t,'rednet_message',99,p,B.protocol) end end
end
outsider();run(.6);check(status.announcementsEnabled and not acks['outsider-audio'].ok,'incompatible audio command rejected')
check(command('mute','set_announcements',{enabled=false}),'a Bridge can mute during active flight');run(.6)
check(status.announcementsEnabled==false and status.audioRevision==initialRevision+1,'mute propagated in status')
check(status.flightId==savedId and status.phase==savedPhase,'mute does not modify flight')
check(command('mute-again','set_announcements',{enabled=false}),'explicit repeated mute accepted');run(.6)
check(status.audioRevision==initialRevision+1,'same setting does not increment revision')
check(command('unmute','set_announcements',{enabled=true}),'a Bridge can unmute');run(.6)
check(status.announcementsEnabled and status.audioRevision==initialRevision+2,'unmute propagated')
check(status.audioSkipFlightId==savedId and status.audioSkipThrough==#status.announcements,'unmute snapshot covers historical ledger')
check(command('mute','set_announcements',{enabled=false}),'duplicate original command returns saved ack');run(.6)
check(status.announcementsEnabled,'old duplicate cannot mute again')
check(command('mute-next','set_announcements',{enabled=false}),'mute again');check(command('hold-muted','hold'),'hold while muted');run(.6)
check(status.announcementsEnabled==false and not status.flightId,'mute survives hold')
check(command('plan-muted','plan',d),'new flight while muted');run(.6)
check(status.announcementsEnabled==false and status.departurePending,'mute survives new plan')
local function reboot()
 tasks={};status=nil;acks={};epochBase=epochBase+10000000;clock=0;sequence=0;commandPackets={}
 for _,module in ipairs({'domination_engine','domination_sensors','domination_radar','domination_control','domination_blackbox','domination_mission','domination_recorder'}) do package.loaded[module]=nil end
 assert(loadfile('core/domination_core.lua'))();run(1)
end
local function saved()return assert(textutils.unserialize(disk.files['/data/blackbox.txt']))end
local writes=disk.writes;run(3);check(disk.writes==writes,'no periodic disk writes in unchanged phase')
check(saved().phase=='WAIT_CLEARANCE' and saved().pending and not saved().authorized,'pending checkpoint not authorized')
reboot();run(4);check(status.phase=='WAIT_CLEARANCE' and status.departurePending and noDrive() and not status.announcementsEnabled,'pending and mute survive reboot without departure')
check(not command('wrong-after-boot','depart',{planId='wrong'}),'old wrong clearance rejected after reboot')
check(command('unmute-after-boot','set_announcements',{enabled=true}),'unmute')
check(command('hold-before-new','hold'),'hold pending')
pose.position.y=C.cruiseY
check(flight('reboot-cruise',d),'route authorized before reboot');run(45)
check(saved().authorized and saved().destination.z==50000,'active destination stored')
reboot();check(status.audioSilent and noDrive(),'startup revalidation silent and stops propulsion');run(45)
check(not status.recovering,'full restart automatically revalidates existing authority')
check(not command('wrong-resume','resume',{planId='wrong'}),'unsolicited resume rejected')
check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.flightId=='reboot-cruise' and status.destination.z==50000,'active flight resumes after reboot')
check(status.audioSkipFlightId=='reboot-cruise' and status.audioSkipThrough>=2,'prior calls suppressed on restart')
check(command('hold-before-arrival','hold'),'cancel active route')
pose.position.x=0;pose.position.z=0;pose.position.y=C.cruiseY
check(flight('restore-arrival',{x=0,z=0,clearance=1,heading=0}),'new arrival route');run(15)
pose.position.y=82;terrainRefY=80;run(16);check(status.phase=='ARRIVED' and saved().phase=='ARRIVED','arrival checkpoint')
local ledger=table.concat(saved().announcements,',')
reboot();run(18);check(not status.recovering,'parked arrival automatically revalidates');check(status.phase=='ARRIVED' and noDrive() and table.concat(status.announcements,',')==ledger,'restart at arrival retains position and events')
pose.position.z=-100;pose.position.y=82;reboot();run(5)
check(not status.recovering,'displaced legacy arrival automatically revalidates');run(5)
check(status.returning and status.parkedStatus=='CORRECTING' and status.audioSilent and status.destination.z==0 and noDrive(),'displaced arrival holds for a safe climb and reacquires original position silently')
check(saved().returning and saved().arrived,'return intent persisted')
reboot();run(10);check(not status.recovering and status.audioSilent and status.destination.z==0 and noDrive(),'reboot during return remains silent and revalidates automatically')
pose.position.y=C.cruiseY;run(12)
pose.position.z=0;run(12);pose.position.y=82;terrainRefY=80;run(16)
check(status.phase=='ARRIVED' and not status.returning and table.concat(status.announcements,',')==ledger,'return completes without adding announcements')
check(command('hold-final','hold'),'a Bridge cancels restored arrival');reboot();run(5);check(status.phase=='HOLD' and not status.destination and noDrive(),'hold survives reboot without resuming')
-- Calibrated LZ 01 Overworld sea-level arrival and silent recovery of an older checkpoint.
assert(C.seaHullOffset==18)
terrainRefY=52;pose.position.y=C.cruiseY
check(flight('sea-arrival',{x=0,z=0,clearance=1,heading=0}),'sea-level route authorized');run(15)
check(status.phase=='DESCEND' and status.arrivalY==82,'Core clamps seabed arrival height')
pose.position.y=82;run(16)
check(status.phase=='ARRIVED' and status.seaLimitedArrival and math.abs(status.groundClearance-30)<.01,'Core reaches sea floor despite deep radar return')
check(saved().phase=='ARRIVED' and saved().arrivalY==82,'sea-limited arrival persisted')
local seaLedger=table.concat(saved().announcements,',');local oldArrival=saved();oldArrival.arrivalY=53;disk.files['/data/blackbox.txt']=textutils.serialize(oldArrival)
pose.position.y=81;reboot();run(8)
check(not status.recovering,'legacy arrival automatically revalidated');run(8)
check(status.parkedStatus=='REVALIDATING' and noDrive(),'below-floor saved arrival revalidates without horizontal drive')
pose.position.y=82;run(16)
-- Stable ARRIVED does not rewrite a checkpoint on observational height changes alone.
check(status.phase=='ARRIVED' and not status.returning and status.parkedStatus=='HOLDING' and status.arrivalY==82 and table.concat(status.announcements,',')==seaLedger,'recovered at floor without new calls')
check(command('hold-sea','hold'),'hold after sea arrival');run(1)
-- No disk I/O failure may authorize motion.
check(command('disk-fault-plan','plan',d),'stage disk failure test');disk.failMove=true
check(not command('disk-fault-depart','depart',{planId='disk-fault-plan'}),'failed durable clearance refused');run(1);check(status.phase=='FAULT' and noDrive(),'storage failure faults and stops drive');check(command('hold-with-disk-fault','hold'),'HOLD commits in RAM even with broken checkpoint');run(1);check(status.phase=='FAULT' and not status.destination and noDrive(),'HOLD leaves fault latched and route revoked');disk.failMove=false
check(command('ack-disk-fault','ack_fault'),'explicit acknowledgement repairs checkpoint when storage is working again');run(1)
check(status.phase=='HOLD' and not status.resumeAvailable and noDrive(),'prior HOLD cannot resurrect revoked route')
reboot();run(4);check(status.phase=='HOLD' and noDrive() and not status.movementAuthorized,'repaired HOLD persists across reboot')
console('PASS: '..checks..' Core integration assertions (mock scheduler/peripherals'..(yielding and ', yielding writes' or '')..').')

