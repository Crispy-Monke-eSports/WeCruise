local B=require('domination_bus');local args={...};local core=tonumber(args[1]);assert(core and core>=0 and core==math.floor(core),'Usage: domination_bridge CORE_ID');assert(core~=os.getComputerID(),'Core ID must differ from Bridge ID');local link=B.open()
local status,seen,notice=nil,nil,'Awaiting core';local serial=0;local running=true;local acks={};local waiting=nil;local receipt=false
local V=require('domination_bridge_view');local G=require('domination_bridge_graphics')
-- Always use the computer's own terminal, never an external monitor.
local target=term.current()
assert(target.isColor and target.isColor(),'Advanced Computer required for graphical Bridge')
G.palette(target)
local canvas,W,H,buttons,dialog
local function fresh()return status and seen and os.clock()-seen<3 end
local function draw()
 local w,h=target.getSize()
 if not canvas or w~=W or h~=H then W,H=w,h;canvas=window.create(target,1,1,w,h,false) end
 canvas.setVisible(false)
 buttons=V.draw(canvas,{status=status,fresh=fresh(),notice=notice,link=link,core=core,computer=os.getComputerID(),dialog=dialog})
 canvas.setVisible(true)
end
local function send(cmd,data)
 if not seen or os.clock()-seen>=3 then return 'No live link; command not sent' end
 if status and status.captainId and status.captainId~=os.getComputerID() then return 'Wrong captain ID: Core expects #'..status.captainId..', this is #'..os.getComputerID() end
 serial=serial+1;local id=tostring(os.getComputerID())..'-'..tostring(os.epoch('utc'))..'-'..serial
 local p={id=id,command=cmd,data=data or {}};waiting=id;receipt=false
 local function done(msg) waiting=nil;acks[id]=nil;return msg end
 local deadline=os.clock()+20;local attempt=0
 while os.clock()<deadline do
  if not receipt then
   if attempt>=4 then break end
   B.send(core,'command',p);attempt=attempt+1
  end
  local t=os.startTimer(2)
  while true do
   if acks[id] then local r=acks[id];os.cancelTimer(t);return done((r.ok and 'OK: ' or 'REJECTED: ')..r.message) end
   local ev,a=os.pullEvent();if ev=='timer' and a==t then break end
  end
  if receipt and not acks[id] then
   -- Poll using the SAME ID; core must never execute it twice.
   B.send(core,'command',p)
  end
 end
 return done(receipt and 'Core received order; result unknown - check Core' or 'No receipt; check Core packet counters')
end
local fields={
 {label='Destination X'}, {label='Destination Z'},
 {label='Blocks above ground',default='1'}, {label='Destination name',default='Destination'},
 {label='Arrival direction',hint='north / south / west / east; blank = inbound'},
}
local function newFlight()
 if not fresh() then notice='No live link';return end
 if status.recovering then notice='Sensor recovery active';return end
 dialog={kind='input',index=1,values={},value='',cursor=0,prompt=fields[1].label}
end
local function nextField()
 local d=dialog;local f=fields[d.index]
 d.values[d.index]=d.value~='' and d.value or f.default or ''
 if d.index<#fields then
  d.index=d.index+1;f=fields[d.index];d.value='';d.cursor=0;d.prompt=f.label;d.hint=f.hint;d.default=f.default;return
 end
 local x,z,clearance=tonumber(d.values[1]),tonumber(d.values[2]),tonumber(d.values[3]);local label=d.values[4]
 local h=d.values[5]:match('^%s*(.-)%s*$'):lower();if h=='' then h=nil end
 local headings={north=180,south=0,west=270,east=90};local heading=h and (headings[h] or tonumber(h)) or nil
 if not x or not clearance or clearance<1 or clearance>255 or not z or (h and not heading) then notice='Invalid coordinates, heading or clearance (1..255)';dialog=nil;return end
 dialog={kind='plan',destination={x=x,clearance=clearance,z=z,label=label,heading=heading}}
end
local function editField(ev,a)
 local d=dialog;local v,c=d.value,d.cursor
 if ev=='char' or ev=='paste' then
  local input=tostring(a):gsub('[%c]',''):sub(1,128-#v)
  d.value=v:sub(1,c)..input..v:sub(c+1);d.cursor=c+#input
 elseif ev=='key' then
  if a==keys.enter or a==keys.numPadEnter then nextField()
  elseif a==keys.backspace and c>0 then d.value=v:sub(1,c-1)..v:sub(c+1);d.cursor=c-1
  elseif a==keys.delete then d.value=v:sub(1,c)..v:sub(c+2)
  elseif a==keys.left then d.cursor=math.max(0,c-1)
  elseif a==keys.right then d.cursor=math.min(#v,c+1)
  elseif a==keys.home then d.cursor=0
  elseif a==keys['end'] then d.cursor=#v end
 end
end
local function clearDeparture()
 if not fresh() or status.recovering or not status.departurePending or not status.flightId then notice='No pending flight with live Core link';return end
 dialog={kind='depart',planId=status.flightId,destination=status.destination}
end
local function perform(cmd,data)
 dialog={kind='busy'};draw();notice=send(cmd,data);dialog=nil
end
local function confirm()
 local d=dialog;if not d then return end
 if d.kind=='depart' then
  if not fresh() or status.recovering or not status.departurePending or status.flightId~=d.planId then notice='Plan changed or link lost; clearance cancelled';dialog=nil;return end
  perform('depart',{planId=d.planId})
 elseif d.kind=='plan' then perform('plan',d.destination)
 elseif d.kind=='hold' then perform('hold') end
end
local function receive()
 while running do local ev,a,b,c,d=os.pullEvent();local id,p,transport=B.decode(ev,a,b,c,d);if id==core and transport then
  if B.valid(p,'status') then if not seen and notice=='Awaiting core' then notice='Ansluten till Core' end;status=p.body;seen=os.clock() elseif B.valid(p,'ack') and waiting and p.body.id==waiting then acks[p.body.id]=p.body;os.queueEvent('domination_ack') elseif B.valid(p,'receipt') and waiting and p.body.id==waiting then receipt=true;os.queueEvent('domination_ack') end
 end end
end
local function ui()
 draw();if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end;local timer=os.startTimer(.5)
 while running do
  local ev,a,b,c=os.pullEvent();local action
  if ev=='timer' and a==timer then draw();timer=os.startTimer(.5)
  elseif ev=='mouse_click' and a==1 then action=V.action(buttons,b,c)
  elseif ev=='term_resize' then draw()
  elseif dialog and dialog.kind=='input' and (ev=='char' or ev=='paste' or ev=='key') then editField(ev,a);draw() end
  if action then
   if action=='quit' and not dialog then running=false;return
   elseif action=='cancel' then dialog=nil;notice='Cancelled'
   elseif action=='confirm' then confirm()
   elseif action=='nextinfo' and dialog and dialog.kind=='info' then dialog.page=(dialog.page or 1)%3+1
   elseif not dialog then
    if action=='plan' then newFlight()
    elseif action=='depart' then clearDeparture()
    elseif action=='hold' then perform('hold')
    elseif action=='info' then dialog={kind='info'}
    elseif action=='audio' then
     if fresh() and type(status.announcementsEnabled)=='boolean' then perform('set_announcements',{enabled=not status.announcementsEnabled}) end
    elseif action=='ping' then perform('ping') end
   end
   os.cancelTimer(timer);draw();timer=os.startTimer(.5)
  end
 end
end
parallel.waitForAny(receive,ui)
target.setBackgroundColor(colors.black);target.setTextColor(colors.white);target.clear();target.setCursorPos(1,1)
if target.setCursorBlink then target.setCursorBlink(false) end
