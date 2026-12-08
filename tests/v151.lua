-- v1.5.1 departure gate, display policy and graphical rendering / touch tests.
package.path='core/?.lua;passenger/?.lua;bridge/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local M=require('domination_mission');local C=require('domination_config');C.fixedRadarLayout=false;C.cruiseY=226;local P=require('domination_display_pages')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local s={x=10,y=80,z=30,heading=180,tilt=0,yawRate=0,speed=0,vyWorld=0,pitchRate=0,rollRate=0,time=0}
local gas={ready=true};local m=M.new()
local function radar()s.radar={ready=true,kind='terrain',clearance=s.y-79,surfaceRefY=79,measured=s.y-79}end
check(M.plan(m,{x=10,z=100,clearance=1,heading=0},s,'gate'),'plan accepted')
check(M.clearance(m,'gate',s),'clearance accepted')
local function step(y,t,vy,ready)
 s.y,s.time,s.vyWorld=y,t,vy or 0;if ready==false then s.radar=nil else radar() end;return M.step(m,s,gas)
end
for i,y in ipairs({80,86,100,200,224,225.1}) do
 local g=step(y,i,0.5);check(m.phase=='DEPART' and g.heading==180 and g.x==10 and g.z==30 and not g.travel and not g.alignTurn,'no navigation turn during climb '..y)
end
local g=step(226,10,0);check(m.phase=='DEPART','altitude alone does not release')
g=step(226,11.9,0);check(m.phase=='DEPART','full settle interval required')
g=step(226,12,0,false);check(m.phase=='DEPART' and g.heading==180,'radar loss cancels dwell')
g=step(226,13,0);check(m.phase=='DEPART','new dwell after radar loss')
g=step(226,15,0.4);check(m.phase=='DEPART','vertical speed cancels dwell')
g=step(226,16,0);s.heading=170;g=step(226,18,0);check(m.phase=='DEPART','heading drift cancels dwell')
s.heading=180;g=step(226,19,0);g=step(226,21,0);check(m.phase=='REALIGN' and g.alignTurn and g.heading==0 and g.brakeOnly and not g.fullCruise,'turn released only after settled climb')
check(P.auto({phase='ARRIVED'})[1]=='arrival' and not P.progress({phase='ARRIVED',destination={}}),'arrival hides percentage')
check(P.auto({phase='DEPART'})[1]=='altitude' and P.auto({phase='DESCEND'})[1]=='clearance','vertical phases show relevant data')
check(P.auto({phase='CRUISE'})[1]=='distance' and P.progress({phase='CRUISE',destination={}}),'cruise progress visible')
check(P.auto({phase='FAULT',departurePending=true})[1]=='overview','fault takes precedence')
check(P.auto({phase='SENSOR_RECOVERY',recovering=true,departurePending=true})[1]=='overview' and not P.progress({phase='SENSOR_RECOVERY',destination={}}),'recovery display takes precedence and hides progress')
check(P.auto({phase='WAIT_CLEARANCE'})[1]=='distance','waiting destination prioritized')
local status={phase='WAIT_CLEARANCE',departurePending=true,flightId='test',destination={label='World Border',x=29999984,z=0,clearance=1},x=-29999984,y=226,z=12345678,heading=90,arrivalHeading=270,speed=0,vy=0,groundClearance=35,distanceRemaining=29999984,elapsed=123,etaSeconds=4000,cruiseY=226,departureY=226,gasVolume=9000,gasZones={FORE={volume=4000,capacity=5147},AFT={volume=3000,capacity=5147},MID_A={volume=1000,capacity=1603},MID_B={volume=1000,capacity=1603}},motors={M1=-256,M2=-250,T1=0,S1=-48,S2=-48,S3=-48,S4=-48},captainId=0,leveling=true,radarKind='terrain',driveLimit=256,progress=.5}
colors={black=32768,white=1,gray=128,lightGray=256,blue=2048,cyan=512,lime=32,orange=2,yellow=16}
local function makeScreen(w,h)
 local t={writes=0,rows={},visible=true};local x,y=1,1
 function t.getSize()return w,h end
 function t.setCursorPos(a,b)x,y=a,b end
 function t.setTextColor()end;function t.setBackgroundColor()end;function t.setPaletteColor()end;function t.isColor()return true end;function t.setTextScale()end
 function t.clear()t.rows={} end
 function t.setVisible(v)t.visible=v end
 function t.write(str)
  assert(x>=1 and y>=1 and y<=h and x+#str-1<=w,'write outside '..w..'x'..h..': '..x..','..y..' len='..#str)
  t.writes=t.writes+1;local row=t.rows[y] or string.rep(' ',w);t.rows[y]=row:sub(1,x-1)..str..row:sub(x+#str);x=x+#str
 end
 function t.blit(str,fg,bg)assert(#str==#fg and #str==#bg,'invalid blit lengths');t.write(str)end
 return t
end
local B=require('domination_bus');local V=require('domination_bridge_view')
local function model(s,d,f)return {status=s,fresh=f~=false,notice='OK: Flight planned; departure clearance required',link='WIRELESS',core=2,computer=0,dialog=d}end
local function has(b,id)for _,v in ipairs(b)do if v.id==id then return v end end end
for _,size in ipairs({{26,12},{51,19},{57,26},{82,37},{112,49}}) do
 local t=makeScreen(size[1],size[2]);local b=V.draw(t,model(status));local depart=has(b,'depart');check(depart and V.action(b,depart.x,depart.y)=='depart','pending departure button '..size[1])
 check(has(b,'plan') and has(b,'hold') and has(b,'info') and has(b,'quit'),'all dashboard controls')
 check(not has(V.draw(t,model(status,nil,false)),'depart'),'stale link disables clearance')
 b=V.draw(t,model(status,{kind='depart',destination=status.destination,planId='test'}));check(has(b,'confirm') and has(b,'cancel'),'separate confirm screen')
 b=V.draw(t,model(status,{kind='depart',destination=status.destination,planId='old'}));check(not has(b,'confirm'),'stale ID disables confirm')
 b=V.draw(t,model(status,{kind='plan',destination=status.destination}));check(has(b,'confirm'),'save screen')
 b=V.draw(t,model(status,{kind='input',prompt='Destination X'}));check(#b==2 and has(b,'cancel') and has(b,'hold'),'input allows cancel and priority HOLD')
 b=V.draw(t,model(status,{kind='busy'}));check(#b==1 and has(b,'hold'),'busy permits only HOLD')
 b=V.draw(t,model(status,{kind='info'}));check(has(b,'cancel'),'info return')
end
-- Native 51x19 dashboard: uniform labels, no overlapping click regions, recovery and fault details.
local screen=makeScreen(51,19)
local rs={phase='SENSOR_RECOVERY',recovering=true,sensorReason='Pose timing discontinuity (0.850s)',sensorStable=1.5,sensorStableRequired=3,
 departurePending=true,flightId='test',destination={label='World Border',x=29999984,z=29999984},x=29999984,z=-29999984,y=69,speed=0,groundClearance=3.3,heading=14,leveling=true,driveLimit=256,
 sensorStats={interruptions=12,recoveries=11,timeouts=0,lastSeconds=3.8,totalSeconds=44}}
local b=V.draw(screen,model(rs));local function contains(t,needle)for _,row in pairs(t.rows)do if row:find(needle,1,true)then return true end end end
check(not has(b,'depart') and not has(b,'plan') and has(b,'hold'),'recovery disables both plan and clearance, hold remains accessible')
check(contains(screen,'Pose timing discontinuity') and contains(screen,'1,5 / 3 s'),'recovery reason and stable dwell visible')
for _,id in ipairs({'hold','ping','info','quit'}) do local a=has(b,id);check(a.h==2 and a.y+a.h-1<=17,'button wholly above footer: '..id) end
for i,a in ipairs(b)do for j=i+1,#b do local q=b[j];check(a.x+a.w<=q.x or q.x+q.w<=a.x or a.y+a.h<=q.y or q.y+q.h<=a.y,'nonoverlapping click regions')end end
check(contains(screen,'PLANERA') and contains(screen,'DATA') and contains(screen,'ST'..string.char(196)..'NG'),'uniform native labels are readable as text')
check(contains(screen,'FART') and contains(screen,'H'..string.char(214)..'JD Y') and contains(screen,'MITTENFRIG'..string.char(197)..'NG') and contains(screen,'BLOCK KVAR'),'four metric tiles fit screen')
rs.phase='FAULT';rs.faultReason='Sensor recovery timeout: Pose timing discontinuity';rs.issue='Level OK';rs.recovering=false;rs.departurePending=false
V.draw(screen,model(rs));check(contains(screen,'Sensor recovery timeout') and contains(screen,'Pose timing discontinuity'),'latched fault detail takes precedence over current issue')
V.draw(screen,model(rs,{kind='info',page=1}));check(contains(screen,'29 999 984,0') and contains(screen,'-29 999 984,0'),'world-border coordinates fit in separate data tiles')
V.draw(screen,model(rs,{kind='info',page=2}));check(contains(screen,'SENSORAVBROTT') and contains(screen,'12'),'sensor counters accessible in system data')
V.draw(screen,model(rs,{kind='info',page=3}));check(contains(screen,'FELDIAGNOSTIK') and contains(screen,'Pose timing discontinuity'),'fault diagnostic view readable')
-- Exercise real passenger UI coroutines with monitor-touch and Rednet mocks.
local time=0;os.clock=function()return time end;os.getComputerID=function()return 1 end
local mon,canvas,threads
window={create=function(_,x,y,w,h)canvas=makeScreen(w,h);return canvas end}
peripheral={find=function()return mon end,wrap=function()return mon end,getName=function()return 'passenger_monitor' end}
B.open=function()return 'TEST' end
rednet={receive=function()return coroutine.yield('packet') end};os.pullEvent=function(filter)return coroutine.yield(filter) end
sleep=function()coroutine.yield('sleep') end
parallel={waitForAny=function(...)threads={};for i,fn in ipairs({...})do threads[i]=coroutine.create(fn);local ok,e=coroutine.resume(threads[i]);assert(ok,e) end end}
local function resume(i,...)local ok,e=coroutine.resume(threads[i],...);assert(ok,e)end
local function frame(dt)time=time+(dt or .5);resume(2)end
local function touch(x,y,name)resume(3,'monitor_touch',name or 'passenger_monitor',x,y);frame(.1)end
for _,size in ipairs({{20,12},{39,20},{57,26},{82,37},{112,49}}) do
 mon=makeScreen(size[1],size[2]);time=0
 -- Use the passenger bus API from real script, with test transport.
 assert(loadfile('passenger/domination_display.lua'))('2')
 for _,phase in ipairs({'STANDBY','WAIT_CLEARANCE','DEPART','REALIGN','CRUISE','ALT_HOLD','ALIGN','DESCEND','ARRIVED','HOLD','SENSOR_RECOVERY','FAULT'}) do
  status.phase=phase;status.departurePending=phase=='WAIT_CLEARANCE';resume(1,2,B.packet('status',status));frame(.5)
  for i=1,5 do resume(1,2,B.packet('status',status));frame(5) end
 end
 -- Logo tap enters menu, select first item, wait beyond carousel rotation, toggle auto.
 status.phase='CRUISE';status.departurePending=false;resume(1,2,B.packet('status',status));frame(.5)
 touch(2,1,'different_monitor');local before=canvas.writes
 touch(2,1);check(canvas.writes>before,'logo menu redraw '..size[1])
 -- Menu grid top is y=2+2 on small monitors; regular layout mirrors renderer.
 local w,h=size[1],size[2];local top
 if h<15 or w<20 then top=4 else
  local hh=math.min(9,math.max(h>=34 and 7 or h>=30 and 6 or 5,math.floor(h*.17)))
  local dh=math.min(7,math.max(3,math.floor(h*.14)));local sh=math.min(5,math.max(4,math.floor(h*.10)));local gap=h>=27 and 1 or 0
  if h-hh-dh-sh-3*gap<7 then hh=4;dh=3;sh=2;gap=0 end
  top=hh+gap+1+dh+gap+sh+gap+2
 end
 touch(3,top);frame(5);touch(2,1);check(canvas.visible and canvas.writes>0,'manual selection and return '..size[1])
 if h>=15 and w>=20 then
  -- Reach every manual page through the same actual monitor event handler.
  local hh=math.min(9,math.max(h>=34 and 7 or h>=30 and 6 or 5,math.floor(h*.17)))
  local dh=math.min(7,math.max(3,math.floor(h*.14)));local sh=math.min(5,math.max(4,math.floor(h*.10)));local gap=h>=27 and 1 or 0
  if h-hh-dh-sh-3*gap<7 then hh=4;dh=3;sh=2;gap=0 end
  local sy=hh+gap+1+dh+gap+sh+gap;local slideH=h-sy+1-gap;local cols=w-2>=34 and 2 or 1
  local rowH=slideH>=15 and 4 or 3;local rows=math.max(1,math.floor((slideH-3)/rowH));local count=cols*rows;local cw=math.floor((w-2-(cols-1))/cols)
  for i,name in ipairs(P.manual) do
   touch(2,1);for page=1,math.floor((i-1)/count) do touch(w-2,sy+slideH-1) end
   local k=(i-1)%count;touch(2+(k%cols)*(cw+1),sy+2+math.floor(k/cols)*rowH);frame(.5)
   check(canvas.visible,'manual page rendered '..name..' at '..w);touch(2,1)
  end
 end
end
-- Exercise real Bridge controller on the native 51x19 Advanced Computer.
local commands={};local terminal=makeScreen(51,19);term=terminal;term.current=function()return terminal end
peripheral.find=function()error('Bridge must not discover external monitors')end
peripheral.getName=function()error('Bridge must not inspect monitors')end
local timer=0;os.startTimer=function()timer=timer+1;return timer end;os.cancelTimer=function()end;os.epoch=function()return 1234 end;os.getComputerID=function()return 0 end;os.queueEvent=function()end
keys={escape=1,enter=28,numPadEnter=156,backspace=14,delete=211,left=203,right=205,home=199,['end']=207};time=0
B.decode=function(ev,a,b,c,d)if ev=='rednet_message' then return a,b,'REDNET' end end
B.send=function(core,kind,p)commands[#commands+1]=p end
local realprint=print;print=function()end
assert(loadfile('bridge/domination_bridge.lua'))('2')
local function ui(ev,a,b,c)resume(2,ev,a,b,c)end
local teleSequence=0
local function tele()teleSequence=teleSequence+1;status.commandVersion=3;status.planRevision=status.planRevision or 1;status.coreSession='test-core';status.sessionStartedUtc=1000;status.statusSequence=teleSequence;status.commandSequence=0;resume(1,'rednet_message',2,B.packet('status',status))end
local function ack()
 local p=commands[#commands];resume(1,'rednet_message',2,B.packet('ack',{id=p.id,ok=true,message='accepted',commandVersion=3,coreSession=p.coreSession,sequence=p.sequence}));ui('domination_ack')
end
local function buttonAt(id,dialog)
 return assert(has(V.draw(makeScreen(51,19),{status=status,fresh=true,notice='',link='TEST',core=2,computer=0,dialog=dialog}),id),'button missing '..id)
end
local function tap(id,dialog)local b=buttonAt(id,dialog);ui('mouse_click',1,b.x,b.y);resume(3)end
status.phase='STANDBY';status.departurePending=false;status.flightId=nil;status.destination=nil;status.armed=false
tele();ui('timer',timer)
local function typeWord(word)for c in word:gmatch('.') do ui('char',c)end end
local function noKeys()
 for _,word in ipairs({'g','d','h','t','i','q','y','n','save','depart','G','D','H','T','I','Q','Y','N','SAVE','DEPART'}) do typeWord(word) end
 ui('key',keys.escape);ui('key',keys.enter);ui('paste','DEPART')
end
local function rowHas(s)for _,row in pairs(canvas.rows) do if row:find(s,1,true) then return true end end end
noKeys();check(#commands==0 and not rowHas('Destination X'),'keyboard shortcuts ignored on dashboard')
local planButton=buttonAt('plan');ui('monitor_touch','other_monitor',planButton.x,planButton.y);ui('mouse_click',2,planButton.x,planButton.y)
check(not rowHas('Destination X') and #commands==0,'external touch and right click ignored')
tap('plan');check(rowHas('Destination X') and #commands==0,'left click opens keyboard form')
typeWord('123');tap('cancel',{kind='input'});check(not rowHas('Destination X') and #commands==0,'click cancels incomplete form')
tap('plan');typeWord('109');ui('key',keys.backspace);typeWord('0');check(rowHas('100'),'keyboard editing displayed in native window');ui('key',keys.enter)
ui('paste','200');ui('key',keys.enter);ui('key',keys.enter);ui('paste','Test destination');ui('key',keys.enter);typeWord('nort');typeWord('h');ui('key',keys.enter)
check(#commands==0 and rowHas('Test destination'),'keyboard fields reviewed before any order')
local d={label='Test destination',x=100,z=200,clearance=1,heading=180}
noKeys();check(#commands==0,'typed confirmation or cancellation ignored in plan review')
tap('confirm',{kind='plan',destination=d});check(#commands==1 and commands[1].command=='plan' and commands[1].data.x==100 and commands[1].data.z==200 and commands[1].data.clearance==1 and commands[1].data.label=='Test destination' and commands[1].data.heading==180,'click saves edited plan only');ack()
status.phase='WAIT_CLEARANCE';status.departurePending=true;status.flightId='plan-a';status.destination=d;tele();ui('timer',timer)
tap('depart');check(#commands==1,'click departure opens separate menu without sending')
noKeys();check(#commands==1,'keyboard cannot confirm or cancel departure')
local oldConfirm=buttonAt('confirm',{kind='depart',destination=d,planId='plan-a'})
status.flightId='plan-b';tele();ui('mouse_click',1,oldConfirm.x,oldConfirm.y);check(#commands==1,'old confirmation rejected by actual controller')
ui('timer',timer);tap('depart');tap('cancel',{kind='depart',destination=d,planId='plan-b'});check(#commands==1,'click cancels departure without sending')
tap('depart');tap('confirm',{kind='depart',destination=d,planId='plan-b'});check(#commands==2 and commands[2].command=='depart' and commands[2].data.planId=='plan-b','only confirmed matching plan departs');ack()
noKeys();check(#commands==2,'old keyboard controls remain disabled after departure')
tap('hold');check(#commands==3 and commands[3].command=='hold','click hold remains immediate');ack()
tap('info');noKeys();check(#commands==3,'keyboard ignored in telemetry');tap('nextinfo',{kind='info'});check(rowHas('SYSTEMDATA'),'mouse changes info page');tap('nextinfo',{kind='info',page=2});check(rowHas('FELDIAGNOSTIK'),'mouse reaches diagnostics');tap('cancel',{kind='info'});tap('ping');check(#commands==4 and commands[4].command=='ping','click link test');ack()
-- Audio control is native mouse only; status comes from Core.
status.announcementsEnabled=true;tele();ui('timer',timer)
local allButtons=V.draw(makeScreen(51,19),model(status))
for i,a in ipairs(allButtons)do for j=i+1,#allButtons do local q=allButtons[j];check(a.x+a.w<=q.x or q.x+q.w<=a.x or a.y+a.h<=q.y or q.y+q.h<=a.y,'audio dashboard nonoverlap')end end
local audioButton=buttonAt('audio');check(audioButton.w>=8 and audioButton.h==2 and rowHas('UTROP P'..string.char(197)),'audio control fits native screen')
noKeys();check(#commands==4,'keyboard cannot toggle announcements')
ui('mouse_click',2,audioButton.x,audioButton.y);check(#commands==4,'right click cannot toggle announcements')
tap('audio');check(#commands==5 and commands[5].command=='set_announcements' and commands[5].data.enabled==false,'click sends explicit mute');ack()
status.announcementsEnabled=false;tele();ui('timer',timer);check(rowHas('UTROP AV'),'muted label follows Core')
tap('audio');check(#commands==6 and commands[6].command=='set_announcements' and commands[6].data.enabled==true,'click sends explicit enable');ack()
check(not has(V.draw(makeScreen(51,19),model(status,nil,false)),'audio'),'offline toggle disabled')
status.announcementsEnabled=nil;tele();ui('timer',timer);check(not has(V.draw(makeScreen(51,19),model(status)),'audio'),'old Core toggle disabled')
tap('ping');check(#commands==7,'ordinary command sent without UI blocking')
local abandoned=commands[7];tap('info');tap('hold',{kind='info'});check(#commands==8 and commands[8].command=='hold' and commands[8].sequence>abandoned.sequence,'HOLD from modal supersedes awaiting normal command')
resume(1,'rednet_message',2,B.packet('ack',{id=abandoned.id,ok=true,message='stale',commandVersion=3,coreSession=abandoned.coreSession,sequence=abandoned.sequence}));ui('domination_ack')
check(not rowHas('OK: stale'),'abandoned command ACK ignored');ack()
status.resumePending=true;status.resumeReady=true;status.departurePending=false;status.flightId='saved-flight';status.destination=d;status.armed=true;status.phase='HOLD';tele();ui('timer',timer)
tap('depart');check(#commands==8,'resume confirmation does not send automatically');tap('confirm',{kind='resume',destination=d,planId='saved-flight'});check(#commands==9 and commands[9].command=='resume' and commands[9].data.planId=='saved-flight','resume requires explicit saved flight confirmation');ack()
ui('term_resize');check(canvas.visible,'terminal resize redraws')
tap('quit');check(coroutine.status(threads[2])=='dead','click closes console')
terminal.isColor=function()return false end
local ok,err=pcall(assert(loadfile('bridge/domination_bridge.lua')),'2');check(not ok and tostring(err):find('Advanced Computer required',1,true),'normal computer fails with explicit message')
print=realprint
print('PASS: '..count..' v1.5.1 departure gate / phase policy / dashboard / input assertions.')
