-- v1.5.1 departure gate, display policy and graphical rendering / touch tests.
package.path='core/?.lua;passenger/?.lua;bridge/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local M=require('domination_mission');local C=require('domination_config');C.cruiseY=226;local P=require('domination_display_pages')
local H=dofile('tests/fixtures/fixed_flight.lua')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local s={x=10,y=80,z=30,heading=180,tilt=0,yawRate=0,speed=0,vyWorld=0,pitchRate=0,rollRate=0,time=0}
local gas={ready=true};local m=M.new()
local function radar()s.q=nil;H.pose(s);H.scan(s,79)end
check(M.plan(m,{x=10,z=100,clearance=1,heading=0},s,'gate'),'plan accepted')
check(M.clearance(m,'gate',s),'clearance accepted')
local function step(y,t,vy,ready)
 s.y,s.time,s.vyWorld=y,t,vy or 0;if ready==false then s.radar=nil else radar() end;return H.step(M,m,s,gas)
end
for i,y in ipairs({80,86,100,200,224,225.1}) do
 local g=step(y,i,0.5);check(m.phase=='DEPART' and g.x==10 and g.z==30 and not g.travel,'no translation during climb '..y)
 if y<100 then check(g.heading==180 and not g.alignTurn,'low clearance prevents turn') else check(g.departureTurn and g.alignTurn and g.heading==0,'clear corridor permits concurrent turn') end
end
local g=step(226,10,0);check(m.phase=='DEPART','altitude alone does not release')
g=step(226,11.9,0);check(m.phase=='DEPART','full settle interval required')
g=step(226,12,0,false);check(m.phase=='DEPART' and g.heading==180,'radar loss cancels dwell')
g=step(226,13,0);check(m.phase=='DEPART','new dwell after radar loss')
g=step(226,15,0.4);check(m.phase=='DEPART','vertical speed cancels dwell')
g=step(226,16,0);s.heading=170;g=step(226,18,0);check(m.phase=='DEPART','reserve still required even during concurrent heading correction')
s.heading=180;g=step(226,19,0);g=step(226,21,0);check(m.phase=='REALIGN','physical settling can overlap reserve dwell; fresh qualification still required');g=step(226,23.1,0);check(m.phase=='REALIGN' and g.alignTurn and g.heading==0 and g.brakeOnly and not g.fullCruise,'remaining turn continues after settled climb; translation still inhibited')
check(P.auto({phase='ARRIVED'})[1]=='elapsed' and not P.progress({phase='ARRIVED',destination={}}),'arrival hides percentage')
check(P.auto({phase='DEPART'})[1]=='altitude' and P.auto({phase='DESCEND'})[1]=='clearance','vertical phases show relevant data')
check(P.auto({phase='CRUISE'})[1]=='distance' and P.progress({phase='CRUISE',destination={}}),'cruise progress visible')
check(P.auto({phase='FAULT',departurePending=true})[1]=='overview','fault takes precedence')
check(P.auto({phase='SENSOR_RECOVERY',recovering=true,departurePending=true})[1]=='overview' and not P.progress({phase='SENSOR_RECOVERY',destination={}}),'recovery display takes precedence and hides progress')
check(P.auto({phase='WAIT_CLEARANCE'})[1]=='distance','waiting destination prioritized')
local status={phase='WAIT_CLEARANCE',departurePending=true,flightId='test',destination={label='World Border',x=29999984,z=0,clearance=1},x=-29999984,y=226,z=12345678,heading=90,arrivalHeading=270,speed=0,vy=0,groundClearance=35,distanceRemaining=29999984,elapsed=123,etaSeconds=4000,cruiseY=226,departureY=226,gasVolume=9000,gasZones={FORE={volume=4000,capacity=5147},AFT={volume=3000,capacity=5147},MID_A={volume=1000,capacity=1603},MID_B={volume=1000,capacity=1603}},motors={M1=-256,M2=-250,T1=0,S1=-48,S2=-48,S3=-48,S4=-48},leveling=true,radarKind='terrain',driveLimit=256,progress=.5}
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
local B=require('domination_bus')
-- Exercise real passenger UI coroutines with monitor-touch and Rednet mocks.
local time=0;os.clock=function()return time end;os.getComputerID=function()return 1 end;os.epoch=function()return 10000+math.floor(time*1000)end
os.queueEvent=function()end
local mon,canvas,threads
window={create=function(_,x,y,w,h)canvas=makeScreen(w,h);return canvas end}
peripheral={find=function()return mon end,wrap=function()return mon end,getName=function()return 'passenger_monitor' end}
B.open=function()return 'TEST' end
rednet={receive=function()return coroutine.yield('packet') end};os.pullEvent=function(filter)return coroutine.yield(filter) end
sleep=function()coroutine.yield('sleep') end
parallel={waitForAny=function(...)threads={};for i,fn in ipairs({...})do threads[i]=coroutine.create(fn);local ok,e=coroutine.resume(threads[i]);assert(ok,e) end end}
local function resume(i,...)local ok,e=coroutine.resume(threads[i],...);assert(ok,e)end
local function frame(dt)time=time+(dt or .5);resume(2)end
-- Captured with the original Passenger renderer and equivalent old-wire input.
local cruiseFrames={[20]=2954644166,[39]=1341912070,[57]=3060314125,[82]=3660357630,[112]=426169551}
local sequence=0
local function telemetry()
 sequence=sequence+1
 local body={};for k,v in pairs(status) do body[k]=v end
 body.commandVersion=B.commandVersion
 body.coreId=2;body.coreSession='test-core';body.sessionStartedUtc=1000
 body.statusUtc=os.epoch('utc');body.statusSequence=sequence;body.orderRevision=0
 resume(1,body.coreId,B.packet('status',body))
end
local function touch(x,y,name)resume(3,'monitor_touch',name or 'passenger_monitor',x,y);frame(.1)end
for _,size in ipairs({{20,12},{39,20},{57,26},{82,37},{112,49}}) do
 mon=makeScreen(size[1],size[2]);time=0
 -- Use the passenger bus API from real script, with test transport.
 assert(loadfile('passenger/domination_display.lua'))()
 for _,phase in ipairs({'STANDBY','WAIT_CLEARANCE','DEPART','REALIGN','CRUISE','ALT_HOLD','ALIGN','DESCEND','ARRIVED','HOLD','SENSOR_RECOVERY','FAULT'}) do
  status.phase=phase;status.departurePending=phase=='WAIT_CLEARANCE';telemetry();frame(.5)
  for i=1,5 do time=time+4.5;telemetry();frame(.5) end
 end
 -- Logo tap enters menu, select first item, wait beyond carousel rotation, toggle auto.
 status.phase='CRUISE';status.departurePending=false;telemetry();frame(.5)
 -- Hash the actual pixel/terminal rows rather than checking that a frame drew.
 local hash=2166136261
 for y=1,size[2] do
  local row=canvas.rows[y] or string.rep(' ',size[1])
  for x=1,#row do hash=((hash ~ row:byte(x))*16777619)&0xffffffff end
 end
 check(hash==cruiseFrames[size[1]],'unchanged Passenger CRUISE frame '..size[1]..'x'..size[2])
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
print('PASS: '..count..' departure gate / Passenger phase and touch assertions.')
