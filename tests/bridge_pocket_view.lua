-- Pure terminal mock: verify bounds, tab hitboxes and authority gating.
package.path='bridge/?.lua;'..package.path
local V=require('domination_bridge_pocket_view')
local B=require('domination_bus')
local function screen(w,h)
 local x,y=1,1;local lines={}
 return {lines=lines,getSize=function()return w,h end,clear=function()for i=1,h do lines[i]=string.rep(' ',w) end end,setTextColor=function()end,setBackgroundColor=function()end,
  setCursorPos=function(a,b)assert(a>=1 and a<=w and b>=1 and b<=h,'cursor bounds');x,y=a,b end,
  write=function(s)assert(x+#s-1<=w,'write bounds');lines[y]=lines[y]:sub(1,x-1)..s..lines[y]:sub(x+#s);x=x+#s end}
end
local s={commandVersion=B.commandVersion,phase='STANDBY',announcementsEnabled=true}
local m={status=s,session='core',fresh=true,computer=5,core=2,page='home'}
local function has(b,id)for _,r in ipairs(b)do if r.id==id then return r end end end
local function verify(w,h,b)
 for i,r in ipairs(b)do
  assert(r.x>=1 and r.y>=1 and r.x+r.w-1<=w and r.y+r.h-1<=h,'hitbox bounds')
  assert(V.action(b,r.x,r.y)==r.id,'hitbox overlap')
  for j=i+1,#b do local q=b[j];assert(r.x+r.w<=q.x or q.x+q.w<=r.x or r.y+r.h<=q.y or q.y+q.h<=r.y,'overlapping hitboxes') end
 end
 for i,page in ipairs({'home','plan','nav','more'})do assert(V.action(b,math.floor((i-1)*w/4)+1,h)=='tab:'..page,'bottom navigation')end
end
for _,size in ipairs({{26,20},{25,18},{51,19}})do
 local w,h=size[1],size[2];local t=screen(w,h)
 for _,page in ipairs({'home','plan','nav','more'})do m.page=page;local b=V.draw(t,m);verify(w,h,b);if page=='home' then assert(not has(b,'hold')) end;if page=='more' then assert(has(b,'hold')) end end
 m.page='plan';m.dialog={kind='plan',mode='direct',destination={label='Destination',x=-29999984,z=29999984,clearance=1,heading=90}}
 local b=V.draw(t,m);verify(w,h,b)
 assert(has(b,'mode_wait') and has(b,'mode_direct'))
 assert(has(b,'confirm') and has(b,'confirm').y==h-4,'confirmation always visible')
 local copy=table.concat(t.lines,'\n');assert(not copy:find('GRANSKA FLYGPLAN',1,true) and not copy:find('Core till',1,true),'no redundant eyebrow or filler')
 assert(copy:find('klartecken',1,true),'full wait option visible')
 m.offset=100;local endButtons=V.draw(t,m);assert(has(endButtons,'confirm'))
 m.fresh=false;assert(not has(V.draw(t,m),'confirm'))
 m.fresh=true;s.commandVersion=B.commandVersion-1;m.offset=0
 assert(not has(V.draw(t,m),'confirm'),'incompatible status cannot enable direct departure')
 s.commandVersion=B.commandVersion;m.dialog=nil;m.offset=0
end
m.page='home';m.computer=5;m.fresh=true;m.dialog=nil;s.armed=true;s.phase='CRUISE';s.speed=3;s.y=185;s.poseValid=true
local display=screen(26,20);V.draw(display,m)
local copy=table.concat(display.lines,'\n');assert(not copy:find('Core #',1,true) and not copy:find('KAPTEN',1,true),'normal header excludes technical labels')
m.fresh=false;V.draw(display,m);copy=table.concat(display.lines,'\n');assert(not copy:find('185.0',1,true),'stale pose is not displayed as live')
m.fresh=true;s.phase='FAULT';s.faultReason='motor failure';s.returning=true;s.testFlight={stage='SPEED'}
V.draw(display,m);copy=table.concat(display.lines,'\n');assert(copy:find('N'..string.char(246)..'dstoppat',1,true) and not copy:find('Testflygning',1,true),'fault outranks secondary states')
s.faultAckReady=false;assert(not has(V.draw(display,m),'ack_fault'),'active fault disables acknowledge')
s.faultAckReady=true;assert(has(V.draw(display,m),'ack_fault') and not has(V.draw(display,m),'plan'),'healthy fault exposes separate acknowledgement')
m.notice='Avvisad: Lång felorsak från Core';local b=V.draw(display,m)
assert(has(b,'detail:notice'),'full message accessible')
assert(table.concat(display.lines,'\n'):find('Order avvisad',1,true),'rejection is summarized in Swedish')
m.notice='Orderns resultat är okänt. Kontrollera Core.'
V.draw(display,m)
assert(table.concat(display.lines,'\n'):find('Ok'..string.char(228)..'nt ordersvar',1,true),'unknown is not presented as accepted')
m.page='more';m.computer=6;assert(has(V.draw(screen(26,20),m),'hold'),'HOLD available to every Bridge')
m.computer=5;m.fresh=nil;s.phase='STANDBY';s.armed=false;s.faultReason=nil;s.returning=nil;s.testFlight=nil
m.page='plan';assert(not has(V.draw(screen(26,20),m),'plan'),'lost freshness cannot enable action')
m.fresh=true;m.computer=6;s.orderRevision=0;m.page='plan'
assert(has(V.draw(screen(26,20),m),'plan'),'additional Bridge has same controls')
s.phase='WAIT_CLEARANCE';s.departurePending=true;s.flightId='plan-a';s.planRevision=1
m.dialog={kind='depart',planId='plan-a',planRevision=1}
assert(has(V.draw(screen(26,20),m),'confirm'),'current plan accepts a departure review')
s.planRevision=2
assert(not has(V.draw(screen(26,20),m),'confirm'),'a departure review cannot confirm a superseding plan')
m.dialog=nil;m.page='more';m.detail='diagnostic';m.offset=0;s.phase='CRUISE'
s.performance={reason='STRESS',collectiveRPM=41,liftQuality='ESTIMATED',liftHeadroom=27,
 caps={lift=54,main=128,side=64},overloadRecoverable=true,controlAge=.2}
for _,id in ipairs({5,6}) do
 m.computer=id;m.fresh=true
 local buttons=V.draw(display,m);verify(26,20,buttons)
 local contents=table.concat(display.lines,' ')
 assert(contents:find('belastning',1,true) and contents:find('128',1,true) and contents:find('27.0',1,true))
 assert(has(buttons,'back') and not has(buttons,'hold'))
 m.fresh=false;V.draw(display,m);contents=table.concat(display.lines,' ')
 assert(not contents:find('128',1,true) and not contents:find('27.0',1,true),'stale diagnostics localized to unknown')
end
print('PASS: Pocket bounds, bottom tabs, equivalent Bridges, stale plan and direct approval')

m.dialog=nil;m.page='nav';m.fresh=true;m.offset=999;s.phase='HOLD';s.resumeAvailable=true;s.faultLatched=false
local actions=V.draw(display,m);verify(26,20,actions);assert(has(actions,'resume_fault') and has(actions,'hold') and not has(actions,'plan'),'choice remains visible on every tab')
m.fresh=false;assert(not has(V.draw(display,m),'resume_fault'))

m.page='home';m.offset=0;m.fresh=true;s.phase='FAULT';s.faultLatched=true;s.faultAckReady=false;s.faultAckBlocker='Motorer inte klara';s.resumeAvailable=false
assert(not has(V.draw(display,m),'ack_fault'));assert(table.concat(display.lines,' '):find('Motorer inte klara',1,true),'ack blocker is visible without opening diagnostics')

m.page='home';m.offset=0;m.fresh=true;m.notice=nil;m.dialog=nil;s.faultLatched=false;s.resumeAvailable=false;s.returning=false;s.testFlight=nil;s.faultReason=nil
for _,p in ipairs({'ALIGN','DESCEND'}) do s.phase=p;V.draw(display,m);assert(table.concat(display.lines,' '):find('Anl'..string.char(228)..'nder',1,true),'one arriving status throughout alignment and descent') end
