-- Graphical bridge dashboard. The renderer returns the exact active mouse-click regions.
local G=require('domination_bridge_graphics');local B=require('domination_bus');local C=G.C
local V={}
local phases={STANDBY='KLAR FÖR AVGÅNG',WAIT_CLEARANCE='INVÄNTAR KLARTECKEN',DEPART='STIGER',REALIGN='RIKTAR SKEPPET',CRUISE='UNDER FÄRD',ALT_HOLD='UNDER FÄRD',ALIGN='RIKTAR INFÖR ANKOMST',DESCEND='NEDSTIGNING',ARRIVED='FRAMME',HOLD='PAUSAD',FAULT='SYSTEMFEL',ESTOP='NÖDSTOPP'}
local function native(s)
 return tostring(s or ''):gsub('Å',string.char(197)):gsub('Ä',string.char(196)):gsub('Ö',string.char(214)):gsub('å',string.char(229)):gsub('ä',string.char(228)):gsub('ö',string.char(246))
end
local function text(t,x,y,w,s,fg,bg)
 B.write(t,x,y,native(s):sub(1,math.max(0,w)),fg or C.white,bg or C.navy)
end
local function centered(t,x,y,w,s,fg,bg)
 local str=native(s);text(t,x+math.max(0,math.floor((w-#str)/2)),y,w,s,fg,bg)
end
local function hit(b,x,y)return x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h end
function V.action(buttons,x,y)
 for _,b in ipairs(buttons or {}) do if hit(b,x,y) then return b.id end end
end
function V.draw(t,m)
 G.target(t);local w,h=t.getSize();local buttons={}
 t.setBackgroundColor(C.navy);t.clear()
 local function button(x,y,bw,bh,label,id,bg,enabled)
  if bw<1 or bh<1 then return end
  G.rect(x,y,bw,bh,bg or C.panel)
  if not G.big(x,y,bw,bh,label,enabled==false and C.dim or C.white,bg or C.panel,1,true) then centered(t,x,y+math.floor((bh-1)/2),bw,label,enabled==false and C.dim or C.white,bg or C.panel) end
  if enabled~=false then buttons[#buttons+1]={x=x,y=y,w=bw,h=bh,id=id} end
 end
 local s=m.fresh and m.status or {};local d=s.destination;local phase=s.recovering and 'STABILISERAR' or phases[s.phase] or 'INGEN ANSLUTNING'
 if s.departurePending and s.phase~='FAULT' then phase=phases.WAIT_CLEARANCE elseif s.phase=='DEPART' and s.radarReady==false then phase='INVÄNTAR RADAR' end
 local phaseColor=(s.phase=='FAULT' or s.phase=='ESTOP') and C.red or (not m.fresh or s.departurePending or s.phase=='HOLD') and C.amber or C.green
 local allow=m.fresh and (not s.captainId or s.captainId==m.computer)
 local canPlan=allow and (not s.armed or s.phase=='ARRIVED' or s.departurePending)
 local large=w>=36 and h>=23
 local desktop=not large and w>=40 and h>=17
 local hh=large and math.min(7,math.max(5,math.floor(h*.17))) or desktop and 4 or 3
 G.rect(1,1,w,hh-1,C.head)
 local lw=G.logo(2,1,math.min(14,math.floor(w*.27)),hh-1)
 if lw==0 then lw=math.min(6,math.floor(w/4));G.rect(1,1,lw,hh-1,C.accent);G.big(1,1,lw,hh-1,'WE',C.white,C.accent,2) end
 local tx=lw+3;local tw=w-tx
 if large then
  G.big(tx,1,tw,hh-3,'WECRUISE / BRYGGA',C.white,C.head,2)
  centered(t,tx,hh-2,tw,'En del av WeAB Group',C.muted,C.head)
  centered(t,tx,hh-1,tw,'LZ 01 Domination',C.muted,C.head)
 else centered(t,tx,1,tw,'WECRUISE / BRYGGA',C.white,C.head);if desktop then centered(t,tx,2,tw,'En del av WeAB Group',C.muted,C.head);centered(t,tx,3,tw,'LZ 01 Domination',C.muted,C.head) else centered(t,tx,2,tw,'LZ 01 Domination',C.muted,C.head) end end
 G.rect(1,hh,w,1,C.accent)
 local y=hh+1
 text(t,2,y,w-2,'Core #'..m.core..' / '..(m.fresh and 'ONLINE' or 'OFFLINE')..' / '..m.link,m.fresh and C.green or C.amber)
 y=y+1
 local noticeY=h-1
 if m.dialog and m.dialog.kind=='info' then
  centered(t,2,y,w-2,'FLYGTELEMETRI',C.accent,C.navy);y=y+1
  local items={
   {'KOORDINATER X / Z',G.grouped(s.x,1)..' / '..G.grouped(s.z,1)},
   {'HÖJD / MARKFRIGÅNG',G.number(s.y,1)..' / '..G.number(s.groundClearance,1)},
   {'FART / VERTIKALFART',G.number(s.speed,2)..' / '..G.number(s.vy,2)},
   {'KURS / SLUTKURS',G.number(s.heading,0)..' / '..G.number(s.arrivalHeading,0)},
   {'MÅLFRIGÅNG',G.number(d and d.clearance,1)},
   {'ETA / BLOCK KVAR',G.eta(s.etaSeconds)..' / '..G.grouped(s.distanceRemaining,0)},
   {'GYRO / DRIVGRÄNS', (s.leveling and 'ON' or 'WAIT')..' / '..G.number(s.driveLimit,0)..' RPM'},
   {'RADAR',tostring(s.radarKind or '--')},
   {'BRYGGA / GODKÄNT ID',tostring(m.computer)..' / '..tostring(s.captainId or '--')},
   {'RX / RN / RAW / REJ',tostring(s.linkRx or '--')..' / '..tostring(s.linkRednet or '--')..' / '..tostring(s.linkRaw or '--')..' / '..tostring(s.linkRejected or '--')},
  }
  local bh=large and 3 or desktop and 2 or 1;local by=noticeY-bh-1
  local cols=w>=48 and 2 or 1;local cw=math.floor((w-3)/cols)
  local rowH=by-y>=math.ceil(#items/cols)*2 and 2 or 1
  for i,it in ipairs(items) do
   local xx=2+(i-1)%cols*(cw+1);local yy=y+math.floor((i-1)/cols)*rowH
   if yy+rowH<=by then
    if rowH==2 then text(t,xx,yy,cw,it[1],C.muted,C.panel);text(t,xx,yy+1,cw,it[2],C.white,C.panel)
    else local label=it[1];local value=it[2];if #native(label..': '..value)>cw then label=label:match('^[^ /]+') or label end;text(t,xx,yy,cw,label..': '..value,C.white,C.navy) end
   end
  end
  button(2,by,w-3,bh,'TILLBAKA','cancel',C.panel)
 elseif m.dialog then
  local dlg=m.dialog;local title=dlg.kind=='depart' and 'AVGÅNGSKLARTECKEN' or dlg.kind=='hold' and 'AVBRYT / HÅLL' or dlg.kind=='plan' and 'SPARA FLYGPLAN' or dlg.kind=='input' and 'PLANERA FLYGNING' or 'SKICKAR ORDER'
  local top=y;local titleH=large and 3 or 1
  if not G.big(2,top,w-2,titleH,title,C.accent,C.navy,2) then centered(t,2,top,w-2,title,C.accent,C.navy) end
  y=top+titleH
  if dlg.destination then
   local q=dlg.destination
   text(t,2,y,w-2,'Mål: '..tostring(q.label or '?'));y=y+1
   text(t,2,y,w-2,'X '..G.grouped(q.x,1)..'   Z '..G.grouped(q.z,1));y=y+1
   text(t,2,y,w-2,'Markfrigång '..G.number(q.clearance,1)..' block');y=y+1
  end
  local caption=dlg.kind=='depart' and 'Kontrollera fri väg uppåt och framåt.' or dlg.kind=='hold' and 'Flygplan avbryts. Stabilisering fortsätter.' or dlg.kind=='plan' and 'Sparar nästa mål. Skeppet avgår inte.' or dlg.kind=='input' and 'Ange uppgifter på datorns tangentbord.' or 'Inväntar svar från Core.'
  if y<noticeY-2 then text(t,2,y,w-2,caption,C.muted);y=y+1 end
  if dlg.kind=='input' then
   local bh=large and 3 or desktop and 2 or 1;local by=noticeY-bh-1
   if y<by then text(t,2,y,w-2,(dlg.index and (dlg.index..'/5  ') or '')..(dlg.prompt or 'Ange värde'),C.accent);y=y+1 end
   if y<by then
    local v=dlg.value or '';local cursor=dlg.cursor or 0;local width=w-4;local offset=math.max(0,cursor-width+1)
    G.rect(2,y,w-3,1,C.panel)
    text(t,3,y,width,v:sub(offset+1,offset+width),C.white,C.panel)
    text(t,3+cursor-offset,y,1,v:sub(cursor+1,cursor+1)~='' and v:sub(cursor+1,cursor+1) or ' ',C.navy,C.accent)
    y=y+1
   end
   if y<by then text(t,2,y,w-2,dlg.hint or (dlg.default and ('Standard: '..dlg.default) or 'Enter = nästa fält'),C.muted);y=y+1 end
   if y<by and dlg.hint then text(t,2,y,w-2,'Enter = nästa fält',C.muted) end
   button(2,by,w-3,bh,'AVBRYT','cancel',C.panel)
  elseif dlg.kind~='busy' then
   local bh=large and 3 or desktop and 2 or 1;local by=noticeY-bh-1;local bw=math.floor((w-3)/2)
   button(2,by,bw,bh,'AVBRYT','cancel',C.panel)
   local valid=allow and (dlg.kind~='depart' or (s.departurePending and s.flightId==dlg.planId))
   button(3+bw,by,w-bw-3,bh,dlg.kind=='depart' and 'AVGÅ' or dlg.kind=='plan' and 'SPARA' or 'HÅLL','confirm',dlg.kind=='hold' and C.red or C.done,valid)
   if by-1>y then centered(t,2,by-1,w-2,'Klicka för att bekräfta eller avbryta.',C.muted,C.navy) end
  end
 else
  local controlsH=large and 7 or desktop and 5 or 3;local cy=noticeY-controlsH
  local avail=cy-y-1
  if large and avail>=8 then
   local dh=math.min(4,math.max(2,math.floor(avail*.3)));local label=d and ((s.departurePending and 'NÄSTA: ' or 'MÅL: ')..tostring(d.label or 'DESTINATION')) or 'INVÄNTAR FLYGPLAN'
   if not G.big(2,y,w-2,dh,label,C.white,C.navy,3) then centered(t,2,y,w-2,label,C.white,C.navy) end
   y=y+dh
   if not G.big(2,y,w-2,2,phase,phaseColor,C.navy,1) then centered(t,2,y,w-2,phase,phaseColor,C.navy) end;y=y+2
   local cw=math.floor((w-3)/2);local rh=math.floor((cy-y-1)/2)
   local items={{'FART',G.number(s.speed,2)..' b/s'},{'HÖJD Y',G.grouped(s.y,1)},{'BLOCK KVAR',G.grouped(s.distanceRemaining,0)},{'MARKFRIGÅNG',G.number(s.groundClearance,1)}}
   if rh>=2 then
    for i,it in ipairs(items) do local xx=2+(i-1)%2*(cw+1);local yy=y+math.floor((i-1)/2)*(rh+1);if yy+rh<=cy then
     G.rect(xx,yy,cw,rh,C.panel);centered(t,xx,yy,cw,it[1],C.muted,C.panel)
     if not G.big(xx,yy+1,cw,rh-1,it[2],C.white,C.panel,3) then centered(t,xx,yy+1,cw,it[2],C.white,C.panel) end
    end end
   end
  else
   text(t,2,y,w-2,phase,phaseColor);y=y+1
   if y<cy then text(t,2,y,w-2,d and ((s.departurePending and 'Nästa: ' or 'Mål: ')..tostring(d.label)) or 'Inväntar flygplan');y=y+1 end
   if y<cy then text(t,2,y,w-2,'X '..G.grouped(s.x,0)..' / Y '..G.number(s.y,1)..' / Z '..G.grouped(s.z,0));y=y+1 end
   if y<cy then text(t,2,y,w-2,'Fart '..G.number(s.speed,2)..' | Kurs '..G.number(s.heading,0));y=y+1 end
   if y<cy then text(t,2,y,w-2,'Mark '..G.number(s.groundClearance,1)..' | Kvar '..G.grouped(s.distanceRemaining,0));y=y+1 end
   if y<cy then text(t,2,y,w-2,'Gyro '..(s.leveling and 'ON' or 'WAIT')..' | RPM '..G.number(s.driveLimit,0),C.muted) end
  end
  local bh=large and 3 or desktop and 2 or 1;local gap=(large or desktop) and 1 or 0;local bw=math.floor((w-3)/2)
  button(2,cy,bw,bh,'PLANERA','plan',C.panel,canPlan)
  button(3+bw,cy,w-bw-3,bh,'AVGÅNG','depart',C.done,allow and s.departurePending and s.flightId~=nil)
  local yy=cy+bh+gap;local tw=math.floor((w-5)/4)
  button(2,yy,tw,bh,'HÅLL','hold',C.panel,allow)
  button(3+tw,yy,tw,bh,'LÄNK','ping',C.panel,allow)
  button(4+tw*2,yy,tw,bh,'DATA','info',C.panel,true)
  button(5+tw*3,yy,w-5-tw*3,bh,'STÄNG','quit',C.panel,true)
 end
 G.rect(1,noticeY,w,2,C.head)
 text(t,2,noticeY,w-2,m.notice or '',C.amber,C.head)
 local detail=s.issue or (m.fresh and ('Gyro '..(s.leveling and 'ON' or 'WAIT')..' | Radar '..tostring(s.radarKind or '--')..' | Kurs '..G.number(s.heading,0)) or 'Kontrollera anslutningen')
 text(t,2,h,w-2,detail,C.muted,C.head)
 return buttons
end
return V
