-- Graphical bridge dashboard. The renderer returns the exact active mouse-click regions.
local G=require('domination_bridge_graphics');local B=require('domination_bus');local C=G.C
local V={}
local phases={STANDBY='KLAR FÖR AVGÅNG',WAIT_CLEARANCE='INVÄNTAR KLARTECKEN',DEPART='STIGER',REALIGN='RIKTAR SKEPPET',CRUISE='UNDER FÄRD',ALT_HOLD='UNDER FÄRD',ALIGN='RIKTAR INFÖR ANKOMST',SEARCH_SITE='SÖKER ANKOMSTPLATS',WAIT_CAPTAIN_DECISION='ANKOMST BLOCKERAD',DESCEND='NEDSTIGNING',ARRIVED='FRAMME',HOLD='PAUSAD',SENSOR_RECOVERY='SENSORÅTERHÄMTNING',FAULT='SYSTEMFEL',ESTOP='NÖDSTOPP'}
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
  -- Native terminal lettering for EVERY control, with the same baseline and size.
  -- Pixel-font fallbacks previously made only some labels enormous.
  centered(t,x,y+math.floor(bh/2),bw,label,enabled==false and C.dim or C.white,bg or C.panel)
  if enabled~=false then buttons[#buttons+1]={x=x,y=y,w=bw,h=bh,id=id} end
 end
 local s=m.fresh and m.status or {};local d=s.destination;local phase=phases[s.phase] or 'INGEN ANSLUTNING'
 if s.departurePending and s.phase~='FAULT' and not s.recovering then phase=phases.WAIT_CLEARANCE elseif s.phase=='DEPART' and s.radarReady==false then phase='INVÄNTAR RADAR' end
 if s.testFlight and s.testFlight.stage~='RETURN' then phase='TEST '..s.testFlight.stage..' '..s.testFlight.index..'/4' end
 if s.returning and s.phase~='FAULT' and not s.recovering then phase='ÅTERTAR POSITION / '..(phases[s.phase] or '') end
 if s.siteSearch and s.siteSearch.stage=='EXHAUSTED' and s.phase=='SEARCH_SITE' then phase='SÖKNING AVSLUTAD / HÅLLER' end
 if s.phase=='ARRIVED' and s.parkedStatus=='REVALIDATING' then phase='FRAMME / HÅLLNING KONTROLLERAS' end
 if s.resumePending and not s.recovering and s.phase~='FAULT' then phase='INVÄNTAR NYTT KLARTECKEN' end
 local phaseColor=(s.phase=='FAULT' or s.phase=='ESTOP') and C.red or (not m.fresh or s.recovering or s.returning or s.parkedStatus=='REVALIDATING' or s.departurePending or s.phase=='HOLD' or s.phase=='WAIT_CAPTAIN_DECISION') and C.amber or C.green
 local allow=m.fresh and (not s.captainId or s.captainId==m.computer)
 local canPlan=allow and not s.recovering and (not s.armed or s.phase=='ARRIVED' or s.departurePending)
 local large=w>=36 and h>=23
 local desktop=not large and w>=40 and h>=17
 -- Native computer screen is 51x19. Fixed-size logo; all other text uses native lettering.
 local hh=(desktop or large) and 4 or 3
 G.rect(1,1,w,hh-1,C.head)
 local lw=math.min(8,math.floor(w/4))
 G.rect(1,1,lw,hh-1,C.accent)
 if not G.big(1,1,lw,hh-1,'WE',C.white,C.accent,1,false) then centered(t,1,1+math.floor((hh-1)/2),lw,'WE',C.white,C.accent) end
 local tx=lw+2;local tw=w-tx+1
 centered(t,tx,1,tw,'WECRUISE / BRYGGA',C.white,C.head)
 if hh==4 then
  centered(t,tx,2,tw,'En del av WeAB Group',C.muted,C.head)
  centered(t,tx,3,tw,'LZ 01 Domination',C.muted,C.head)
 else centered(t,tx,2,tw,'LZ 01 Domination',C.muted,C.head) end
 G.rect(1,hh,w,1,C.accent)
 local y=hh+1
 text(t,2,y,w-2,'Core #'..m.core..' / '..(m.fresh and 'ONLINE' or 'OFFLINE')..' / '..m.link..(s.poseValid==false and ' / SENASTE DATA' or ''),m.fresh and C.green or C.amber)
 y=y+1
 local noticeY=h-1
 local diagnostic=s.faultReason or (s.phase=='FAULT' and s.message) or (s.recovering and s.sensorReason)
 if m.dialog and m.dialog.kind=='info' then
  local page=m.dialog.page or 1
  local headings={'FLYGDATA','SYSTEMDATA','FELDIAGNOSTIK'}
  centered(t,2,y,w-2,headings[page]..'  '..page..'/3',C.accent,C.navy);y=y+1
  local stats=s.sensorStats or {}
  local bh=large and 3 or desktop and 2 or 1;local by=noticeY-bh-1
  local items=page==1 and {
   {'KOORDINAT X',G.grouped(s.x,1)}, {'KOORDINAT Z',G.grouped(s.z,1)},
   {'HÖJD Y',G.grouped(s.y,1)}, {'MITTENFRIGÅNG',G.number(s.hoverClearance or s.centerClearance or (not s.clearanceModel and s.groundClearance),1)},
   {'FART',G.number(s.speed,2)..' b/s'}, {'VERTIKALFART',G.number(s.vy,2)..' b/s'},
   {'KURS',G.number(s.heading,0)}, {'SLUTKURS',G.number(s.arrivalHeading,0)},
  } or {
   {'GYRO / DRIVGRÄNS',(s.leveling and 'ON' or 'WAIT')..' / '..G.number(s.driveLimit,0)..' RPM'},
   {'RADAR',tostring(s.safetyStatus or s.radarKind or '--')},
   {'BALLONGVOLYM',G.grouped(s.gasVolume,0)..' m3'},
   {'BRÄNNARE',G.number(s.burnerCount,0)..' / 42'},
   {'SENSORAVBROTT',tostring(stats.interruptions or '--')},
   {'ÅTERHÄMTNINGAR',tostring(stats.recoveries or '--')},
   {'TIMEOUT / SENASTE',tostring(stats.timeouts or '--')..' / '..G.number(stats.lastSeconds,1)..' s'},
   {'STABIL DATA',s.recovering and (G.number(s.sensorStable,1)..' / '..G.number(s.sensorStableRequired,0)..' s') or (m.fresh and 'OK' or '--')},
   {'MASSA',s.mass and G.grouped(s.mass,0) or '--'},
   {'LOKAL SKROVFRIGÅNG',G.number(s.localHullClearance,1)},
   {'BOXFRIGÅNG',G.number(s.groundClearance,1)},
   {'RECORDER',s.recorder and (tostring(s.recorder.status)..' / '..G.grouped((s.recorder.bytes or 0)/1024,0)..' KiB') or '--'},
   {'KRYS Y / MÅL',G.number(s.cruiseY,1)..' / '..G.number(s.requestedCruiseY,0)},
  }
  if page==1 and s.siteSearch then
   local q=s.siteSearch;local orig=s.originalTarget or q.origin;local eff=s.effectiveTarget or d
   if orig and eff then items[#items+1]={'ORIGINAL X/Z',G.grouped(orig.x,1)..' / '..G.grouped(orig.z,1)};items[#items+1]={'EFFEKTIV X/Z',G.grouped(eff.x,1)..' / '..G.grouped(eff.z,1)} end
  end
  if page==3 then
   -- Keep the actual diagnostic verbatim, not merely a translated phase name.
   local details=diagnostic or (s.safetyStatus and (s.safetyStatus..' | '..tostring(s.message or '')..(s.avoidanceAttempt and (' | Försök '..s.avoidanceAttempt) or ''))) or (s.performance and s.performance~='NORMAL' and s.performance) or s.issue or (m.fresh and 'Inget aktivt systemfel.' or 'Ingen aktuell telemetri.')
   local rest=native(details);local width=w-4
   while #rest>0 and y<by do
    local line=rest:sub(1,width);local at=#rest>width and line:match('^.*() ') or nil
    local cut=at and at>width/2 and at or #line
    local colon=#rest>width and line:find(': ',1,true);if colon and colon>=8 then cut=colon end
    text(t,3,y,width,rest:sub(1,cut),diagnostic and (s.phase=='FAULT' and C.red or C.amber) or C.white);y=y+1
    rest=rest:sub(cut+1):gsub('^ +','')
   end
   if y<by then text(t,3,y,width,'Avbrott / återhämtningar: '..tostring(stats.interruptions or '--')..' / '..tostring(stats.recoveries or '--'),C.muted);y=y+1 end
   if y<by then text(t,3,y,width,'Senaste avbrott: '..G.number(stats.lastSeconds,1)..' s',C.muted);y=y+1 end
   if y<by then text(t,3,y,width,'Total avbrottstid: '..G.number(stats.totalSeconds,1)..' s',C.muted) end
  else
   local cols=w>=40 and 2 or 1;local cw=math.floor((w-3)/cols)
   local rowH=by-y>=math.ceil(#items/cols)*2 and 2 or 1
   for i,it in ipairs(items) do
    local xx=2+(i-1)%cols*(cw+1);local yy=y+math.floor((i-1)/cols)*rowH
    if yy+rowH<=by then
     if rowH==2 then
      G.rect(xx,yy,cw,2,C.panel);text(t,xx+1,yy,cw-2,it[1],C.muted,C.panel);text(t,xx+1,yy+1,cw-2,it[2],C.white,C.panel)
     else text(t,xx,yy,cw,it[1]..': '..it[2],C.white,C.navy) end
    end
   end
  end
  local bw=math.floor((w-3)/2)
  button(2,by,bw,bh,'TILLBAKA','cancel',C.panel)
  if s.testFlightAvailable and page==3 then
   local tw=math.floor((w-4)/3)
   -- Replace the two-button layout on the last diagnostics page.
   buttons={};button(2,by,tw,bh,'TILLBAKA','cancel',C.panel);button(3+tw,by,tw,bh,'NÄSTA','nextinfo',C.panel)
   button(4+2*tw,by,w-4-2*tw,bh,'TEST','test',C.amber,canPlan and not s.departurePending)
  else button(3+bw,by,w-bw-3,bh,'NÄSTA','nextinfo',C.panel) end
 elseif m.dialog and m.dialog.kind=='test_confirm' then
  local by=noticeY-3;local bw=math.floor((w-3)/2)
  for _,line in ipairs({'TESTFLYGNING','Bas X433 Z63 / hover 1','4 fart- och bromsprov','Kurs / stigning / sjunkning','Automatisk retur till bas','Start endast vid basen'}) do if y<by then text(t,2,y,w-2,line);y=y+1 end end
  button(2,by,bw,2,'AVBRYT','cancel',C.panel);button(3+bw,by,w-bw-3,2,'STARTA TEST','confirm',C.amber,canPlan and not s.departurePending)
 elseif m.dialog and m.dialog.kind=='arrival' then
  local a=s.arrivalAssessment or {};local by=noticeY-3;local bw=math.floor((w-3)/2)
  for _,line in ipairs({'ANKOMSTBESLUT',tostring(a.assessmentStatus or 'UNKNOWN')..': '..tostring(a.reason or '--'),'Beställd Y: '..G.number(a.requestedArrivalY,2),'Minsta säker Y: '..G.number(a.minimumSafeY,2),'Begränsar: '..table.concat(a.limitingSensors or {},', ')}) do if y<by then text(t,2,y,w-2,line,C.white);y=y+1 end end
  local ready=allow and s.phase=='WAIT_CAPTAIN_DECISION' and not s.recovering
  button(2,by,bw,2,'SÖK ALTERNATIV','search',C.done,ready and s.searchLimits~=nil)
  button(3+bw,by,w-bw-3,2,'ÄNDRA HÖJD','height',C.done,ready)
  if by>y then button(2,by-1,w-3,1,'TILLBAKA','cancel',C.panel) end
 elseif m.dialog then
  local dlg=m.dialog;local title=dlg.kind=='search_confirm' and 'GODKÄNN SÖKNING OCH ANKOMST' or dlg.kind=='height' and 'NY MARKFRIGÅNG' or dlg.kind=='height_confirm' and 'BEKRÄFTA NY MARKFRIGÅNG' or dlg.kind=='resume' and 'ÅTERUPPTA SPARAD FÄRD' or dlg.kind=='depart' and 'AVGÅNGSKLARTECKEN' or dlg.kind=='hold' and 'AVBRYT / HÅLL' or dlg.kind=='plan' and 'SPARA FLYGPLAN' or dlg.kind=='input' and 'PLANERA FLYGNING' or 'SKICKAR ORDER'
  local top=y;local titleH=1
  centered(t,2,top,w-2,title,C.accent,C.navy)
  y=top+titleH
  if dlg.kind=='height_confirm' then text(t,2,y,w-2,'Central markfrigång: '..G.number(dlg.clearance,2));y=y+1 end
  if dlg.kind=='search_confirm' then
   local q=dlg.searchLimits or {};text(t,2,y,w-2,'Radie '..G.number(q.radius,0)..' b / '..G.number(q.attempts,0)..' försök');y=y+1
   text(t,2,y,w-2,'Max '..G.number((q.seconds or 0)/60,0)..' min / samma höjd och kurs');y=y+1
   text(t,2,y,w-2,'Automatisk ankomst, inget nytt beslut.');y=y+1
  end
  if dlg.destination and dlg.kind~='search_confirm' then
   local q=dlg.destination
   text(t,2,y,w-2,'Mål: '..tostring(q.label or '?'));y=y+1
   text(t,2,y,w-2,'X '..G.grouped(q.x,1)..'   Z '..G.grouped(q.z,1));y=y+1
   text(t,2,y,w-2,'Markfrigång '..G.number(q.clearance,1)..' block');y=y+1
  end
  local caption=dlg.kind=='resume' and 'Ny rörelsebehörighet efter Core-omstart.' or dlg.kind=='depart' and 'Kontrollera fri väg uppåt och framåt.' or dlg.kind=='hold' and 'Flygplan avbryts. Stabilisering fortsätter.' or dlg.kind=='plan' and 'Sparar nästa mål. Skeppet avgår inte.' or dlg.kind=='input' and 'Ange uppgifter på datorns tangentbord.' or 'Inväntar svar från Core.'
  if y<noticeY-2 then text(t,2,y,w-2,caption,C.muted);y=y+1 end
  if dlg.kind=='input' or dlg.kind=='height' then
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
   local valid=allow and (dlg.kind=='hold' or not s.recovering) and (dlg.kind~='depart' or (s.departurePending and s.flightId==dlg.planId)) and (dlg.kind~='resume' or (s.resumePending and s.resumeReady and s.flightId==dlg.planId))
   button(3+bw,by,w-bw-3,bh,dlg.kind=='resume' and 'ÅTERUPPTA' or dlg.kind=='depart' and 'AVGÅ' or (dlg.kind=='height_confirm' or dlg.kind=='search_confirm') and 'BEKRÄFTA' or dlg.kind=='plan' and 'SPARA' or 'HÅLL','confirm',dlg.kind=='hold' and C.red or C.done,valid)
   if by-1>y then centered(t,2,by-1,w-2,'Klicka för att bekräfta eller avbryta.',C.muted,C.navy) end
  end
 else
  local controlsH=(large or desktop) and 5 or 3;local cy=noticeY-controlsH
  -- Connection, phase, destination. Four native telemetry tiles on the standard 51x19 screen.
  G.rect(2,y,w-2,1,C.head);text(t,3,y,w-4,phase,phaseColor,C.head);y=y+1
  if s.siteSearch and s.siteSearch.stage~='COMPLETE' and y<cy then text(t,2,y,w-2,'Sök '..tostring(s.siteSearch.index)..'/'..tostring(s.siteSearch.attempts)..' '..s.siteSearch.stage);y=y+1 end
  if s.candidateTarget and y<cy then text(t,2,y,w-2,'Kandidat X/Z '..G.grouped(s.candidateTarget.x,1)..' / '..G.grouped(s.candidateTarget.z,1));y=y+1 end
  if y<cy then text(t,2,y,w-2,d and ((s.departurePending and 'Nästa: ' or 'Mål: ')..tostring(d.label or 'Destination')) or 'Inväntar flygplan');y=y+1 end
  local items={{'FART',G.number(s.speed,2)..' b/s'},{'HÖJD Y',G.grouped(s.y,1)}, {'MITTENFRIGÅNG',G.number(s.hoverClearance or s.centerClearance or (not s.clearanceModel and s.groundClearance),1)..' b'},{'BLOCK KVAR',G.grouped(s.distanceRemaining,0)}}
  if (desktop or large) and cy-y>=4 then
   local cw=math.floor((w-3)/2);local rw=w-3-cw;local tileStep=cy-y>=5 and 3 or 2
   for i,it in ipairs(items) do
    local second=i%2==0;local xx=second and 3+cw or 2;local ww=second and rw or cw;local yy=y+tileStep*math.floor((i-1)/2)
    G.rect(xx,yy,ww,2,C.panel);text(t,xx+1,yy,ww-2,it[1],C.muted,C.panel)
    text(t,xx+1,yy+1,ww-2,it[2],C.white,C.panel)
   end
   y=y+tileStep+2
   if y<cy then text(t,2,y,w-2,'Kurs '..G.number(s.heading,0)..' | Gyro '..(s.leveling and 'ON' or 'WAIT')..' | RPM '..G.number(s.driveLimit,0),C.muted) end
  else
   if y<cy then text(t,2,y,w-2,'Y '..G.number(s.y,1)..' | Fart '..G.number(s.speed,2));y=y+1 end
   if y<cy then text(t,2,y,w-2,'Mitt '..G.number(s.hoverClearance or s.centerClearance or (not s.clearanceModel and s.groundClearance),1)..' | Kvar '..G.grouped(s.distanceRemaining,0));y=y+1 end
  end
  local bh=(large or desktop) and 2 or 1;local gap=(large or desktop) and 1 or 0;local bw=math.floor((w-3)/2)
  local aw=math.floor((w-4)/3);local dw=w-4-2*aw
  if s.phase=='WAIT_CAPTAIN_DECISION' then button(2,cy,aw,bh,'ANKOMST','arrival',C.amber,allow and not s.recovering) else button(2,cy,aw,bh,'PLANERA','plan',C.panel,canPlan) end
  button(3+aw,cy,aw,bh,s.resumePending and 'ÅTERUPPTA' or 'AVGÅNG','depart',C.done,allow and not s.recovering and (s.departurePending or (s.resumePending and s.resumeReady)) and s.flightId~=nil)
  local audioKnown=type(s.announcementsEnabled)=='boolean'
  local audioLabel=audioKnown and (s.announcementsEnabled and 'UTROP PÅ' or 'UTROP AV') or 'UTROP --'
  if dw<8 then audioLabel=audioKnown and (s.announcementsEnabled and 'LJUD PÅ' or 'LJUD AV') or 'LJUD --' end
  button(4+aw*2,cy,dw,bh,audioLabel,'audio',audioKnown and (s.announcementsEnabled and C.done or C.panel) or C.panel,allow and audioKnown)
  local yy=cy+bh+gap;local tw=math.floor((w-5)/4)
  button(2,yy,tw,bh,'HÅLL','hold',C.red,true)
  button(3+tw,yy,tw,bh,'LÄNK','ping',C.panel,allow)
  button(4+tw*2,yy,tw,bh,'DATA','info',C.panel,true)
  button(5+tw*3,yy,w-5-tw*3,bh,'STÄNG','quit',C.panel,true)
 end
 if m.dialog then button(w-7,1,7,1,'HÅLL','hold',C.red,true) end
 G.rect(1,noticeY,w,2,C.head)
 -- Never hide the latched reason behind a stale command receipt or a cleared issue.
 if diagnostic then
  local fg=s.phase=='FAULT' and C.red or C.amber
  local msg=native(diagnostic);local width=w-2
  if #msg>width then
   local first=msg:sub(1,width);local at=first:match('^.*() ')
   local cut=(at and at>width/2) and at or width
   local colon=first:find(': ',1,true);if colon and colon>=8 then cut=colon end
   text(t,2,noticeY,width,msg:sub(1,cut),fg,C.head)
   text(t,2,h,width,msg:sub(cut+1):gsub('^ +',''),fg,C.head)
  else
   text(t,2,noticeY,width,msg,fg,C.head)
   local detail=s.recovering and ('Stabil data '..G.number(s.sensorStable,1)..' / '..G.number(s.sensorStableRequired,0)..' s | '..G.number(s.sensorElapsed,1)..' s totalt') or (s.phase=='FAULT' and 'HÅLL för att återställa när felet är borta') or m.notice
   text(t,2,h,width,detail or '',C.muted,C.head)
  end
 else
  text(t,2,noticeY,w-2,m.notice or '',C.amber,C.head)
  local rec=s.recorder
  local recDetail=rec and ('REC '..tostring(rec.status)..' | '..G.grouped((rec.bytes or 0)/1024,0)..' KiB'..(rec.error and (' | '..rec.error) or ''))
  local detail=s.issue or recDetail or (m.fresh and ('Gyro '..(s.leveling and 'ON' or 'WAIT')..' | Radar '..tostring(s.radarKind or '--')..' | Kurs '..G.number(s.heading,0)) or 'Kontrollera anslutningen')
  text(t,2,h,w-2,detail,C.muted,C.head)
 end
 return buttons
end
return V
