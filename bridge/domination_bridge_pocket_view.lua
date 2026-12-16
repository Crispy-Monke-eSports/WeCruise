-- Pocket-first renderer. All hit regions come from the rendered rows.
-- No hardware, command or network operations are permitted here.
local G=require('domination_bridge_graphics');local C=G.C
local commandVersion=require('domination_bus').commandVersion
local V={}
local phase={STANDBY='Standby',WAIT_CLEARANCE='Inväntar klartecken',DEPART='Stiger',REALIGN='Riktar skeppet',CRUISE='Under färd',ALT_HOLD='Under färd',ALIGN='Anländer',SEARCH_SITE='Söker ankomstplats',WAIT_CAPTAIN_DECISION='Ankomst blockerad',DESCEND='Anländer',ARRIVED='Framme',HOLD='Håller position',SENSOR_RECOVERY='Sensoråterhämtning',FAULT='Systemfel',ESTOP='Nödstopp'}
local function native(s)
 return tostring(s or ''):gsub('Å',string.char(197)):gsub('Ä',string.char(196)):gsub('Ö',string.char(214)):gsub('å',string.char(229)):gsub('ä',string.char(228)):gsub('ö',string.char(246)):gsub('[%c]',' ')
end
local function num(n,d)
 return type(n)=='number' and n==n and math.abs(n)<math.huge and string.format('%.'..(d or 1)..'f',n) or '--'
end
local function val(v) if v==nil then return '--' elseif type(v)=='boolean' then return v and 'Ja' or 'Nej' end;return tostring(v) end
local function duration(n)
 if type(n)~='number' or n~=n or n<0 or n==math.huge then return '--' end
 if n>=3600 then return string.format('%dh %02dm',math.floor(n/3600),math.floor(n/60)%60) end
 return string.format('%d:%02d',math.floor(n/60),math.floor(n)%60)
end
local limits={HOLD='Hållorder',FAULT='Systemfel',STALE='Inaktuella data',STRESS='Kinetisk belastning',RADAR='Radarfrigång',
 LIFT='Otillräcklig lyftreserv',ATTITUDE='Stabilisering',SATURATION='Motorgräns',UNKNOWN='Okänt',NONE='Ingen aktiv'}
local quality={ESTIMATED='Uppskattad',OBSERVED='Med mätstöd'}
local function noticeText(msg,busy)
 if not msg or msg=='' then return busy and 'Inväntar Core' or '' end
 if msg:find('okänt',1,true) then return 'Okänt ordersvar',C.amber end
 if msg:sub(1,9)=='Avvisad: ' then return 'Order avvisad',C.amber end
 if msg:sub(1,4)=='OK: ' then return 'Order bekräftad',C.white end
 if busy then return msg:find('tagit emot',1,true) and 'Mottaget, väntar på svar' or 'Order skickas',C.amber end
 if msg=='Awaiting core' or msg=='Ansluten till Core' then return '' end
 if msg:find('skickades inte',1,true) then return 'Order ej skickad',C.amber end
 return msg,C.white
end
function V.action(buttons,x,y)
 for _,b in ipairs(buttons or {}) do if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then return b.id end end
end
function V.draw(t,m)
 local w,h=t.getSize();local buttons={}
 local function paint(x,y,width,height,s,fg,bg,id,center)
  if width<1 or height<1 or x<1 or y<1 or x+width-1>w or y+height-1>h then return end
  t.setBackgroundColor(bg or C.navy);t.setTextColor(fg or C.white)
  for yy=y,y+height-1 do t.setCursorPos(x,yy);t.write(string.rep(' ',width)) end
  local text=native(s):sub(1,width)
  t.setCursorPos(x+(center and math.floor((width-#text)/2) or 0),y+math.floor((height-1)/2));t.write(text)
  if id then buttons[#buttons+1]={x=x,y=y,w=width,h=height,id=id} end
 end
 t.setBackgroundColor(C.navy);t.clear()
 if w<20 or h<12 then paint(1,1,w,1,'Skärm för liten',C.amber);return buttons,0 end
 local s=m.status or {};local d=m.dialog;local page=m.page or 'home';local rows={}
 local compatible=m.session~=nil and s.commandVersion==commandVersion
 local allow=not not (compatible and m.fresh and not m.busy and not s.orderBusy)
 local faulted=s.phase=='FAULT' or s.phase=='ESTOP' or s.faultLatched==true;local choose=s.resumeAvailable==true and not faulted
 local plan=allow and not s.manualOverride and not faulted and not choose and not s.recovering and (not s.armed or s.phase=='ARRIVED' or s.departurePending)
 local hold=compatible and not m.holdBusy
 local poseOK=m.fresh and s.poseValid~=false and not s.recovering
 local width=w-2
 local function row(text,fg,bg,id) rows[#rows+1]={text=text,fg=fg,bg=bg,id=id} end
 local function wrap(text,fg)
  local raw=native(text)
  if #raw==0 then return end
  while #raw>width do
   local part=raw:sub(1,width);local at=part:match('^.*() ')
   local cut=at and at>width/2 and at-1 or width
   row(raw:sub(1,cut),fg);raw=raw:sub(cut+1):gsub('^ +','')
  end
  if raw~='' then row(raw,fg) end
 end
 local function title(text)row(text,C.muted)end
 local function line(label,value)
  local a,b=native(label),native(val(value))
  if #a+#b+1<=width then row(a..string.rep(' ',width-#a-#b)..b)
  else wrap(a,C.muted);wrap(b,C.white) end
 end
 local function coord(label,value,dec)line(label,poseOK and num(value,dec) or '--')end
 local function action(label,id,enabled,primary)
  local txt=native(label)
  if primary and enabled~=false then row(txt,C.navy,C.accent,id)
  else
   local suffix=enabled~=false and ' >' or ''
   row(txt:sub(1,width-#suffix)..string.rep(' ',math.max(0,width-#txt-#suffix))..suffix,enabled==false and C.muted or C.white,nil,enabled~=false and id or nil)
  end
 end
 local function choice(label,id,selected,enabled)
  row((selected and '(x) ' or '( ) ')..label,enabled==false and C.muted or C.white,nil,enabled~=false and id or nil)
 end
 local function target(label,q)
  if not q then return end
  if label then title(label) end
  wrap(q.label or 'Destination');line('X',q.x);line('Z',q.z);line('Frigång (b)',q.clearance);line('Slutkurs',q.heading or 'Auto')
 end
 local confirm,confirmEnabled,secondary
 local warning=s.faultReason or (s.recovering and s.sensorReason) or s.arrivalBlocker or s.departBlocker or s.safetyStatus or s.issue
 local diagnostic=warning or s.message
 local heading=phase[s.phase] or 'Ingen flygstatus'
 local critical=s.phase=='FAULT' or s.phase=='ESTOP' or s.faultLatched==true
 if not critical and not s.recovering then
  if s.returning then heading='Återtar position'
  elseif s.phase=='ARRIVED' and s.parkedStatus=='REVALIDATING' then heading='Kontrollerar ankomst'
  elseif s.siteSearch and s.siteSearch.stage=='EXHAUSTED' then heading='Sökning avslutad'
  elseif s.testFlight and s.testFlight.stage then heading='Testflygning' end
 end
 if s.manualOverride and not critical and not s.recovering then heading=s.manualOverride=='forward' and 'MANUELL FRAMÅT' or 'MANUELL BACK' end
 if critical then heading='Nödstoppat' elseif choose then heading='Nödstopp kvitterat' end
 local phaseColor=critical and C.red or (not m.fresh or s.recovering or s.phase=='WAIT_CAPTAIN_DECISION') and C.amber or C.white
 -- The selected bottom tab already identifies the page. Only subviews need
 -- a distinct title. Exceptional status is visible from every page.
 local header=d and ({input='Ny färd',height='Markfrigång',plan='Granska färd',arrival='Ankomstbeslut',search_confirm='Platsökning',height_confirm='Ny höjd',depart='Klartecken',test_confirm='Testflygning',manual_confirm='Manual override'})[d.kind]
  or (page=='more' and ({system='Motorer & system',hardware='Ballonger & radar',recorder='Färdregistrering',diagnostic='Diagnostik',link='Anslutning',notice='Ordersvar'})[m.detail]) or 'WeCruise'
 paint(1,1,w,1,' '..header,C.white,C.head)
 local linkText,linkColor
 if not m.fresh then linkText=m.age and 'Gamla data' or 'Ingen anslutning';linkColor=C.amber
 elseif critical then linkText='Nödstoppat';linkColor=C.red
 elseif s.manualOverride then linkText=s.manualOverride=='forward' and 'MANUELL FRAMÅT' or 'MANUELL BACK';linkColor=C.amber
 elseif choose then linkText='Välj fortsättning';linkColor=C.amber
 elseif s.recovering and (d or (page~='home' and page~='plan')) then linkText='Sensoråterhämtning';linkColor=C.amber
 elseif s.poseValid==false then linkText='Position saknas';linkColor=C.amber
 elseif not compatible then linkText='Inkompatibel version';linkColor=C.amber
 elseif s.orderBusy then linkText='Behandlar order';linkColor=C.muted end
 if linkText then paint(1,2,w,1,' '..linkText,linkColor,C.navy) end
 if d and not faulted and not choose then
  if d.kind=='input' or d.kind=='height' then
   wrap((d.prompt or 'Ange värde')..(d.index and ' ('..d.index..'/5)' or ''))
   local value=native(d.value or '');local cursor=#native((d.value or ''):sub(1,d.cursor or 0))
   local first=math.max(1,cursor-w+5)
   row(' '..value:sub(first,cursor)..'|'..value:sub(cursor+1,first+w-5),C.white,C.panel)
   if d.error then wrap(d.error,C.amber)
   elseif d.hint or d.default then wrap(d.hint or ('Standard: '..d.default),C.muted) end
   confirm=d.kind=='height' and 'Granska höjd' or d.index==5 and 'Granska färd' or 'Nästa'
   confirmEnabled=true;secondary=d.index and d.index>1 and 'prevfield' or nil
  elseif d.kind=='plan' then
   target(nil,d.destination);row('')
   choice(width>=23 and 'Vänta på klartecken' or 'Vänta','mode_wait',d.mode=='wait',true)
   choice('Avgå direkt','mode_direct',d.mode=='direct',true)
   confirm=d.mode=='direct' and 'Godkänn avgång' or 'Spara flygplan'
   confirmEnabled=plan;secondary='editplan'
  elseif d.kind=='arrival' then
   local a=s.arrivalAssessment or {}
   line('Begärd Y',num(a.requestedArrivalY,2));line('Minsta säkra Y',num(a.minimumSafeY,2))
   action('Sök annan plats','search',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION' and d.searchLimits~=nil,true)
   action('Ändra markfrigång','height',allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION')
   row('')
   local reasons={HULL_OR_OBSTACLE_CLEARANCE='Otillräcklig frigång',OBSTACLE_CLEARANCE='Hinder i vägen',ALTITUDE_LIMIT='Höjdgräns nådd',CENTER_RADAR_UNKNOWN='Marknivå okänd',RADAR_UNKNOWN='Radar saknas',RADAR_INCOMPLETE='Ofullständig radarbild',GEOMETRY_OR_RADAR_STALE='Radarbilden är för gammal',PHYSICS_UNAVAILABLE='Fysikdata saknas',POSITION_OR_HEADING_UNSETTLED='Skeppet är inte stabilt',RADAR_SOURCE_POSE_UNKNOWN='Position saknas',RADAR_SOURCE_POSE_UNSETTLED='Skeppet är inte stabilt',TERRAIN_ASSESSMENT_UNSETTLED='Skeppet är inte stabilt'}
   wrap(reasons[a.reason] or 'Ankomst inte möjlig',C.amber)
   action('Tillbaka','cancel')
  elseif d.kind=='search_confirm' then
   local q=d.searchLimits or {}
   line('Radie (b)',q.radius);line('Max tid',duration(q.seconds))
   row('');wrap('Sök och anländ automatiskt.')
   confirm='Godkänn sökning';confirmEnabled=allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION'
  elseif d.kind=='height_confirm' then
   line('Ny mittfrigång (b)',d.clearance)
   confirm='Ändra markfrigång';confirmEnabled=allow and not s.recovering and s.phase=='WAIT_CAPTAIN_DECISION'
  elseif d.kind=='depart' then
   target(nil,d.destination)
   confirm='Godkänn avgång'
   confirmEnabled=allow and not s.recovering and s.departurePending==true and d.planId==s.flightId and d.planRevision==s.planRevision
  elseif d.kind=='manual_confirm' then
   wrap('Full gas '..(d.direction=='forward' and 'framåt' or 'bakåt')..'. Hinderdetektering ignoreras. Tidigare rutt återtas när override stängs av.',C.amber)
   confirm='Aktivera override';confirmEnabled=allow and s.manualOverrideAvailable==true
  elseif d.kind=='test_confirm' then
   wrap('Mäter fart, bromsning, sväng och lyft med ordinarie skydd. Skeppet återvänder till testbasen.',C.amber)
   confirm='Starta test';confirmEnabled=plan and not s.departurePending and s.testFlightAvailable==true
  else action('Tillbaka','cancel') end
 elseif page=='home' then
  row(heading,phaseColor)
  if s.manualOverride then action('Återgå till rutt','manual_off',allow,true);action('Håll position (HOLD)','hold',hold) end
  if s.destination or s.interruptedDestination then wrap((s.destination or s.interruptedDestination).label or 'Destination') else row('Ingen färd planerad',C.muted) end
  if faulted or choose then row(choose and 'Välj tidigare färd eller HOLD' or 'Fel måste kvitteras',C.muted)
   if faulted and not s.faultAckReady and s.faultAckBlocker then wrap(s.faultAckBlocker,C.amber) end
  elseif s.phase=='WAIT_CAPTAIN_DECISION' then action('Ankomstbeslut','arrival',allow and not s.recovering,true)
  elseif s.departurePending then action('Ge klartecken','depart',allow and not s.recovering,true)
  elseif not s.armed and plan then action('Planera färd','plan',true,true) end
  if critical or warning then action(critical and 'Läs felorsak' or 'Läs begränsning','info') end
  row('')
  coord('Fart (b/s)',s.speed,2);coord('Höjd Y',s.y,1);coord('Mittfrigång (b)',s.hoverClearance or s.centerClearance,1)
  coord('Kvar (b)',s.distanceRemaining,0)
  line('Tid kvar',poseOK and duration(s.etaSeconds) or '--')
  if poseOK and s.armed and type(s.progress)=='number' and s.progress==s.progress then line('Färd',num(math.max(0,math.min(1,s.progress))*100,0)..'%') end
 elseif page=='plan' then
  row(heading,phaseColor)
  if s.armed or s.departurePending then action('Håll position (HOLD)','hold',hold) end
  if faulted or choose then row(choose and 'Välj tidigare färd eller HOLD' or 'Fel måste kvitteras',C.muted)
   if faulted and not s.faultAckReady and s.faultAckBlocker then wrap(s.faultAckBlocker,C.amber) end
  elseif s.phase=='WAIT_CAPTAIN_DECISION' then action('Ankomstbeslut','arrival',allow and not s.recovering,true)
  elseif s.departurePending then action('Ge klartecken','depart',allow and not s.recovering,true) end
  if plan then action(m.hasDraft and 'Fortsätt utkast' or 'Planera färd','plan',true,not s.departurePending and s.phase~='WAIT_CAPTAIN_DECISION') end
  if s.destination or s.interruptedDestination then row('');target(nil,s.destination or s.interruptedDestination) end
  if s.siteSearch then
   line('Försök',val(s.siteSearch.index)..'/'..val(s.siteSearch.attempts))
   target('Ursprung',s.originalTarget);target('Effektivt mål',s.effectiveTarget);target('Kandidat',s.candidateTarget)
  end
 elseif page=='nav' then
  coord('X',s.x,2);coord('Z',s.z,2);coord('Y',s.y,2);coord('Kurs',s.heading,0);line('Slutkurs',num(s.arrivalHeading,0))
  row('');coord('Fart (b/s)',s.speed,2);coord('Vertikalt (b/s)',s.vy,2)
  line('Kryss Y',num(s.cruiseY));line('Ankomst Y',num(s.arrivalY));coord('Mittfrigång (b)',s.hoverClearance or s.centerClearance,1)
  coord('Kvar (b)',s.distanceRemaining,0);line('Färdtid',duration(s.elapsed))
 elseif page=='more' then
  if not m.detail then
   action('Håll position (HOLD)','hold',hold)
   if s.manualOverride then action('Stäng override','manual_off',allow,true) end
   if s.manualOverrideAvailable then
    action('Full gas framåt','manual_forward',allow)
    action('Full gas bakåt','manual_reverse',allow)
   end
   action('Utrop '..(s.announcementsEnabled==true and 'på' or s.announcementsEnabled==false and 'av' or '--'),'audio',allow and type(s.announcementsEnabled)=='boolean')
   action('Motorer & system','detail:system');action('Ballonger & radar','detail:hardware');action('Färdregistrering','detail:recorder');action('Diagnostik','detail:diagnostic');action('Anslutning','detail:link')
   action('Testflygning','test',plan and not s.departurePending and s.testFlightAvailable==true)
   action('Stäng app','quit')
  else
   action('Tillbaka','back')
   if m.detail=='system' then
    line('Gyro',s.leveling==nil and '--' or s.leveling and 'OK' or 'Väntar');line('Reglering (Hz)',num(s.regHz,1));line('Drivgräns (RPM)',num(s.driveLimit,0));line('Lyftkommando',num(s.collective,1));line('Massa',num(s.mass,0));line('Bromsaccel',num(s.brakeAccel,3));line('Lyftreserv',s.reserveReason);line('Avgångsspärr',s.departBlocker);row('');title('Motorbörvärden (RPM)')
    for _,k in ipairs({'M1','M2','T1','S1','S2','S3','S4'}) do line(k,num(s.motors and s.motors[k],0)) end
   elseif m.detail=='hardware' then
    line('Total gas',num(s.gasVolume,0));line('Brännare',s.burnerCount)
    for _,k in ipairs({'FORE','MID_A','MID_B','AFT'}) do local z=s.gasZones and s.gasZones[k] or {};line(k,num(z.volume,0)..'/'..num(z.capacity,0)) end
    row('');title('Radar');line('Status',s.radarKind);line('Ålder',num(s.radarAge,2));line('Säkerhet',s.safetyStatus)
    if type(s.radarGroups)=='table' then for _,k in ipairs({'fore','aft','port','starboard','up','down'}) do local v=s.radarGroups[k];if type(v)=='table' then line(k,val(v.online)..'/'..val(v.total or v.required)) else line(k,v) end end end
   elseif m.detail=='recorder' then
    local r=s.recorder or {};line('Status',({IDLE='Väntar',ACTIVE='Spelar in',COMPLETED='Sparad',FAILED='Fel',DEGRADED='Ofullständig',STARTING='Startar',SAVING='Sparar',INTERRUPTED='Avbruten'})[r.status] or r.status);line('Storlek (MB)',r.bytes and num(r.bytes/1000000,2));line('Ledigt (MB)',r.freeSpace and num(r.freeSpace/1000000,1));if r.storagePaused then row('Lagring pausad',C.amber) end;if r.error then wrap(r.error,C.amber) end
    if r.manualControl then
     if r.canStop then action('Stoppa inspelning','recording_stop',allow,true)
     elseif r.canStart then action('Starta ny inspelning','recording_start',allow,true);wrap('Ny inspelning ersätter senaste sparade loggen.',C.muted)
     else row('Inväntar sparning',C.muted) end
    end
    line('Köade poster',r.queued)
    if type(r.dropped)=='table' then title('Tappade poster');local keys={};for k in pairs(r.dropped) do keys[#keys+1]=k end;table.sort(keys);for _,k in ipairs(keys) do line(k,r.dropped[k]) end end
   elseif m.detail=='diagnostic' then
    if faulted or choose then row(choose and 'Välj tidigare färd eller HOLD' or 'Fel måste kvitteras',C.muted);if s.faultAckBlocker then wrap(s.faultAckBlocker,C.muted) end end
    wrap(diagnostic or 'Inget aktivt fel',warning and C.amber or C.white);line('Fas',s.phase);line('Säkerhetsläge',s.safetyMode);line('Systemläge',s.systemMode)
    local p=type(s.performance)=='table' and s.performance or {};local caps=m.fresh and p.caps
    line('Begränsning',m.fresh and limits[p.reason] or 'Okänt')
    line('Lyftkommando (RPM)',m.fresh and num(p.collectiveRPM,0) or '--')
    if m.fresh and quality[p.liftQuality] and num(p.liftHeadroom,1)~='--' then
     line('Lyftreserv (proxy)',num(p.liftHeadroom,1));line('Underlag',quality[p.liftQuality])
    else line('Lyftreserv','Okänt') end
    if type(caps)=='table' then
     line('RPM-tak lyft',num(caps.lift,0));line('RPM-tak fram',num(caps.main,0));line('RPM-tak sida',num(caps.side,0))
    end
    if m.fresh and p.kineticRoom~=nil then
     line('Kinetisk reserv',num(p.kineticRoom,0));if p.kineticPartial then wrap('Endast mätta nät',C.muted) end
    end
    if m.fresh and p.overloadRecoverable then wrap('Överbelastning kan återhämta sig',C.amber) end
    if m.fresh and p.controlAge~=nil then line('Mätålder (s)',num(p.controlAge,1)) end
    line('Önskad kryss Y',num(s.requestedCruiseY));line('Lokal skrovfrigång',num(s.localHullClearance));line('Boxfrigång',num(s.groundClearance))
    if s.arrivalAssessment then line('Ankomstorsak',s.arrivalAssessment.reason);wrap(table.concat(s.arrivalAssessment.limitingSensors or {},', '),C.muted) end
    if s.siteSearch then line('Sökstatus',s.siteSearch.stage) end
    local sd=s.safetyDecision or {};for _,r in ipairs(sd.reasons or {}) do wrap(r) end
    local a=s.sensorStats or {};line('Avbrott',a.interruptions);line('Återhämtning',a.recoveries);line('Timeout',a.timeouts);line('Senaste (s)',num(a.lastSeconds));line('Totalt (s)',num(a.totalSeconds))
    row('');title('Senaste ordersvar');wrap(m.notice or '--')
   elseif m.detail=='notice' then wrap(m.notice or 'Inget ordersvar')
   elseif m.detail=='link' then
    line('Modem',m.link);line('Core ID',m.core);line('Dator-ID',m.computer);line('Protokoll',s.commandVersion);line('Core SHA',s.gitCommit);line('Bridge SHA',m.commit);line('Statusålder',num(m.age));action('Kontrollera länk','ping',allow)
   end
  end
 end
 -- Reserve action rows so important confirmations never disappear below
 -- scrolling content. Only the current tab and main action receive a fill.
 local bodyTop=linkText and 3 or 2
 local decisionRows=faulted and 1 or choose and 2 or 0
 local bodyBottom=(confirm and h-6 or h-4)-decisionRows
 local capacity=math.max(1,bodyBottom-bodyTop+1)
 local offset=math.max(0,math.min(m.offset or 0,math.max(0,#rows-capacity)))
 for i=1,capacity do local r=rows[offset+i];if r then paint(2,bodyTop+i-1,w-2,1,r.text,r.fg,r.bg,r.id) end end
 local scrollY=bodyBottom+1
 if #rows>capacity then
  local half=math.floor(w/2)
  if offset>0 then paint(1,scrollY,half,1,' < Föreg',C.white,C.navy,'scroll_up') end
  if offset+capacity<#rows then paint(half+1,scrollY,w-half,1,' Nästa >',C.white,C.navy,'scroll_down') end
 end
 if confirm then
  local enabled=confirmEnabled==true
  local id=(d.kind=='input' or d.kind=='height') and 'nextfield' or 'confirm'
  paint(2,h-4,width,1,confirm,enabled and C.navy or C.muted,enabled and C.accent or C.navy,enabled and id or nil,true)
  local half=math.floor(w/2)
  if secondary then paint(1,h-3,half,1,secondary=='editplan' and 'Redigera' or 'Föregående',C.white,C.navy,secondary,true) end
  paint(half+1,h-3,w-half,1,'Avbryt',C.white,C.navy,'cancel',true)
 end
 if faulted then paint(2,h-3,width,1,'Kvittera',allow and s.faultAckReady==true and C.navy or C.muted,allow and s.faultAckReady==true and C.accent or C.navy,allow and s.faultAckReady==true and 'ack_fault' or nil,true)
 elseif choose then
  paint(2,h-4,width,1,'Fortsätt / återgå',allow and C.navy or C.muted,allow and C.accent or C.navy,allow and 'resume_fault' or nil,true)
  paint(2,h-3,width,1,'Stanna här (HOLD)',C.white,C.panel,hold and 'hold' or nil,true)
 end
 local msg,fg=noticeText(m.notice,m.busy)
 if msg~='' then paint(1,h-2,w,1,' '..native(msg):sub(1,w-3)..' >',fg or C.muted,C.navy,'detail:notice') end
 for i,tab in ipairs({{'home','Hem'},{'plan','Plan'},{'nav','Nav'},{'more','Mer'}}) do
  local x=math.floor((i-1)*w/4)+1;local tw=math.floor(i*w/4)-x+1
  paint(x,h-1,tw,2,tab[2],page==tab[1] and C.navy or C.muted,page==tab[1] and C.accent or C.head,'tab:'..tab[1],true)
 end
 return buttons,offset
end
return V

