-- Real Pocket controller and renderer together; clicks use the drawn hitboxes.
package.path='bridge/?.lua;'..package.path
local B=require('domination_bus')
local V=require('domination_bridge_pocket_view')
local draw=V.draw
local buttons,canvas
V.draw=function(...)
 local b,offset=draw(...);buttons=b;return b,offset
end
local w,h=26,20
local function screen()
 local t={rows={}};local x,y=1,1
 function t.getSize()return w,h end
 function t.setCursorPos(a,b)x,y=a,b end
 function t.setTextColor()end
 function t.setBackgroundColor()end
 function t.setPaletteColor()end
 function t.setVisible()end
 function t.isColor()return true end
 function t.clear()t.rows={} end
 function t.write(s)
  assert(x>=1 and y>=1 and y<=h and x+#s-1<=w,'write outside Pocket screen')
  local row=t.rows[y] or string.rep(' ',w)
  t.rows[y]=row:sub(1,x-1)..s..row:sub(x+#s);x=x+#s
 end
 return t
end
local terminal=screen()
term={current=function()return terminal end}
window={create=function()canvas=screen();return canvas end}
peripheral={find=function()error('Bridge must not discover external monitors')end}
colors={black=32768,white=1}
keys={escape=1,enter=28,numPadEnter=156,backspace=14,delete=211,left=203,right=205,home=199,['end']=207}
local threads;local timer=0
local time=0
os.getComputerID=function()return 0 end
os.startTimer=function()timer=timer+1;return timer end
os.cancelTimer=function()end
os.queueEvent=function()end
os.epoch=function()return 10000+math.floor(time*1000)end
os.clock=function()return time end
os.pullEvent=function()return coroutine.yield()end
sleep=function()return coroutine.yield()end
local function resume(i,...)local ok,e=coroutine.resume(threads[i],...);assert(ok,e)end
parallel={waitForAny=function(...)threads={};for i,fn in ipairs({...}) do threads[i]=coroutine.create(fn);resume(i) end end}
local sent,recipients={},{}
B.open=function()return 'TEST' end
B.send=function(core,kind,p)assert(kind=='command');sent[#sent+1]=p;recipients[#sent]=core end
local function ui(ev,a,b,c)resume(2,ev,a,b,c)end
local function button(id)
 for _,b in ipairs(buttons) do if b.id==id then return b end end
end
local function click(id)
 local b=assert(button(id),'missing button '..id)
 ui('mouse_click',1,b.x,b.y);resume(3)
end
local function enter(s)
 if s then ui('paste',s) end
 ui('key',keys.enter)
end
local function visible(s)
 for _,row in pairs(canvas.rows) do if row:find(s,1,true) then return true end end
 return false
end
local current={phase='STANDBY',commandVersion=B.commandVersion,coreId=2,coreSession='test',sessionStartedUtc=1000,statusSequence=0,orderRevision=0,planRevision=0,announcementsEnabled=true}
local function packet(kind,p,id)resume(1,'rednet_message',id or current.coreId,B.packet(kind,p),B.protocol)end
local function tele()
 current.statusSequence=current.statusSequence+1;current.statusUtc=os.epoch('utc')
 local copy={};for k,v in pairs(current)do copy[k]=v end
 packet('status',copy);ui('timer',timer)
end
local function ack(p,ok,message)
 p=p or sent[#sent]
 packet('ack',{id=p.id,ok=ok~=false,message=message or 'accepted',commandVersion=B.commandVersion,coreSession=p.coreSession,sequence=p.sequence})
 ui('domination_ack')
end
local function order(command)
 local p=assert(sent[#sent],'no command')
 assert(p.command==command,'expected '..command..', got '..p.command)
 return p
end
local function form()
 click('plan');assert(visible('X (1/5)'),'left click should open form')
 ui('paste','109');ui('key',keys.backspace);ui('char','0');assert(visible('100'))
 enter();enter('200');enter();enter('Test destination');enter('north')
 assert(visible('Test destination'),'review shows entered destination')
end
local function noKeys()
 for _,s in ipairs({'g','d','h','t','i','q','SAVE','DEPART'}) do ui('char',s) end
 ui('key',keys.escape);ui('key',keys.enter);ui('paste','DEPART')
end
assert(loadfile('bridge/domination_bridge.lua'))()
assert(not button('plan'),'no plan before auto-discovery')
tele()
noKeys();assert(#sent==0 and button('plan'),'keyboard shortcuts should be ignored outside forms')
assert(not button('hold'),'Home has no permanently visible HOLD')
local p=assert(button('plan'));ui('monitor_touch','other_monitor',p.x,p.y);ui('mouse_click',2,p.x,p.y)
assert(#sent==0 and button('plan'),'external touch and right click should be ignored')
click('plan');ui('paste','123');click('cancel')
assert(not visible('123') and #sent==0,'cancel must not send a command')
form()
noKeys();assert(#sent==0)
click('confirm')
p=order('plan');assert(recipients[1]==2 and #sent==1 and p.data.x==100 and p.data.z==200 and p.data.clearance==1 and p.data.label=='Test destination' and p.data.heading==180)
ack()
current.phase='WAIT_CLEARANCE';current.departurePending=true;current.flightId='plan-a';current.planRevision=1;current.orderRevision=1;current.destination=p.data
tele();click('depart');assert(#sent==1)
noKeys();assert(#sent==1,'keyboard cannot confirm departure')
local old=assert(button('confirm'));current.flightId='plan-b';current.planRevision=2;current.orderRevision=2
tele();ui('mouse_click',1,old.x,old.y);resume(3)
assert(#sent==1 and not button('confirm'),'old confirmation must not dispatch')
click('depart');click('cancel');assert(#sent==1)
click('depart');click('confirm')
p=order('depart');assert(#sent==2 and p.data.planId=='plan-b' and p.data.planRevision==2);ack()
current.phase='CRUISE';current.departurePending=false;current.armed=true;tele()
assert(not button('depart'));click('hold');assert(#sent==3);order('hold');ack()
current.phase='HOLD';current.armed=false;current.flightId=nil;current.destination=nil;current.planRevision=0;current.orderRevision=3
tele();click('tab:home');form();click('mode_direct');click('confirm')
p=order('plan_and_depart');assert(#sent==4 and p.data.x==100);ack()
current.performance={reason='STRESS',collectiveRPM=41,liftQuality='ESTIMATED',liftHeadroom=27}
tele()
click('tab:more');click('detail:diagnostic');assert(visible('Diagnostik') and visible('belastning'));click('back')
assert(#sent==4,'performance projection never issues a command')
click('detail:link');assert(visible('Protokoll'));click('ping')
local abandoned=order('ping');assert(#sent==5)
click('tab:more');click('hold')
p=order('hold');assert(#sent==6 and p.sequence>abandoned.sequence,'HOLD supersedes pending ordinary order')
ack(abandoned,true,'stale');assert(button('hold')==nil,'stale ACK cannot clear pending HOLD')
ack(p);assert(button('hold'),'matching ACK clears pending HOLD')
local audio=assert(button('audio'));ui('mouse_click',2,audio.x,audio.y);assert(#sent==6)
click('audio');p=order('set_announcements');assert(p.data.enabled==false and #sent==7);ack()
current.announcementsEnabled=false;tele()
click('audio');p=order('set_announcements');assert(p.data.enabled==true and #sent==8);ack()
time=4;ui('timer',timer);assert(not button('audio'),'offline toggle disabled')
current.coreId=7;current.coreSession='replacement';current.sessionStartedUtc=os.epoch('utc')
current.statusSequence=0;tele()
assert(button('audio'),'replacement Core discovered automatically')
click('audio');p=order('set_announcements');assert(recipients[9]==7 and #sent==9,'request goes to the replacement Core')
ack(p)
current.phase='WAIT_CAPTAIN_DECISION';current.armed=true;current.flightId='arrival-plan';current.planRevision=5
current.destination={label='Test destination',x=100,z=200,clearance=1}
current.arrivalDecisionId='blocked-a';current.orderRevision=4
current.searchLimits={radius=64,attempts=8,seconds=90}
tele();click('tab:plan');click('arrival');click('search')
local obsolete=assert(button('confirm'));assert(#sent==9,'search needs a separate confirmation')
current.arrivalDecisionId='blocked-b';current.orderRevision=5;tele()
ui('mouse_click',1,obsolete.x,obsolete.y);resume(3)
assert(#sent==9 and not button('confirm'),'new arrival decision revokes stale approval')
click('arrival');click('search');click('confirm')
p=order('arrival.authorize_search')
assert(#sent==10 and p.data.arrivalDecisionId=='blocked-b' and p.data.planId=='arrival-plan' and p.data.planRevision==5)
ack()
current.arrivalDecisionId='blocked-c';current.orderRevision=6;tele()
click('arrival');click('height');enter('12');click('confirm')
p=order('arrival.change_height')
assert(#sent==11 and p.data.clearance==12 and p.data.arrivalDecisionId=='blocked-c')
ack()
current.phase='FAULT';current.faultLatched=true;current.armed=false;current.flightId=nil;current.destination=nil;current.faultAckReady=false;tele()
click('tab:home');assert(not button('ack_fault') and not button('plan'))
current.faultAckReady=true;tele();click('ack_fault');p=order('ack_fault');assert(#sent==12);ack()
current.phase='HOLD';current.faultLatched=false;current.faultAckReady=false;tele();assert(not button('ack_fault') and button('plan'))
w,h=51,19;ui('term_resize');assert(button('tab:more'),'resize preserves tab navigation')
current.manualOverrideAvailable=true;current.orderRevision=7;tele()
click('tab:more');click('manual_forward');assert(#sent==12,'manual activation requires confirmation')
click('confirm');p=order('manual_override');assert(#sent==13 and p.data.direction=='forward');ack()
current.manualOverride='forward';current.orderRevision=8;tele()
click('manual_reverse');click('confirm');p=order('manual_override');assert(#sent==14 and p.data.direction=='reverse');ack()
current.manualOverride='reverse';current.orderRevision=9;tele()
click('tab:home');click('manual_off');p=order('manual_override');assert(#sent==15 and p.data.direction=='off');ack()
current.manualOverride=nil;current.orderRevision=10;tele()
click('tab:more');click('quit');assert(coroutine.status(threads[2])=='dead')
terminal.isColor=function()return false end
local ok,e=pcall(assert(loadfile('bridge/domination_bridge.lua')));assert(not ok and tostring(e):find('Advanced Pocket Computer',1,true))
print('PASS: Actual Pocket controller, tab navigation, plan review, direct departure, stale plans, arrival decisions, priority HOLD and Audio.')

