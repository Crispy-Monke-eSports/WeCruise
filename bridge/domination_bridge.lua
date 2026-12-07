local B=require('domination_bus');local args={...};local core=tonumber(args[1]);assert(core and core>=0 and core==math.floor(core),'Usage: domination_bridge CORE_ID');assert(core~=os.getComputerID(),'Core ID must differ from Bridge ID');local link=B.open()
local status,seen,notice=nil,nil,'Awaiting core';local serial=0;local running=true;local acks={};local waiting=nil;local receipt=false
local function line(y,s,fg,bg) local w=term.getSize();term.setBackgroundColor(bg or colors.black);term.setTextColor(fg or colors.white);term.setCursorPos(1,y);term.clearLine();B.write(term,1,y,s,fg,bg) end
local function draw()
 local w,h=term.getSize();term.setBackgroundColor(colors.black);term.clear()
 line(1,' '..B.ship..' / BRIDGE',colors.white,colors.blue)
 line(3,' '..B.operator..' - '..B.group,colors.lightGray)
 local fresh=seen and os.clock()-seen<3
 line(2,' Core '..core..' | '..link..' | '..(fresh and 'ONLINE' or 'NO LIVE LINK'),fresh and colors.lime or colors.orange)
 if fresh then
  line(4,' '..status.phase..'  |  '..status.message,colors.cyan)
  line(5,string.format(' XYZ %.1f / %.1f / %.1f',status.x,status.y,status.z))
  line(6,' Speed '..B.num(status.speed,'%.2f')..' b/s  |  Heading '..B.num(status.heading)..' deg')
  line(7,' Gyro '..(status.leveling and 'ON' or 'WAIT')..' | Cap '..B.num(status.driveLimit,'%.0f')..' RPM | V/S '..B.num(status.vy,'%.2f'))
  local d=status.destination;line(8,d and string.format(' To %s (%.1f, %.1f)',d.label,d.x,d.z) or ' No destination')
  line(9,' Remaining '..B.num(status.distanceRemaining,'%.0f')..' blocks  |  ETA XZ '..B.time(status.etaSeconds))
 end
 line(10,' Ground '..B.num(fresh and status.groundClearance,'%.2f')..' | Target '..B.num(fresh and status.destination and status.destination.clearance)..' blocks',colors.lightGray)
 line(11,' [G] New flight  [H] Hold / abort',colors.white,colors.gray)
 line(12,' [T] Test link   [Q] Close console',colors.lightGray)
 line(13,' '..tostring(fresh and (status.issue or ('Radar: '..status.radarKind)) or '--'),colors.lightGray)
 if fresh and h>=17 then
  line(14,' Bridge #'..os.getComputerID()..' | Allowed #'..tostring(status.captainId or '?'),status.captainId and status.captainId~=os.getComputerID() and colors.orange or colors.lightGray)
  if h>=19 then line(15,' Core RX '..tostring(status.linkRx or '?')..' | RN '..tostring(status.linkRednet or '?')..' RAW '..tostring(status.linkRaw or '?')..' REJ '..tostring(status.linkRejected or '?'),colors.lightGray) end
 end
 local msg=tostring(notice or '');local width=math.max(1,w-2);local rows=math.min(3,math.max(1,math.ceil(#msg/width)));for i=1,rows do local part=msg:sub((i-1)*width+1,i*width);if i==rows and #msg>rows*width then part=part:sub(1,math.max(0,width-3))..'...' end;line(h-rows+i-1,' '..part,colors.yellow) end;term.setCursorPos(1,h)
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
local function ask(label,default)
 term.setBackgroundColor(colors.black);term.setTextColor(colors.white);write(label..(default and (' ['..default..']') or '')..': ');local r=read();if r=='' then return default end;return r
end
local function newFlight()
 term.clear();term.setCursorPos(1,1);print('NEW FLIGHT | cruise altitude automatic');print('XZ refers to the ship logical pose.');print('Confirm clear vertical paths and flight corridor.');print('')
 local x=tonumber(ask('Destination X'));local z=tonumber(ask('Destination Z'));local clearance=tonumber(ask('Blocks above ground','1'));local label=ask('Destination name','Destination');local h=ask('Arrival direction (north/south/west/east, blank = inbound)')
 if h then h=h:match('^%s*(.-)%s*$'):lower();if h=='' then h=nil end end
 local headings={north=180,south=0,west=270,east=90};local heading=h and (headings[h] or tonumber(h)) or nil
 if not x or not clearance or clearance<1 or clearance>255 or not z or (h and not heading) then notice='Invalid coordinates, heading or clearance (1..255)';return end
 print(string.format('Fly to X %.2f Z %.2f, ground clearance %.2f',x,z,clearance));print('Fly direct. A new order replaces the current route.');if ask('Type FLY to depart')~='FLY' then notice='Cancelled';return end
 notice=send('go',{x=x,clearance=clearance,z=z,label=label,heading=heading})
end
local function receive()
 while running do local ev,a,b,c,d=os.pullEvent();local id,p,transport=B.decode(ev,a,b,c,d);if id==core and transport then
  if B.valid(p,'status') then status=p.body;seen=os.clock() elseif B.valid(p,'ack') and waiting and p.body.id==waiting then acks[p.body.id]=p.body;os.queueEvent('domination_ack') elseif B.valid(p,'receipt') and waiting and p.body.id==waiting then receipt=true;os.queueEvent('domination_ack') end
 end end
end
local function ui()
 local timer=os.startTimer(0)
 while running do
  local ev,a=os.pullEvent()
  if ev=='timer' and a==timer then draw();timer=os.startTimer(0.5)
  elseif ev=='char' then local k=a:lower();if k=='q' then running=false;return end
   if k=='t' then notice=send('ping') elseif k=='g' then newFlight() elseif k=='h' then notice=send('hold') end
   os.cancelTimer(timer);draw();timer=os.startTimer(0.5)
  end
 end
end
parallel.waitForAny(receive,ui);term.setBackgroundColor(colors.black);term.clear();term.setCursorPos(1,1)
