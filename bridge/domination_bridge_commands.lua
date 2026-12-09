-- Bridge communication state. No terminal/input/peripheral operations.
-- The caller schedules sends and displays results; this module owns the
-- session, telemetry freshness, serial, ordinary queue and urgent HOLD slot.
local B=require('domination_bus')
local Q={};Q.__index=Q
function Q.new(computer,clock,utc,hint)
 return setmetatable({computer=computer,clock=clock,utc=utc,started=utc(),serial=0,discovery=B.discovery(clock,utc,hint)},Q)
end
function Q:fresh()return self.status and not self.conflict and self.discovery:fresh() end
function Q:detach()
 self.discovery:reset()
 self.seen=nil
end
function Q:acceptStatus(body,sender)
 local accepted,reason=self.discovery:accept(sender,body)
 if not accepted then
  if reason=='Flera Core-datorer upptäckta' then self.conflict=self.clock() end
  return false,reason
 end
 local notice
 if self.conflict and self.clock()-self.conflict>=3 then self.conflict=nil end
 if reason or body.coreSession~=self.session then
  if self.urgent or self.pending then notice='Core har bytts eller startats om. Tidigare orders resultat är okänt.' end
  self.urgent,self.pending=nil,nil;self.session=body.coreSession;self.serial=0
 end
 self.status=body;self.seen=self.discovery.seen
 return true,notice
end
function Q:enqueue(cmd,data)
 local hold=cmd=='hold'
 local status=self.status;local session=self.session
 if not status or not session then return 'Ingen aktuell Core-session. Ordern skickades inte.' end
 if not hold and not self:fresh() then return 'Ingen aktuell Core-länk. Ordern skickades inte.' end
 if not hold and cmd~='ping' and status.orderBusy==true then return 'Core behandlar en order. Vänta på ny status.' end
 if self.urgent then return 'HÅLL väntar på svar från Core.' end
 if self.pending and not hold then return 'En order väntar på svar. HÅLL är tillgängligt.' end
 self.serial=self.serial+1
 local id=self.computer..'-'..self.started..'-'..self.serial
 local p={id=id,command=cmd,data=data or {},commandVersion=B.commandVersion,coreSession=session,sequence=self.serial,issuedAt=self.utc(),
  clientStartedUtc=self.started,orderRevision=status.orderRevision}
 local q={packet=p,nextAt=0,deadline=self.clock()+20}
 if hold then self.pending=nil;self.urgent=q else self.pending=q end
 return hold and 'HÅLL köad. Väntar på Core.' or 'Order köad. Väntar på Core.'
end
function Q:nextSend()
 local q=self.urgent or self.pending
 if not q then return nil end
 local now=self.clock()
 if now>=q.deadline then
  local urgent=self.urgent==q
  if urgent then self.urgent=nil else self.pending=nil end
  return nil,urgent and 'Resultat okänt för HÅLL. Kontrollera Core.' or 'Orderns resultat är okänt. Kontrollera Core.'
 elseif now>=q.nextAt then
  q.nextAt=now+2;return q.packet
 end
end
function Q:reply(kind,ack)
 local q=self.urgent or self.pending
 if not q or type(ack)~='table' or ack.id~=q.packet.id or ack.commandVersion~=B.commandVersion or ack.coreSession~=self.session or ack.sequence~=q.packet.sequence then return nil end
 if kind=='receipt' then return 'Core har tagit emot ordern. Väntar på beslut.'
 elseif kind=='ack' and type(ack.ok)=='boolean' and type(ack.message)=='string' then
  if self.urgent==q then self.urgent=nil else self.pending=nil end
  return (ack.ok and 'OK: ' or 'Avvisad: ')..ack.message
 end
end
return Q
