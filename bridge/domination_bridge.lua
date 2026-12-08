local B=require('domination_bus');local args={...};local core=tonumber(args[1]);assert(core and core>=0 and core==math.floor(core),'Usage: domination_bridge CORE_ID');assert(core~=os.getComputerID(),'Core ID must differ from Bridge ID');local link=B.open()
local status,seen,notice=nil,nil,'Awaiting core';local serial=0;local running=true
local pending,urgent;local session,lastStatusSequence,sessionStartedUtc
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
-- Queue commands without waiting for a receipt in the UI coroutine.
-- HOLD supersedes an ordinary queued/retrying command and has its own slot.
local function send(cmd,data)
 local hold=cmd=='hold' or cmd=='stop'
 if not status or not session then return 'No Core session; command not sent' end
 if not hold and not fresh() then return 'No live link; command not sent' end
 if status.commandVersion~=3 then return 'Incompatible Core command protocol; update Core' end
 if status.captainId and status.captainId~=os.getComputerID() then return 'Wrong captain ID: Core expects #'..status.captainId end
 if urgent then return 'HOLD awaiting result; check Core' end
 if pending and not hold then return 'Order awaiting result; HOLD remains available' end
 serial=math.max(serial,status.commandSequence or 0)+1
 local id=tostring(os.getComputerID())..'-'..tostring(os.epoch('utc'))..'-'..serial
 local p={id=id,command=cmd,data=data or {},commandVersion=3,coreSession=session,sequence=serial,issuedAt=os.epoch('utc')}
 local q={packet=p,nextAt=0,deadline=os.clock()+20}
 if hold then pending=nil;urgent=q else pending=q end
 return hold and 'HOLD queued; delivery not confirmed' or 'Order queued; awaiting Core'
end
local function sender()
 while running do
  local q=urgent or pending
  if q then
   local now=os.clock()
   if now>=q.deadline then
    if urgent==q then urgent=nil elseif pending==q then pending=nil end
    notice=(q.packet.command=='hold' and 'HOLD result unknown; check Core' or 'Order result unknown; check Core')
    os.queueEvent('domination_ack')
   elseif now>=q.nextAt then
    q.nextAt=now+2
    -- A peripheral call may yield; receive/UI coroutines remain responsive.
    pcall(B.send,core,'command',q.packet)
   end
  end
  sleep(.1)
 end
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
 local d=dialog
 if d.kind=='height' then
  local h=tonumber(d.value)
  if not h or h~=h or h<1 or h>255 then notice='Clearance must be 1..255 blocks';return end
  d.clearance=h;d.kind='height_confirm';return
 end
 local f=fields[d.index]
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
local function openArrival()
 if not fresh() or status.recovering or status.phase~='WAIT_CAPTAIN_DECISION' or not status.arrivalDecisionId then notice='No current arrival decision';return end
 dialog={kind='arrival',planId=status.flightId,planRevision=status.planRevision,decisionId=status.arrivalDecisionId,session=session,searchLimits=status.searchLimits}
end
local function clearDeparture()
 if not fresh() or status.recovering or not status.flightId then notice='No pending flight with live Core link';return end
 if status.resumePending then
  if not status.resumeReady then notice='Resume blocked by Core readiness';return end
  dialog={kind='resume',planId=status.flightId,planRevision=status.planRevision,destination=status.destination,session=session}
 elseif status.departurePending then dialog={kind='depart',planId=status.flightId,planRevision=status.planRevision,destination=status.destination,session=session}
 else notice='No pending flight' end
end
local function perform(cmd,data)
 dialog=nil;notice=send(cmd,data)
end
local function confirm()
 local d=dialog;if not d then return end
 if d.kind=='depart' or d.kind=='resume' then
  local resume=d.kind=='resume'
  if not fresh() or status.recovering or status.flightId~=d.planId or status.planRevision~=d.planRevision or type(d.planRevision)~='number' or d.session~=session or (resume and not(status.resumePending and status.resumeReady)) or (not resume and not status.departurePending) then notice='Plan changed or link lost; clearance cancelled';dialog=nil;return end
  perform(resume and 'resume' or 'depart',{planId=d.planId,planRevision=d.planRevision})
 elseif d.kind=='height_confirm' or d.kind=='search_confirm' then
  if not fresh() or status.recovering or status.phase~='WAIT_CAPTAIN_DECISION' or status.flightId~=d.planId or status.planRevision~=d.planRevision or status.arrivalDecisionId~=d.decisionId or session~=d.session then notice='Arrival decision changed';dialog=nil;return end
  if d.kind=='search_confirm' then
   if not status.searchLimits or not d.searchLimits or status.searchLimits.radius~=d.searchLimits.radius or status.searchLimits.attempts~=d.searchLimits.attempts or status.searchLimits.seconds~=d.searchLimits.seconds then notice='Search limits changed';dialog=nil;return end
   perform('arrival.authorize_search',{planId=d.planId,planRevision=d.planRevision,arrivalDecisionId=d.decisionId})
  else perform('arrival.change_height',{planId=d.planId,planRevision=d.planRevision,arrivalDecisionId=d.decisionId,clearance=d.clearance}) end
 elseif d.kind=='plan' then perform('plan',d.destination)
 elseif d.kind=='hold' then perform('hold') end
end
local function receive()
 while running do
  local ev,a,b,c,d=os.pullEvent();local id,p,transport=B.decode(ev,a,b,c,d)
  if id==core and transport then
   if B.valid(p,'status') then
    local body=p.body
    if B.validStatus(body) then
     local new=body.coreSession~=session
     local older=new and sessionStartedUtc and body.sessionStartedUtc and body.sessionStartedUtc<=sessionStartedUtc
     if not older and (new or not lastStatusSequence or body.statusSequence>lastStatusSequence) then
      if new then
       if urgent or pending then notice='Core restarted; prior order result unknown' end
       urgent,pending=nil,nil;session=body.coreSession;sessionStartedUtc=body.sessionStartedUtc;serial=body.commandSequence
      end
      lastStatusSequence=body.statusSequence;status=body;seen=os.clock()
      if notice=='Awaiting core' then notice='Ansluten till Core' end
     end
    elseif not session then
     status=body;seen=os.clock();notice='Incompatible Core command protocol; update Core'
    end
   elseif B.valid(p,'ack') or B.valid(p,'receipt') then
    local q=urgent or pending;local ack=p.body
    if q and ack.id==q.packet.id and ack.commandVersion==3 and ack.coreSession==session and ack.sequence==q.packet.sequence then
     if p.kind=='receipt' then notice='Core received order; awaiting result'
     elseif type(ack.ok)=='boolean' and type(ack.message)=='string' then
      if urgent==q then urgent=nil else pending=nil end
      notice=(ack.ok and 'OK: ' or 'REJECTED: ')..ack.message
     end
     os.queueEvent('domination_ack')
    end
   end
  end
 end
end
local function ui()
 draw();if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end;local timer=os.startTimer(.5)
 while running do
  local ev,a,b,c=os.pullEvent();local action
  if ev=='timer' and a==timer then draw();timer=os.startTimer(.5)
  elseif ev=='mouse_click' and a==1 then action=V.action(buttons,b,c)
  elseif ev=='term_resize' or ev=='domination_ack' then draw()
  elseif dialog and (dialog.kind=='input' or dialog.kind=='height') and (ev=='char' or ev=='paste' or ev=='key') then editField(ev,a);draw() end
  if action then
   if action=='quit' and not dialog then running=false;return
   elseif action=='cancel' then dialog=nil;notice='Cancelled'
   elseif action=='hold' then perform('hold')
   elseif action=='confirm' then confirm()
   elseif action=='search' and dialog and dialog.kind=='arrival' and dialog.searchLimits then
    dialog.kind='search_confirm';dialog.destination=status.destination
   elseif action=='height' and dialog and dialog.kind=='arrival' then
    dialog.kind='height';dialog.value='';dialog.cursor=0;dialog.prompt='Ny central markfrigång (1..255)';dialog.hint='Enter för att granska'
   elseif action=='nextinfo' and dialog and dialog.kind=='info' then dialog.page=(dialog.page or 1)%3+1
   elseif not dialog then
    if action=='arrival' then openArrival()
    elseif action=='plan' then newFlight()
    elseif action=='depart' then clearDeparture()
    elseif action=='info' then dialog={kind='info'}
    elseif action=='audio' then
     if fresh() and type(status.announcementsEnabled)=='boolean' then perform('set_announcements',{enabled=not status.announcementsEnabled}) end
    elseif action=='ping' then perform('ping') end
   end
   os.cancelTimer(timer);draw();timer=os.startTimer(.5)
  end
 end
end
parallel.waitForAny(receive,ui,sender)
target.setBackgroundColor(colors.black);target.setTextColor(colors.white);target.clear();target.setCursorPos(1,1)
if target.setCursorBlink then target.setCursorBlink(false) end
