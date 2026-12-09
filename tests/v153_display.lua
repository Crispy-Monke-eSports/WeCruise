-- Passenger display regression tests: inspect the actual renderer using mock monitor cells.
package.path='passenger/?.lua;'..package.path
local P=require('domination_display_pages')
local count=0
local function check(v,msg) assert(v,msg);count=count+1 end
for _,phase in ipairs({'DEPART','ASCEND','REALIGN','ALIGN','DESCEND','ARRIVED','HOLD','WAIT_CLEARANCE','FAULT','SENSOR_RECOVERY','STANDBY','OFFLINE','ESTOP'}) do
 check(not P.progress({phase=phase,destination={}}),'percentage hidden in '..phase)
end
for _,phase in ipairs({'CRUISE','ALT_HOLD'}) do
 check(P.progress({phase=phase,destination={}}),'progress shown only during travel')
 check(not P.progress({phase=phase,destination={},departurePending=true}),'pending departure hides progress')
 check(not P.progress({phase=phase,destination={},returning=true}),'return to saved arrival hides progress')
end
for _,phase in ipairs({'OFFLINE','SENSOR_RECOVERY','FAULT','ESTOP'}) do
 local slides=P.auto({phase=phase});check(#slides==1 and slides[1]=='overview','no irrelevant slides in '..phase)
end
for _,phase in ipairs({'STANDBY','WAIT_CLEARANCE','SEARCH_SITE','WAIT_CAPTAIN_DECISION','ARRIVED','HOLD'}) do
 for _,id in ipairs(P.auto({phase=phase})) do check(id~='overview' and id~='arrival','no repeated phase slide in '..phase) end
end
check(P.auto({phase='ESTOP',departurePending=true})[1]=='overview','emergency status outranks pending clearance')
local coord=0;for _,id in ipairs(P.manual) do check(id~='x' and id~='z','no single-coordinate menu entry');if id=='coordinates' then coord=coord+1 end end
check(coord==1,'one combined coordinate view')
for _,id in ipairs(P.auto({phase='STANDBY'})) do check(id~='x' and id~='z','no single coordinate auto slide') end
local function monitor(w,h)
 local t={rows={},fg={},bg={}};local x,y=1,1;local f,b='0','f'
 local function hex(v)return ('0123456789abcdef'):sub(math.floor(math.log(v)/math.log(2)+.5)+1,math.floor(math.log(v)/math.log(2)+.5)+1) end
 function t.getSize()return w,h end
 function t.setCursorPos(a,c)x,y=a,c end
 function t.setTextColor(v)f=hex(v)end;function t.setBackgroundColor(v)b=hex(v)end
 function t.setPaletteColor()end;function t.isColor()return true end;function t.setTextScale()end;function t.setVisible()end
 function t.clear()t.rows={};t.fg={};t.bg={} end
 function t.blit(s,fs,bs)
  assert(#s==#fs and #s==#bs,'blit lengths')
  assert(x>=1 and y>=1 and y<=h and x+#s-1<=w,'outside monitor')
  for _,q in ipairs({{t.rows,s,' '},{t.fg,fs,'0'},{t.bg,bs,'f'}}) do
   local row=q[1][y] or string.rep(q[3],w);q[1][y]=row:sub(1,x-1)..q[2]..row:sub(x+#s)
  end
  x=x+#s
 end
 function t.write(s)t.blit(s,string.rep(f,#s),string.rep(b,#s))end
 return t
end
local function up(f,name)
 for i=1,100 do local n,v=debug.getupvalue(f,i);if not n then break end;if n==name then return v end end
 error('missing upvalue '..name)
end
local mon,canvas,ui
window={create=function(_,x,y,w,h)canvas=monitor(w,h);return canvas end}
peripheral={find=function()return mon end,getName=function()return 'test_monitor'end}
local B=require('domination_bus');B.open=function()return 'TEST'end
parallel={waitForAny=function(_,u)ui=u;local c=coroutine.create(u);local ok,e=coroutine.resume(c);assert(ok,e)end}
sleep=function()coroutine.yield()end
mon=monitor(82,37);assert(loadfile('passenger/domination_display.lua'))('2')
local draw=up(ui,'draw');local tokens=up(draw,'tokens');local big=up(draw,'big');local compact=up(big,'compactBitmap')
local number=up(draw,'number')
local altitude={'Höjd Y',number(185.7,1)}
check(altitude[2]=='185,7' and altitude[3]==nil,'altitude has no accidental replacement-count subtitle')
check(select('#',number(185,0))==1 and number(185,0)=='185','integer formatting returns only text')
check(select('#',number(nil,1))==1,'missing value returns only text')
local name='Trädgårdsbasen';local native='Tr'..string.char(228)..'dg'..string.char(229)..'rdsbasen'
check(tokens(name)=='TRbDGaRDSBASEN','UTF-8 destination')
check(tokens(native)==tokens(name),'native keyboard destination matches UTF-8')
check(tokens('A\204\138 A\204\136 O\204\136')=='a b c','decomposed Swedish accents')
check(tokens('ÅÄÖåäö')=='abcabc','all Swedish UTF-8 glyphs')
check(tokens(string.char(197,196,214,229,228,246))=='abcabc','all Swedish native glyphs')
local _,_,ha=compact(tokens('FÖR'),true);local _,_,hb=compact(tokens('AKTER'),true)
check(ha==hb and ha==8,'uniform compact labels have same pixel height')
local function snapshot(x,y,w,h)
 local a={};for r=y,y+h-1 do for _,t in ipairs({canvas.rows,canvas.fg,canvas.bg})do a[#a+1]=(t[r] or ''):sub(x,x+w-1)end end
 return table.concat(a,'|')
end
canvas.clear();check(big(2,2,80,5,name,1,32768,4),'UTF8 name rendered');local title=snapshot(2,2,80,5)
canvas.clear();check(big(2,2,80,5,native,1,32768,4),'native name rendered');check(title==snapshot(2,2,80,5),'exact same destination pixels in both encodings')
canvas.clear();big(2,2,80,5,'Tr?dg?rdsbasen',1,32768,4);check(title~=snapshot(2,2,80,5),'accent glyphs differ from question marks')
local coordinates=up(draw,'coordinateSlide');canvas.clear();coordinates(2,8,80,23,{x=466.2,z=63.5})
local left=snapshot(3,11,38,20);local right=snapshot(42,11,39,20)
check(left:find('X / ',1,true) and right:find('Z / ',1,true),'X and Z both labeled')
canvas.clear();coordinates(2,8,80,23,{x=477.2,z=63.5});check(left~=snapshot(3,11,38,20) and right==snapshot(42,11,39,20),'X updates without changing Z')
canvas.clear();coordinates(2,8,80,23,{x=466.2,z=74.5});check(left==snapshot(3,11,38,20) and right~=snapshot(42,11,39,20),'Z updates without changing X')
canvas.clear();coordinates(2,8,80,23,{x=-29999984,z=29999984});check(snapshot(3,11,38,20)~=snapshot(42,11,39,20),'signed world-border coordinates render')
local balloons=up(draw,'balloonSlide');local s={gasVolume=6000,gasZones={FORE={volume=5147,capacity=5147},MID_A={volume=800,capacity=1603},MID_B={},AFT={volume=1200,capacity=5147}}}
canvas.clear();balloons(2,8,80,23,s)
local parts={};for i=1,4 do parts[i]=snapshot(2,11+(i-1)*5,80,5)end
local function accents(y,h)local n=0;for r=y,y+h-1 do local _,c=(canvas.bg[r] or ''):sub(28,58):gsub('3','');n=n+c end;return n end
check(accents(11,5)>0 and accents(16,5)>0 and accents(21,5)==0 and accents(26,5)>0,'individual measured fills, unknown is not full')
s.gasZones.MID_B.volume=1603;canvas.clear();balloons(2,8,80,23,s)
for i=1,4 do check((snapshot(2,11+(i-1)*5,80,5)~=parts[i])==(i==3),'only MID_B changes zone '..i) end
check(accents(21,5)>0,'new MID_B measurement visible')
local menu=up(draw,'menu');canvas.clear();menu(2,8,80,23)
local function pixelLabel(x,y,w,h)
 local lit=false
 for r=y,y+h-1 do for c=x,x+w-1 do local b=(canvas.rows[r] or ''):byte(c);if b and b~=32 then if b<128 then return false end;lit=true end end end
 return lit
end
for i=1,10 do local x=2+((i-1)%2)*40;local y=10+math.floor((i-1)/2)*4;check(pixelLabel(x,y,39,3),'uniform bitmap menu button '..i)end

-- Drive the actual receive, UI and touch coroutines, not only drawing helpers.
-- Frame fingerprints include terminal text, foreground, background and the
-- active touch layout. Baselines captured from main 1b028af at both sizes.
local function journey(w,h)
 local threads={};local journeyTouch;local now=0;local seq=0
 os.clock=function()return now end
 os.getComputerID=function()return 3 end
 os.queueEvent=function()end
 rednet={receive=function()return coroutine.yield()end}
 os.pullEvent=function(_,...)return coroutine.yield(...)end
 parallel.waitForAny=function(...)
  local funcs={...};journeyTouch=funcs[3]
  for i,f in ipairs(funcs)do threads[i]=coroutine.create(f)end
 end
 mon=monitor(w,h)
 assert(loadfile('passenger/domination_display.lua'))()
 local function step(i,...)
  local ok,err=coroutine.resume(threads[i],...);assert(ok,err)
 end
 step(1);step(2);step(3)
 local st={phase='CRUISE',flightId='test-flight',destination={label='Trädgårdsbasen',x=500,z=80,clearance=4},effectiveTarget={x=510,z=75,clearance=6},
  progress=.42,distanceRemaining=413,speed=6.4,heading=96,x=87,y=100,z=67,etaSeconds=65,elapsed=75,
  centerClearance=37,hoverClearance=49,clearanceModel=true,gasVolume=900,gasZones={FORE={volume=500,capacity=1000},MID_A={volume=400,capacity=900}},
  motors={M1=-256,M2=256,T1=0,S1=3,S2=-3,S3=1,S4=-1},audioRevision=13,safetyDecision={generation=9}}
 local function status()
  seq=seq+1
  st.commandVersion=B.commandVersion;st.coreId=2;st.coreSession='test';st.sessionStartedUtc=1000;st.statusUtc=1000+math.floor(now*1000)
  st.statusSequence=seq;st.orderRevision=0
  step(1,2,B.packet('status',st))
 end
 local value=5381
 local function frame()
  local sig=snapshot(1,1,w,h)
  local touch=up(journeyTouch,'logoHit')
  sig=sig..':'..touch.x..':'..touch.y..':'..touch.w..':'..touch.h
  for _,button in ipairs(up(journeyTouch,'buttons')) do
   sig=sig..':'..button.action..':'..button.x..':'..button.y..':'..button.w..':'..button.h
  end
  for i=1,#sig do value=(value*33+sig:byte(i))%2147483647 end
 end
 frame()
 for _,t in ipairs({.5,2.9,3.15,3.45,3.8,5.5,7.6,10.5,11.4}) do
  now=t;status();step(2);frame()
 end
 local logo=up(journeyTouch,'logoHit');step(3,'monitor_touch','test_monitor',logo.x,logo.y);now=12;status();step(2);frame()
 local manual=up(journeyTouch,'buttons')[1]
 check(manual and manual.action~='auto','manual menu button reachable from logo')
 step(3,'monitor_touch','test_monitor',manual.x,manual.y);now=12.6;status();step(2);frame()
 logo=up(journeyTouch,'logoHit');step(3,'monitor_touch','test_monitor',logo.x,logo.y)
 st.phase='SEARCH_SITE';st.siteSearch={stage='EXHAUSTED',index=2,attempts=8};now=13.2;status();step(2);frame()
 st.phase='SENSOR_RECOVERY';st.recovering=true;now=13.8;status();step(2);frame()
 now=17;step(1,nil);step(2);frame()
 return value
end
check(journey(18,11)==1589160743,'small monitor preserves exact frames and touch targets')
check(journey(82,37)==1391255066,'large monitor preserves exact frames, touch targets, branding and slideshow')
print('PASS: '..count..' passenger display encoding, phase, coordinates, zone, menu and live-view assertions')

-- Actual Passenger controller uses the same accepted status for display and audio.
local threads={};local now=100;local seq=0;local played,stopped=0,0
os.clock=function()return now end
os.getComputerID=function()return 3 end
os.queueEvent=function()end
rednet={receive=function()return coroutine.yield('packet')end}
os.pullEvent=function(filter)return coroutine.yield(filter)end
local speaker={playAudio=function()return true end,stop=function()stopped=stopped+1 end}
peripheral.getType=function(name)return name=='back' and 'speaker' or nil end
peripheral.wrap=function(name)return name=='back' and speaker or nil end
fs={exists=function()return true end,isDir=function()return false end,getSize=function()return 1 end}
local player=require('domination_audio_player')
player.play=function(s,music,voice,cancel)
 check(s==speaker and voice=='/audio/announcements/custom_voice.dfpwm','Passenger plays same Core sound key')
 played=played+1;coroutine.yield('playing');return not cancel()
end
parallel.waitForAny=function(...)for i,fn in ipairs({...})do threads[i]=coroutine.create(fn)end end
mon=monitor(82,37);assert(loadfile('passenger/domination_display.lua'))()
local function step(i,...)local ok,v=coroutine.resume(threads[i],...);check(ok,v);return v end
for i=1,4 do step(i) end
local function send(events,enabled,revision,id)
 seq=seq+1;now=now+.5
 step(1,2,B.packet('status',{commandVersion=B.commandVersion,coreId=2,coreSession='audio-test',sessionStartedUtc=1000,statusUtc=1000+math.floor(now*1000),statusSequence=seq,orderRevision=0,
  phase='CRUISE',flightId=id,announcements=events,announcementsEnabled=enabled,audioRevision=revision}))
 step(2)
end
send({},true,0,nil)
send({'custom_voice'},true,0,'flight');check(step(4)=='playing' and played==1,'Passenger starts accepted live announcement')
send({'custom_voice'},false,1,'flight');check(stopped==1,'Passenger stops on Core mute')
step(4);check(coroutine.status(threads[2])=='suspended' and coroutine.status(threads[3])=='suspended','display and touch stay alive during audio')
print('PASS: Passenger audio integration; UI remains independent')
