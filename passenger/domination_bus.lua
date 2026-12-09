-- Compatibility copy for bootstrap revisions 1–3; the current installer uses src/shared/domination_bus.lua.
-- The ship uses one Rednet transport for broadcasts and addressed requests.
local function create()
 local B={protocol='wecruise.lz01.fcs.2',commandVersion=4,commandFreshness=30000,ship='LZ 01 Domination',operator='WeCruise',group='A part of WeAB group'}
 local function finite(v)return type(v)=='number' and v==v and math.abs(v)<math.huge end
 local function recent(body,utc)
  local now=utc and utc()
  return not now or (now-body.statusUtc<3000 and body.statusUtc-now<=2000)
 end
 local function sequence(v,minimum)return finite(v) and v>=minimum and v<=9007199254740991 and v==math.floor(v) end
 function B.validPeer(id)return sequence(id,0) and id~=os.getComputerID() end
 function B.open()
  local wireless,wired=false,false
  for _,side in ipairs({'left','right','top','bottom','front','back'}) do
   if peripheral.getType(side)=='modem' then
    local ok,w=pcall(function()return peripheral.wrap(side).isWireless()end)
    if ok and pcall(rednet.open,side) then
     if w then wireless=true else wired=true end
    end
   end
  end
  assert(wireless or wired,'Attach a modem directly to this computer')
  return wireless and (wired and 'MIXED' or 'WIRELESS') or 'WIRED'
 end
 function B.packet(kind,body,to)return {system='LZ01_DOMINATION',version=2,kind=kind,body=body,to=to} end
 function B.valid(p,k)return type(p)=='table' and p.system=='LZ01_DOMINATION' and p.version==2 and p.kind==k and type(p.body)=='table' and (p.to==nil or p.to==os.getComputerID()) end
 function B.validCommand(cmd,session)
  if type(cmd)~='table' or cmd.commandVersion~=B.commandVersion then return false,'Inkompatibelt kommando; uppdatera Bridge' end
  if cmd.coreSession~=session then return false,'Core-sessionen har ändrats; försök från aktuell färdvy' end
  if not sequence(cmd.sequence,1) or not sequence(cmd.clientStartedUtc,0) or not sequence(cmd.issuedAt,cmd.clientStartedUtc)
    or type(cmd.id)~='string' or #cmd.id==0 or #cmd.id>100 or type(cmd.command)~='string' or #cmd.command>40
    or (cmd.data~=nil and type(cmd.data)~='table') then return false,'Ogiltigt kommando' end
  return true
 end
 function B.validStatus(body)
  return type(body)=='table' and body.commandVersion==B.commandVersion and sequence(body.coreId,0)
   and type(body.coreSession)=='string' and #body.coreSession>0 and #body.coreSession<=100 and sequence(body.statusSequence,1)
   and sequence(body.orderRevision,0) and sequence(body.sessionStartedUtc,0) and sequence(body.statusUtc,body.sessionStartedUtc)
 end
 -- UTC from the host orders sessions and bounds delayed broadcasts; within a
 -- session, sequence numbers make duplicate or reordered telemetry inert.
 function B.statusTracker(utc)
  local s={}
  function s:accept(body,sender)
   if not B.validStatus(body) or (sender~=nil and sender~=body.coreId) then return false end
   if not recent(body,utc) then return false end
   local id,started=body.coreSession,body.sessionStartedUtc
   if self.core==body.coreId then
    if id==self.session then
     if started~=self.started or body.statusSequence<=self.sequence then return false end
    elseif started<=self.started then return false end
   end
   self.core,self.session,self.started,self.sequence=body.coreId,id,started,body.statusSequence
   return true
  end
  return s
 end
 -- A remembered ID is a hint, not an authority grant. A newer fresh Core can
 -- take its place only after the current link goes stale.
 function B.discovery(clock,utc,hint)
  local s={id=hint,tracker=B.statusTracker(utc)}
  function s:fresh()return self.seen~=nil and clock()-self.seen<3 end
  function s:reset() self.seen=nil end
  function s:accept(id,body)
   if not B.validPeer(id) or type(body)~='table' then return false end
   if body.commandVersion~=B.commandVersion then return false,'Inkompatibel Core-version' end
   if body.coreId~=id or not B.validStatus(body) then return false end
   if not recent(body,utc) then return false end
   if self.id~=id and self:fresh() then return false,'Flera Core-datorer upptäckta' end
   if not self.tracker:accept(body,id) then return false end
   local switched=self.id~=id
   self.id,self.seen=id,clock()
   if settings and settings.get('wecruise.last_core')~=id then
    pcall(function()settings.set('wecruise.last_core',id);settings.save()end)
   end
   return true,switched
  end
  return s
 end
 function B.send(id,k,b)return rednet.send(id,B.packet(k,b,id),B.protocol)end
 function B.decode(ev,a,b,c)
  if ev=='rednet_message' and c==B.protocol then return a,b,'REDNET' end
 end
 function B.broadcast(k,b)return rednet.broadcast(B.packet(k,b),B.protocol)end
 function B.num(n,fmt)return type(n)=='number' and string.format(fmt or '%.1f',n) or '--' end
 function B.time(n)if type(n)~='number' then return '--' end;n=math.max(0,math.floor(n+0.5));return string.format('%02d:%02d',math.floor(n/60),n%60)end
 function B.clip(t,n)return tostring(t or ''):sub(1,math.max(0,n))end
 function B.write(w,x,y,t,fg,bg)
  local W,H=w.getSize();if y<1 or y>H or x>W then return end
  t=tostring(t);if x<1 then t=t:sub(2-x);x=1 end
  if fg then w.setTextColor(fg) end;if bg then w.setBackgroundColor(bg) end
  w.setCursorPos(x,y);w.write(B.clip(t,W-x+1))
 end
 return B
end
return create('passenger')
