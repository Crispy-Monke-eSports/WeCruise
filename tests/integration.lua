-- Run at project root, after flight.lua. Real Core with mock CC scheduler & peripherals.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local yielding=arg and arg[1]=='yield';local clock=0;local pose={position={x=0,y=20,z=0},orientation={w=1,x=0,y=0,z=0}}
local devices,targets,gas,connected,stress={},{},{},42,false
local badPose,badMotor,badGas,modem=false,nil,false,false
local readOffset,delayedRead,sourceLost,slowPressure,badPressure=0,false,false,false,false
local stallBearing=nil;local bearingNames={}
local contact={kind='terrain',distance=0.99}
local function attitude(axis,angle)
 pose.orientation={w=math.cos(math.rad(angle)/2),x=0,y=0,z=0};pose.orientation[axis]=math.sin(math.rad(angle)/2)
end
sublevel={getLogicalPose=function()assert(not badPose,'POSE OFFLINE');return pose end};aero={getAirPressure=function()if slowPressure and yielding then sleep(0.7) end;assert(not badPressure,'AIR PRESSURE OFFLINE');return 1 end}
for n,id in pairs(C.motors) do
 local key=n;local path=C.motorPrefix..id;targets[n]=0
 devices[path]={getTargetSpeed=function()assert(badMotor~=key,'MOTOR OFFLINE');local v=targets[key];if delayedRead and yielding then sleep(0.1) end;return v+(key=='M1' and readOffset or 0)end,
 setTargetSpeed=function(v)assert(badMotor~=key,'MOTOR OFFLINE');assert(v==math.floor(v));if yielding then sleep(0.05) end;targets[key]=v end,
 getSpeed=function()return targets[key] end,hasSource=function()return not(sourceLost and key=='M1') end,isOverstressed=function()return stress and key=='S1' end,
 getNetworkId=function()return 'network-'..key end,getSubnetworkAnchorId=function()if yielding then sleep(0.05) end;return 'id-'..key end}
end
for motor,group in pairs(C.bearingGroups) do
 for _,suffix in ipairs(group) do local key=motor;local n='ship_propeller_bearing_'..suffix;bearingNames[#bearingNames+1]=n
  devices[n]={getRotationSpeed=function()return stallBearing==n and 0 or targets[key]*0.3 end,
   getThrust=function()return stallBearing==n and 0 or targets[key]*150 end,getSubnetworkAnchorId=function()return 'test-bearing-'..key end}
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
local radarName='ship_radar_down_0';devices[radarName]={getContact=function()return contact end,getRange=function()return 256 end}
peripheral={getNames=function()local list={radarName};for i=1,connected do list[#list+1]=burnerNames[i] end;for _,id in pairs(C.motors)do list[#list+1]=C.motorPrefix..id end;for _,n in ipairs(bearingNames) do list[#list+1]=n end;return list end,
 wrap=function(n)return devices[n]end,call=function(n,m,...)return assert(devices[n],n)[m](...)end,
 getType=function(n)return n==radarName and 'radar' or 'mock'end,isPresent=function(n)return devices[n]~=nil end}
local B=require('domination_bus');local status,acks=nil,{}
B.open=function()assert(modem,'NO MODEM');return 'TEST'end;B.broadcast=function(k,b)status=b end;B.send=function(_,k,b)assert(k=='ack');acks[b.id]=b end
fs={getFreeSpace=function()return 0 end};term={clear=function()end,setCursorPos=function()end}
local console=print;print=function()end;os.clock=function()return clock end;os.getComputerID=function()return 2 end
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
assert(loadfile('core/domination_core.lua'))('0')
local function resume(t,...)
 local ok,w=coroutine.resume(t.co,...);assert(ok,w);assert(w,'task unexpectedly ended');t.wake=type(w)=='number' and clock+w or nil
end
local function run(sec)
 for i=1,math.ceil(sec*20)do clock=clock+0.05;for _,t in ipairs(tasks)do if t.wake and clock+1e-8>=t.wake then resume(t)end end end
end
local function command(id,cmd,data)
 local packet=B.packet('command',{id=id,command=cmd,data=data or {}},2)
 for _,t in ipairs(tasks)do if not t.wake then resume(t,'rednet_message',0,packet,B.protocol)end end
 assert(acks[id],'Missing ack');return acks[id].ok
end
local function flight(id,data)
 if not command(id,'plan',data) then return false end
 return command(id..'-clear','depart',{planId=id})
end
local checks=0;local function check(ok,msg)assert(ok,msg);checks=checks+1 end
local function noDrive()return targets.M1==0 and targets.M2==0 and targets.T1==0 end
run(1);check(not status and targets.S1<0 and targets.S4<0,'gyro starts without modem');check(gas[1]==100,'standby gas untouched');check(noDrive(),'standby stops stale propulsion')
modem=true;run(1);check(status.phase=='STANDBY' and status.leveling,'standby telemetry')
attitude('z',-5);run(0.7);check(-targets.S1> -targets.S2,'correct new mapping and polarity');attitude('z',0);run(1)
local d={x=0,z=50000,clearance=1};check(not command('unplanned-clear','depart',{planId='none'}),'no clearance without plan');check(command('legacy-plan','go',d),'legacy go only plans');run(0.6);check(status.phase=='WAIT_CLEARANCE' and noDrive(),'legacy go cannot bypass clearance');check(command('go','plan',d),'route planned');run(3);check(status.phase=='WAIT_CLEARANCE' and status.departurePending and status.destination.z==50000 and noDrive(),'planning alone holds position');check(#status.announcements==1 and status.announcements[1]=='before_departure','planned event');check(not command('stale-clear','depart',{planId='legacy-plan'}),'stale clearance refused');check(command('go-clear','depart',{planId='go'}),'departure cleared');run(3);check(status.phase=='DEPART','departure gated by radar');check(status.announcements[2]=='departure','departure event after clearance');check(gas[1]>100,'gas rises');check(targets.M1==targets.M2,'no yaw at level')
-- Slow climb in mock pose; radar identifies same ground.
for i=1,12 do pose.position.y=20+i*0.5;contact.distance=pose.position.y-19-0.01;run(1)end
check(status.phase=='DEPART' and noDrive(),'still climbing after initial clearance')
run(110);pose.position.y=C.cruiseY;contact.distance=pose.position.y-19-0.01;run(50);check(status.phase=='ALT_HOLD','cruise after safe clearance and balanced gas');check(status.burnerCount==42,'42 mapped burners');check(status.gasVolume>10000,'gas volume increases toward cruise');check(targets.M1==-256 and targets.M2==-256,'full cruise with healthy mock')
check(command('go','go',{x=100,z=200,clearance=1}),'duplicate ack');run(0.6);check(status.destination.z==50000,'duplicate command id does not reroute')
-- No false fault for quantization or a snapshot crossing a changed command.
readOffset=1;run(5);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'1 RPM ignored even on stable command')
readOffset=-2;run(5);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD'),'2 RPM ignored');readOffset=0
slowPressure=true;run(3);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'slow pressure never blocks gyro');slowPressure=false
badPressure=true;run(6);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling and status.pressure==nil and math.abs(targets.M1)<=C.degradedMax,'missing pressure degrades cruise without stopping gyro');badPressure=false;run(30);check(status.pressure==1 and targets.M1==-256,'pressure recovery restores cruise')
-- Stable persistent wrong target is a real control failure, not a transient RPM warning.
readOffset=12;run(5);check(status.phase=='FAULT' and noDrive(),'persistent target mismatch faults after dwell')
readOffset=0;run(3);check(status.phase=='FAULT' and status.leveling,'mismatch recovery does not resume route')
pose.position.y=C.cruiseY;contact.distance=pose.position.y-19-0.01;check(flight('go-mismatch',d),'route rearmed');run(45);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and targets.M1==-256,'cruise restored')
sourceLost=true;run(4);check(status.phase=='FAULT' and noDrive(),'sustained loss of kinetic source faults')
sourceLost=false;run(3);check(flight('go-source',d),'route rearmed after kinetic loss');run(45)
-- Change commands while target read yields; stale readbacks must not latch fault.
delayedRead=true
for i=1,30 do attitude('y',((i%5)-2)*0.4);run(0.2) end
attitude('y',0);run(4);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and status.leveling,'changing commands with delayed readback tolerated');delayedRead=false
-- A genuine stopped propeller is different from minor controller readback drift.
stallBearing='ship_propeller_bearing_aft_port_1';run(12);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and math.abs(targets.M1)<=C.degradedMax,'sustained actual bearing stop caps cruise without false latching')
stallBearing=nil;run(30);check((status.phase=='CRUISE' or status.phase=='ALT_HOLD') and targets.M1==-256,'rotation recovery restores envelope')
-- Hardware fault: propulsion stopped, gyro remains best effort, no automatic route resume.
stress=true;run(1.5);check(status.phase=='FAULT' and noDrive(),'overstress latches fault');stress=false;run(2);check(status.phase=='FAULT' and status.leveling and noDrive(),'recovered gyro but no route resume')
check(flight('go2',d),'re-arm after health recovery');run(1);badPose=true;run(1.2);check(status.phase=='FAULT' and not status.leveling and noDrive(),'pose failure stops propulsion');badPose=false;run(1.5);check(status.phase=='FAULT' and status.leveling,'pose recovers without route resume')
check(flight('go3',d),'re-arm');run(1);badMotor='S1';run(2);check(status.phase=='FAULT' and noDrive() and not status.leveling,'missing gyro controller');badMotor=nil;run(2);check(status.leveling,'gyro recovers')
check(flight('go4',d),'re-arm');run(1);badGas=true;run(2);check(status.phase=='FAULT' and noDrive(),'burner failure faults route');badGas=false;run(2)
check(command('hold','hold'),'hold accepted');run(1);check(status.phase=='HOLD' and status.leveling and not status.destination,'hold retains attitude')
connected=41;run(2);check(not flight('reject',d),'missing burner prevents new flight');connected=42;run(2)
-- Arrival on a separate short mission, with radar loss during descent.
check(flight('arrive',{x=0,z=0,clearance=1}),'arrival route');run(8);check(status.phase=='DESCEND','descent entered');contact=nil;run(1);check(status.phase=='ALIGN','radar loss halts descent')
pose.position.y=20;contact={kind='terrain',distance=0.99};run(8);check(status.phase=='ARRIVED','arrival dwell and stable attitude');check(table.concat(status.announcements,',')=='before_departure,departure,descent,arrival','short mission announces each event once despite alignment loss')
console('PASS: '..checks..' Core integration assertions (mock scheduler/peripherals'..(yielding and ', yielding writes' or '')..').')
