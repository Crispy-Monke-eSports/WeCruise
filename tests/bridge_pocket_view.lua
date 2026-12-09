-- Pure terminal mock: verify bounds, tab hitboxes and authority gating.
package.path='bridge/?.lua;'..package.path
local V=require('domination_bridge_pocket_view')
local function screen(w,h)
 local x,y=1,1;local lines={}
 return {lines=lines,getSize=function()return w,h end,clear=function()for i=1,h do lines[i]=string.rep(' ',w) end end,setTextColor=function()end,setBackgroundColor=function()end,
  setCursorPos=function(a,b)assert(a>=1 and a<=w and b>=1 and b<=h,'cursor bounds');x,y=a,b end,
  write=function(s)assert(x+#s-1<=w,'write bounds');lines[y]=lines[y]:sub(1,x-1)..s..lines[y]:sub(x+#s);x=x+#s end}
end
local s={commandVersion=3,captainId=5,phase='STANDBY',directDepartureAvailable=true,announcementsEnabled=true}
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
 m.fresh=true;s.directDepartureAvailable=false;m.offset=0;assert(not has(V.draw(t,m),'mode_direct'))
 s.directDepartureAvailable=true;m.dialog=nil;m.offset=0
end
m.page='home';m.computer=5;m.fresh=true;m.dialog=nil;s.armed=true;s.phase='CRUISE';s.speed=3;s.y=185;s.poseValid=true
local display=screen(26,20);V.draw(display,m)
local copy=table.concat(display.lines,'\n');assert(not copy:find('Core #',1,true) and not copy:find('KAPTEN',1,true),'normal header excludes technical labels')
m.fresh=false;V.draw(display,m);copy=table.concat(display.lines,'\n');assert(not copy:find('185.0',1,true),'stale pose is not displayed as live')
m.fresh=true;s.phase='FAULT';s.faultReason='motor failure';s.returning=true;s.testFlight={stage='SPEED'}
V.draw(display,m);copy=table.concat(display.lines,'\n');assert(copy:find('Systemfel',1,true) and not copy:find('Testflygning',1,true),'fault outranks secondary states')
m.notice='REJECTED: Long core reason';local b=V.draw(display,m);assert(has(b,'detail:notice'),'full message accessible')
m.page='more';m.computer=6;assert(not has(V.draw(screen(26,20),m),'hold'))
m.computer=5;m.fresh=nil;s.phase='STANDBY';s.armed=false;s.faultReason=nil;s.returning=nil;s.testFlight=nil
m.page='plan';assert(not has(V.draw(screen(26,20),m),'plan'),'lost freshness cannot enable action')
print('PASS: Pocket renderer bounds, bottom tabs, direct approval and observer controls')

m.fresh=true;m.computer=6;s.multiBridge=true;s.orderRevision=0;m.page='plan'
assert(has(V.draw(screen(26,20),m),'plan'),'additional Bridge has same controls')
