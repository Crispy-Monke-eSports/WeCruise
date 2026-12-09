-- Pocket-first renderer. All hit regions come from the rendered rows.
-- No hardware, command or network operations are permitted here.
local G=require('domination_bridge_graphics');local C=G.C
local V={}
local phase={STANDBY='KLAR',WAIT_CLEARANCE='INVÄNTAR KLARTECKEN',DEPART='AVGÅNG / STIGNING',REALIGN='KURSINRIKTNING',CRUISE='UNDER FÄRD',ALT_HOLD='UNDER FÄRD',ALIGN='INFLYGNING',SEARCH_SITE='SÖKER ANKOMSTPLATS',WAIT_CAPTAIN_DECISION='ANKOMST BLOCKERAD',DESCEND='NEDSTIGNING',ARRIVED='FRAMME',HOLD='HÅLLER',SENSOR_RECOVERY='SENSORÅTERHÄMTNING',FAULT='SYSTEMFEL',ESTOP='NÖDSTOPP'}
local function native(s)
 return tostring(s or ''):gsub('Å',string.char(197)):gsub('Ä',string.char(196)):gsub('Ö',string.char(214)):gsub('å',string.char(229)):gsub('ä',string.char(228)):gsub('ö',string.char(246)):gsub('[%c]',' ')
end
local function num(n,d)
 return type(n)=='number' and n==n and math.abs(n)<math.huge and string.format('%.'..(d or 1)..'f',n) or '--'
end
local function val(v) if v==nil then return '--' end;return tostring(v) end
function V.action(buttons,x,y)
 for _,b in ipairs(buttons or {}) do if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then return b.id end end
end
function V.draw(t,m)
 local w,h=t.getSize();local buttons={}
 local function paint(x,y,width,height,s,fg,bg,id)
  if width<1 or height<1 or x<1 or y<1 or x+width-1>w or y+height-1>h then return end
  t.setBackgroundColor(bg or C.navy);t.setTextColor(fg or C.white)
  for yy=y,y+height-1 do t.setCursorPos(x,yy);t.write(string.rep(' ',width)) end
  local text=native(s):sub(1,width)
  t.setCursorPos(x,y+math.floor((height-1)/2));t.write(text)
  if id then buttons[#buttons+1]={x=x,y=y,w=width,h=height,id=id} end
 end
 t.setBackgroundColor(C.navy);t.clear()
 if w<20 or h<12 then paint(1,1,w,1,'Skärm för liten',C.amber);return buttons,0 end
 local s=m.status or {};local d=m.dialog;local page=m.page or 'home';local rows={}
 local cap=m.session~=nil and s.commandVersion==3 and s.captainId==m.computer
 local allow=cap and m.fresh and not m.busy
 local plan=allow and not s.recovering and (not s.armed or s.phase=='ARRIVED' or s.departurePending)
 local hold=cap
 local function row(text,fg,bg,id) rows[#rows+1]={text=text,fg=fg,bg=bg,id=id} end
 local function wrap(text,fg)
  local raw=native(text)
  if #raw==0 then row('',fg);return end
  while #raw>0 do row(raw:sub(1,w-2),fg);raw=raw:sub(w-1) end
 end
 local function title(text)row(text,C.accent)end
 local function line(label,value)wrap(label..': '..val(value),C.white)end
 local function action(label,id,enabled,primary)row(' '..label,enabled==false and C.dim or C.white,primary and C.done or C.panel,enabled~=false and id or nil)end
 local function target(label,q)
  if not q then return end
  title(label);wrap(q.label or 'Destination');line('X',q.x);line('Z',q.z);line('Frigång',q.clearance);line('Kurs',q.heading or 'Auto')
 end
 local diagnostic=s.faultReason or (s.recovering and s.sensorReason) or s.issue or s.safetyStatus or s.message
 local heading=phase[s.phase] or 'INGEN STATUS'
 if s.returning then heading='ÅTERTAR POSITION' end
 if s.phase=='ARRIVED' and s.parkedStatus=='REVALIDATING' then heading='FRAMME / KONTROLL' end
 if s.siteSearch and s.siteSearch.stage=='EXHAUSTED' then heading='SÖKNING AVSLUTAD' end
 if s.testFlight and s.testFlight.stage then heading='TEST '..s.testFlight.stage end
 local phaseColor=(s.phase=='FAULT' or s.phase=='ESTOP') and C.red or (not m.fresh or s.recovering or s.departurePending or s.phase=='WAIT_CAPTAIN_DECISION' or s.phase=='HOLD') and C.amber or C.green
 paint(1,1,w,1,' WECRUISE  /  '..({home='HEM',plan='PLAN',nav='NAV',more='MER'})[page],C.white,C.head)
 local linkText=m.fresh and (cap and 'KAPTEN' or 'OBSERVATÖR') or (m.age and ('GAMLA DATA '..num(m.age,0)..'s') or 'OFFLINE')
 paint(1,2,w,1,' #'..m.core..' '..linkText,m.fresh and C.green or C.amber,C.head)
 if d then
  if d.kind=='input' or d.kind=='height' then
   title(d.kind=='height' and 'NY MARKFRIGÅNG' or ('FLYGPLAN '..d.index..'/5'))
   wrap(d.prompt or 'Ange värde')
   local value=native(d.value or '');local cursor=math.min(#value,d.cursor or 0)
   local first=math.max(1,cursor-w+5)
   row(' '..value:sub(first,cursor)..'|'..value:sub(cursor+1,first+w-5),C.white,C.panel)
   wrap(d.hint or (d.default and ('Standard: '..d.default) or 'Skriv med tangentbord'),C.muted)
   action('Nästa / Enter','nextfield',true,true)
   if d.index and d.index>1 then action('Föregående','prevfield') end
   action('Avbryt','cancel')
  elseif d.kind=='plan' then
   title('GRANSKA FLYGPLAN')
   target('Destination',d.destination)
   action((d.mode=='wait' and '[x] ' or '[ ] ')..'Vänta på klartecken','mode_wait')
   action((d.mode=='direct' and '[x] ' or '[ ] ')..'Godkänn direkt','mode_direct',s.directDepartureAvailable==true)
   if d.mode=='direct' then wrap('Avgång när Core tillåter. Inget föravgångsutrop.',C.amber) end
   action(d.mode=='direct' and 'Godkänn flygning' or 'Spara flygplan','confirm',plan and (d.mode~='direct' or s.directDepartureAvailable==true),true)
   action('Redigera','editplan');action('Avbryt','cancel')
  elseif d.kind=='arrival' then
   title('ANKOMSTBESLUT');local a=s.arrivalAssessment or {}
   line('Begärd Y',num(a.requestedArrivalY,2));line('Minsta säkra Y',num(a.minimumSafeY,2))
   wrap(a.reason or s.arrivalBlocker or '--',C.amber)
   wrap(table.concat(a.limitingSensors or {},', '),C.muted)
   action('Sök alternativ plats','search',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION' and d.searchLimits~=nil,true)
   action('Ändra markfrigång','height',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION')
   action('Tillbaka','cancel')
  elseif d.kind=='search_confirm' then
   title('GODKÄNN SÖKNING');local q=d.searchLimits or {}
   line('Radie',q.radius);line('Försök',q.attempts);line('Max tid (s)',q.seconds)
   wrap('Sök och anländ automatiskt på lämplig plats. Inget nytt klartecken.',C.muted)
   action('Godkänn sökning','confirm',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION',true);action('Avbryt','cancel')
  elseif d.kind=='height_confirm' then
   title('ÄNDRA HÖJD');line('Ny central frigång',d.clearance)
   wrap('Core kontrollerar säkerheten före nedstigning.',C.muted)
   action('Bekräfta','confirm',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION',true);action('Avbryt','cancel')
  elseif d.kind=='depart' or d.kind=='resume' then
   title('AVGÅNGSKLARTECKEN');target('Accepterad plan',d.destination)
   action('Godkänn avgång','confirm',allow and not s.recovering and (s.departurePending or s.resumeReady),true);action('Avbryt','cancel')
  elseif d.kind=='test_confirm' then
   title('TESTFLYGNING');wrap('Bas X433 Z63 / frigång 1');wrap('4 fart- och bromsprov. Automatisk retur till bas.')
   action('Starta test','confirm',plan and not s.departurePending and s.testFlightAvailable,true);action('Avbryt','cancel')
  else action('Tillbaka','cancel') end
 elseif page=='home' then
  row(heading,phaseColor,C.panel)
  if s.destination then wrap(s.destination.label or 'Destination') else row('Ingen färdplan',C.muted) end
  if type(s.progress)=='number' and s.armed then
   local pct=math.max(0,math.min(100,math.floor(s.progress*100+.5)));local n=math.min(15,w-9);local fill=math.floor(n*pct/100)
   row(string.rep('=',fill)..string.rep('-',n-fill)..' '..pct..'%',C.accent)
  end
  line('Fart',num(s.speed,2)..' b/s');line('Höjd Y',num(s.y));line('Mittfrigång',num(s.hoverClearance or s.centerClearance));line('Distans kvar',num(s.distanceRemaining,0))
  line('ETA',type(s.etaSeconds)=='number' and s.etaSeconds>=0 and string.format('%dm',math.floor(s.etaSeconds/60)) or '--')
  if s.phase=='WAIT_CAPTAIN_DECISION' then action('Ankomstbeslut','arrival',allow,true)
  elseif s.departurePending then action('Ge klartecken','depart',allow and not s.recovering,true)
  else action('Flygplan','tab:plan') end
  if diagnostic then action('Status / diagnostik','info') end
  line('Radar',s.safetyStatus or s.radarKind)
 elseif page=='plan' then
  row(heading,phaseColor,C.panel)
  if s.armed or s.departurePending then action('Avbryt / håll','hold',hold) end
  if s.phase=='WAIT_CAPTAIN_DECISION' then action('Ankomstbeslut','arrival',allow and not s.recovering,true)
  elseif s.departurePending or s.resumePending then action('Ge klartecken','depart',allow and not s.recovering,true) end
  action('Planera ny flygning','plan',plan,true)
  target(s.departurePending and 'Väntande plan' or 'Aktuellt mål',s.destination)
  if s.departureMode=='direct' then row('Direkt godkänd avgång',C.muted) end
  if s.siteSearch then
   line('Sökstatus',s.siteSearch.stage);line('Försök',val(s.siteSearch.index)..'/'..val(s.siteSearch.attempts))
   target('Ursprung',s.originalTarget);target('Effektivt mål',s.effectiveTarget);target('Kandidat',s.candidateTarget)
  end
 elseif page=='nav' then
  title('POSITION & NAVIGATION')
  line('X',num(s.x,2));line('Z',num(s.z,2));line('Y',num(s.y,2));line('Kurs',num(s.heading,0));line('Slutkurs',num(s.arrivalHeading,0));line('Fart',num(s.speed,2));line('Vertikalfart',num(s.vy,2))
  line('Kryss Y',num(s.cruiseY));line('Önskad kryss Y',num(s.requestedCruiseY));line('Ankomst Y',num(s.arrivalY));line('Central hover',num(s.hoverClearance or s.centerClearance));line('Lokal skrovfrigång',num(s.localHullClearance));line('Boxfrigång',num(s.groundClearance));line('Distans kvar',num(s.distanceRemaining,0));line('Färdtid (s)',num(s.elapsed,0))
 elseif page=='more' then
  if not m.detail then
   title('INSTÄLLNINGAR & DATA')
   action('Avbryt / håll','hold',hold)
   action('System / motorer','detail:system');action('Ballonger / radar','detail:hardware');action('Flight Recorder','detail:recorder');action('Fel & säkerhet','detail:diagnostic');action('Länk & version','detail:link')
   action(s.announcementsEnabled==true and 'Utrop: PÅ' or s.announcementsEnabled==false and 'Utrop: AV' or 'Utrop: --','audio',allow and type(s.announcementsEnabled)=='boolean')
   action('Testflygning','test',plan and not s.departurePending and s.testFlightAvailable)
   action('Stäng app','quit')
  else
   action('Tillbaka','back')
   if m.detail=='system' then
    title('SYSTEM');line('Gyro',s.leveling==nil and '--' or s.leveling and 'OK' or 'WAIT');line('Hz',num(s.regHz,1));line('Drive limit',num(s.driveLimit,0));line('Collective',num(s.collective,1));line('Massa',num(s.mass,0));line('Bromsaccel',num(s.brakeAccel,3));line('Lyftreserv',s.reserveReason);line('Avgångsspärr',s.departBlocker);title('BEORDRADE RPM')
    for _,k in ipairs({'M1','M2','T1','S1','S2','S3','S4'}) do line(k,num(s.motors and s.motors[k],0)) end
   elseif m.detail=='hardware' then
    title('BALLONGER');line('Total gas',num(s.gasVolume,0));line('Brännare',s.burnerCount)
    for _,k in ipairs({'FORE','MID_A','MID_B','AFT'}) do local z=s.gasZones and s.gasZones[k] or {};line(k,num(z.volume,0)..'/'..num(z.capacity,0)) end
    title('RADAR');line('Status',s.radarKind);line('Ålder',num(s.radarAge,2));line('Säkerhet',s.safetyStatus)
    if type(s.radarGroups)=='table' then for _,k in ipairs({'fore','aft','port','starboard','up','down'}) do local v=s.radarGroups[k];if type(v)=='table' then line(k,v.clearance or v.distance or v.kind or '--') else line(k,v) end end end
   elseif m.detail=='recorder' then
    local r=s.recorder or {};title('FLIGHT RECORDER');line('Status',r.status);line('Flyg-ID',r.flightId);line('Byte',r.bytes);line('Ledigt',r.freeSpace);line('Lagring pausad',r.storagePaused);line('Fel',r.error)
    line('Köade poster',r.queued)
    if type(r.dropped)=='table' then title('TAPPADE POSTER');local keys={};for k in pairs(r.dropped) do keys[#keys+1]=k end;table.sort(keys);for _,k in ipairs(keys) do line(k,r.dropped[k]) end end
   elseif m.detail=='diagnostic' then
    title('FEL & SÄKERHET');wrap(diagnostic or 'Ingen aktuell diagnos',C.amber);line('Fas',s.phase);line('Safety',s.safetyMode);line('System',s.systemMode)
    local sd=s.safetyDecision or {};for _,r in ipairs(sd.reasons or {}) do wrap(r) end
    local a=s.sensorStats or {};line('Avbrott',a.interruptions);line('Återhämtning',a.recoveries);line('Timeout',a.timeouts);line('Senaste (s)',num(a.lastSeconds));line('Totalt (s)',num(a.totalSeconds))
    title('SENASTE KOMMANDO');wrap(m.notice or '--')
   elseif m.detail=='link' then
    title('LÄNK & VERSION');line('Modem',m.link);line('Core ID',m.core);line('Kapten ID',s.captainId);line('Pocket ID',m.computer);line('Protokoll',s.commandVersion);line('Core SHA',s.gitCommit);line('Bridge SHA',m.commit);line('Statusålder',num(m.age));line('Direktavgång',s.directDepartureAvailable);action('Kontrollera länk','ping',allow)
   end
  end
 end
 -- Scrollable content with an always visible bottom tab bar, including dialogs.
 local bodyTop,bodyBottom=3,h-4;local capacity=bodyBottom-bodyTop+1
 local offset=math.max(0,math.min(m.offset or 0,math.max(0,#rows-capacity)))
 for i=1,capacity do local r=rows[offset+i];if r then paint(2,bodyTop+i-1,w-2,1,r.text,r.fg,r.bg,r.id) end end
 if #rows>capacity then
  local half=math.floor(w/2);paint(1,h-3,half,1,' < Föreg',offset>0 and C.white or C.dim,C.head,offset>0 and 'scroll_up' or nil)
  paint(half+1,h-3,w-half,1,' Nästa >',offset+capacity<#rows and C.white or C.dim,C.head,offset+capacity<#rows and 'scroll_down' or nil)
 end
 local msg=m.notice or '';if s.phase=='FAULT' and diagnostic then msg=diagnostic end
 paint(1,h-2,w,1,msg,m.busy and C.amber or C.muted,C.head)
 for i,tab in ipairs({{'home','Hem'},{'plan','Plan'},{'nav','Nav'},{'more','Mer'}}) do
  local x=math.floor((i-1)*w/4)+1;local width=math.floor(i*w/4)-x+1
  local label=native(tab[2]);local prefix=string.rep(' ',math.max(0,math.floor((width-#label)/2)))
  paint(x,h-1,width,2,prefix..label,page==tab[1] and C.navy or C.white,page==tab[1] and C.accent or C.head,'tab:'..tab[1])
 end
 return buttons,offset
end
return V
