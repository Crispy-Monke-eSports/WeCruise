-- wecruise-auto-discovery
local B=require('domination_bus')
local hint=wecruise_core_id or tonumber((...))
local core,link
local function openLink()
 local ok,result=pcall(B.open)
 link=ok and result or nil
end
openLink()
local Q=require('domination_bridge_commands');local commands=Q.new(os.getComputerID(),os.clock,function()return os.epoch('utc') end,hint)
local status,notice=nil,'Awaiting core';local running=true
local V=require('domination_bridge_pocket_view');local G=require('domination_bridge_graphics')
-- Always use the computer's own terminal, never an external monitor.
local target=term.current()
assert(target.isColor and target.isColor(),'Advanced Pocket Computer or Advanced Computer required')
G.palette(target)
local canvas,W,H,buttons,dialog;local page='home';local detail;local offset=0;local draft;local nextLink=0
local function fresh()return commands:fresh() end
local function draw()
 if dialog and dialog.session and (not fresh() or commands.session~=dialog.session or (dialog.orderRevision~=nil and status.orderRevision~=dialog.orderRevision) or
   ((dialog.planId or dialog.kind=='plan') and (status.flightId~=dialog.planId or status.planRevision~=dialog.planRevision)) or
   (dialog.decisionId and status.arrivalDecisionId~=dialog.decisionId)) then
  if dialog.kind=='plan' then draft=dialog.editor end
  dialog=nil;notice='Bekräftelse utgången';offset=0
 end
 local w,h=target.getSize()
 if not canvas or w~=W or h~=H then W,H=w,h;canvas=window.create(target,1,1,w,h,false) end
 canvas.setVisible(false)
 buttons,offset=V.draw(canvas,{status=status,fresh=fresh(),notice=notice,link=link or 'OFFLINE',core=core,computer=os.getComputerID(),dialog=dialog,page=page,detail=detail,offset=offset,session=commands.session,busy=commands.pending~=nil or commands.urgent~=nil,holdBusy=commands.urgent~=nil,hasDraft=draft~=nil,age=commands.seen and os.clock()-commands.seen,commit=wecruise_program_commit})
 canvas.setVisible(true)
end
-- Queue commands without waiting for a receipt in the UI coroutine.
-- HOLD supersedes an ordinary queued/retrying command and has its own slot.
local function sender()
 while running do
  local packet,result=commands:nextSend()
  if result then notice=result;os.queueEvent('domination_ack') end
  -- The transport may yield; receive/UI coroutines remain responsive.
  if packet and link and core then pcall(B.send,core,'command',packet) end
  sleep(.1)
 end
end
local fields={
 {label='X'}, {label='Z'},
 {label='Markfrigång (b)',default='1'}, {label='Destination',default='Destination'},
 {label='Slutkurs',hint='N/S/V/Ö eller grader; tom=auto'},
}
local function newFlight()
 if not fresh() or not commands.session then notice='Ingen aktuell Core-länk';return end
 if status.recovering then notice='Sensoråterhämtning pågår';return end
 if status.phase=='FAULT' or status.faultLatched or status.resumeAvailable then notice='Kvittera och välj fortsättning först';return end
 page='plan';offset=0;dialog=draft or {kind='input',index=1,values={},value='',cursor=0,prompt=fields[1].label};draft=nil
end
local function nextField()
 local d=dialog;d.error=nil
 if d.kind=='height' then
  local h=tonumber(d.value)
  if not h or h~=h or h<1 or h>255 then d.error='Ange 1-255 block.';return end
  d.clearance=h;d.kind='height_confirm';return
 end
 local f=fields[d.index]
 d.values[d.index]=d.value~='' and d.value or f.default or ''
 if d.index<#fields then
  d.index=d.index+1;f=fields[d.index];d.value=d.values[d.index] or '';d.cursor=#d.value;d.prompt=f.label;d.hint=f.hint;d.default=f.default;return
 end
 local x,z,clearance=tonumber(d.values[1]),tonumber(d.values[2]),tonumber(d.values[3]);local label=d.values[4]:sub(1,48)
 local h=d.values[5]:match('^%s*(.-)%s*$'):lower();if h=='' then h=nil end
 local headings={north=180,south=0,west=270,east=90,n=180,s=0,v=270,w=270,e=90,['ö']=90,['Ö']=90,[string.char(214)]=90,[string.char(246)]=90,o=90};local heading=h and (headings[h] or tonumber(h)) or nil
 local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
 if not finite(x) or math.abs(x)>29999984 or not finite(z) or math.abs(z)>29999984 or not finite(clearance) or clearance<1 or clearance>255 or (h and not finite(heading)) then
  local bad
  if not finite(x) or math.abs(x)>29999984 then bad=1
  elseif not finite(z) or math.abs(z)>29999984 then bad=2
  elseif not finite(clearance) or clearance<1 or clearance>255 then bad=3 else bad=5 end
  d.index=bad;local f=fields[bad];d.value=d.values[bad] or '';d.cursor=#d.value;d.prompt=f.label;d.hint=f.hint;d.default=f.default
  d.error=bad==3 and 'Ange 1-255 block.' or bad==5 and 'Ange en giltig kurs.' or 'Ogiltig koordinat.';return
 end
 if not fresh() or not commands.session then draft=d;dialog=nil;notice='Ingen aktuell Core-länk';return end
 dialog={kind='plan',destination={x=x,clearance=clearance,z=z,label=label,heading=heading and heading%360 or nil},mode='wait',session=commands.session,orderRevision=status.orderRevision,planId=status.flightId,planRevision=status.planRevision,editor=d}
 offset=0
end
local function editField(ev,a)
 local d=dialog;local v,c=d.value,d.cursor;d.error=nil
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
 if not fresh() or status.recovering or status.phase~='WAIT_CAPTAIN_DECISION' or not status.arrivalDecisionId then notice='Inget aktuellt ankomstbeslut';return end
 dialog={kind='arrival',planId=status.flightId,planRevision=status.planRevision,decisionId=status.arrivalDecisionId,session=commands.session,orderRevision=status.orderRevision,searchLimits=status.searchLimits}
end
local function clearDeparture()
 if not fresh() or status.recovering or not status.flightId then notice='Ingen aktuell väntande färd';return end
 if status.departurePending then dialog={kind='depart',planId=status.flightId,planRevision=status.planRevision,destination=status.destination,session=commands.session,orderRevision=status.orderRevision}
 else notice='Ingen väntande färd' end
end
local function perform(cmd,data)
 dialog=nil;offset=0;notice=commands:enqueue(cmd,data)
end
local function confirm()
 local d=dialog;if not d then return end
 if d.orderRevision~=nil and (not status or status.orderRevision~=d.orderRevision) then
  if d.kind=='plan' then draft=d.editor end
  dialog=nil;notice='Orderläget ändrat';return
 end
 if d.kind=='depart' then
  if not fresh() or status.recovering or status.flightId~=d.planId or status.planRevision~=d.planRevision or type(d.planRevision)~='number' or d.session~=commands.session or not status.departurePending then notice='Plan eller anslutning ändrad';dialog=nil;return end
  perform('depart',{planId=d.planId,planRevision=d.planRevision})
 elseif d.kind=='height_confirm' or d.kind=='search_confirm' then
  if not fresh() or status.recovering or status.phase~='WAIT_CAPTAIN_DECISION' or status.flightId~=d.planId or status.planRevision~=d.planRevision or status.arrivalDecisionId~=d.decisionId or commands.session~=d.session then notice='Ankomstbeslut ändrat';dialog=nil;return end
  if d.kind=='search_confirm' then
   if not status.searchLimits or not d.searchLimits or status.searchLimits.radius~=d.searchLimits.radius or status.searchLimits.attempts~=d.searchLimits.attempts or status.searchLimits.seconds~=d.searchLimits.seconds then notice='Sökgränser ändrade';dialog=nil;return end
   perform('arrival.authorize_search',{planId=d.planId,planRevision=d.planRevision,arrivalDecisionId=d.decisionId})
  else perform('arrival.change_height',{planId=d.planId,planRevision=d.planRevision,arrivalDecisionId=d.decisionId,clearance=d.clearance}) end
 elseif d.kind=='manual_confirm' then
  if not fresh() or status.recovering or commands.session~=d.session or status.manualOverrideAvailable~=true then dialog=nil;notice='Manual override ej tillgänglig';return end
  perform('manual_override',{direction=d.direction})
 elseif d.kind=='test_confirm' then
  if not fresh() or status.recovering or commands.session~=d.session or not status.testFlightAvailable then dialog=nil;notice='Testbeslut utgånget';return end
  perform('test_flight')
 elseif d.kind=='plan' then
  if not fresh() or status.recovering or commands.session~=d.session or status.flightId~=d.planId or status.planRevision~=d.planRevision or (status.armed and status.phase~='ARRIVED' and not status.departurePending) then
   notice='Plan eller länk ändrad';draft=d.editor;dialog=nil;return
  end
  perform(d.mode=='direct' and 'plan_and_depart' or 'plan',d.destination)
 elseif d.kind=='hold' then perform('hold') end
end
local function receive()
 while running do
  local ev,a,b,c,d=os.pullEvent();local id,p,transport=B.decode(ev,a,b,c,d)
  if transport then
   if B.valid(p,'status') then
    local accepted,result=commands:acceptStatus(p.body,id)
    if accepted then
     core,status=commands.discovery.id,commands.status
     if result then notice=result elseif notice=='Awaiting core' then notice='Ansluten till Core' end
    elseif result then notice=result end
   elseif id==core and (B.valid(p,'ack') or B.valid(p,'receipt')) then
    local result=commands:reply(p.kind,p.body)
    if result then notice=result;os.queueEvent('domination_ack') end
   end
  end
 end
end
local function ui()
 draw();if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end;local timer=os.startTimer(.5)
 while running do
  local ev,a,b,c=os.pullEvent();local action
  if ev=='timer' and a==timer then
   if not link and os.clock()>=nextLink then openLink();nextLink=os.clock()+2 end
   draw();timer=os.startTimer(.5)
  elseif ev=='peripheral' or ev=='peripheral_detach' then
   commands:detach();link=nil;openLink();draw()
  elseif ev=='mouse_scroll' then offset=math.max(0,offset+a);draw()
  elseif ev=='mouse_click' and a==1 then action=V.action(buttons,b,c)
  elseif ev=='term_resize' or ev=='domination_ack' then draw()
  elseif dialog and (dialog.kind=='input' or dialog.kind=='height') and (ev=='char' or ev=='paste' or ev=='key') then editField(ev,a);offset=0;draw() end
  if action then
   if action:sub(1,4)=='tab:' then
    if dialog and dialog.kind=='input' then draft=dialog elseif dialog and dialog.kind=='plan' then draft=dialog.editor end
    dialog=nil;page=action:sub(5);detail=nil;offset=0
   elseif action=='scroll_up' then offset=math.max(0,offset-5)
   elseif action=='scroll_down' then offset=offset+5
   elseif action:sub(1,7)=='detail:' then
    if dialog and dialog.kind=='input' then draft=dialog elseif dialog and dialog.kind=='plan' then draft=dialog.editor end
    dialog=nil;page='more';detail=action:sub(8);offset=0
   elseif action=='back' then detail=nil;dialog=nil;offset=0
   elseif action=='nextfield' and dialog and (dialog.kind=='input' or dialog.kind=='height') then nextField();offset=0
   elseif action=='prevfield' and dialog and dialog.kind=='input' and dialog.index>1 then
    local d=dialog;d.values[d.index]=d.value;d.index=d.index-1;local f=fields[d.index]
    d.value=d.values[d.index] or '';d.cursor=#d.value;d.prompt=f.label;d.hint=f.hint;d.default=f.default;offset=0
   elseif action=='editplan' and dialog and dialog.kind=='plan' then dialog=dialog.editor;offset=0
   elseif action=='mode_wait' and dialog and dialog.kind=='plan' then dialog.mode='wait'
   elseif action=='mode_direct' and dialog and dialog.kind=='plan' then dialog.mode='direct'
   elseif action=='quit' and not dialog then running=false;return
   elseif action=='cancel' then dialog=nil;draft=nil;offset=0;notice='Avbrutet'
   elseif action=='hold' then perform('hold')
   elseif action=='resume_fault' then
    if fresh() and status and status.resumeAvailable then dialog=nil;perform('resume_fault') end
   elseif action=='ack_fault' then
    if fresh() and status and (status.phase=='FAULT' or status.faultLatched) and status.faultAckReady==true then dialog=nil;perform('ack_fault') end
   elseif action=='confirm' then confirm()
   elseif action=='search' and dialog and dialog.kind=='arrival' and dialog.searchLimits then
    dialog.kind='search_confirm';dialog.destination=status.destination;offset=0
   elseif action=='height' and dialog and dialog.kind=='arrival' then
    dialog.kind='height';dialog.value='';dialog.cursor=0;dialog.prompt='Mittfrigång (b)';dialog.hint='1-255';offset=0
   elseif action=='manual_forward' or action=='manual_reverse' then
    if fresh() and status.manualOverrideAvailable then dialog={kind='manual_confirm',direction=action=='manual_forward' and 'forward' or 'reverse',session=commands.session,orderRevision=status.orderRevision};offset=0 end
   elseif action=='manual_off' then perform('manual_override',{direction='off'})
   elseif action=='test' and not dialog then
    if fresh() and status.testFlightAvailable then dialog={kind='test_confirm',session=commands.session,orderRevision=status.orderRevision};offset=0 end
   elseif not dialog then
    if action=='arrival' then page='plan';offset=0;openArrival()
    elseif action=='plan' then newFlight()
    elseif action=='depart' then page='plan';offset=0;clearDeparture()
    elseif action=='info' then page='more';detail='diagnostic';offset=0
    elseif action=='recording_start' then
     if fresh() and status.recorder and status.recorder.canStart==true then perform('recording.start') end
    elseif action=='recording_stop' then
     if fresh() and status.recorder and status.recorder.canStop==true then perform('recording.stop') end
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

