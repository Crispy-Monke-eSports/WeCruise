-- Bridge communication state. No terminal/input/peripheral operations.
-- The caller schedules sends and displays results; this module owns the
-- session, telemetry freshness, serial, ordinary queue and urgent HOLD slot.
local B=require('domination_bus')
local Q={};Q.__index=Q
function Q.new(computer,clock,utc)
 return setmetatable({computer=computer,clock=clock,utc=utc,serial=0,tracker=B.statusTracker()},Q)
end
function Q:fresh()return self.status and self.seen and self.clock()-self.seen<3 end
function Q:acceptStatus(body)
 if B.validStatus(body) then
  if not self.tracker:accept(body) then return false end
  local notice
  if body.coreSession~=self.session then
   if self.urgent or self.pending then notice='Core restarted; prior order result unknown' end
   self.urgent,self.pending=nil,nil;self.session=body.coreSession;self.serial=body.commandSequence
  end
  self.status=body;self.seen=self.clock();return true,notice
 elseif not self.session and type(body)=='table' then
  -- Legacy/incompatible status is visible but cannot grant a session or
  -- permit a command. Keep diagnostics during a rolling update.
  self.status=body;self.seen=self.clock()
  return true,'Incompatible Core command protocol; update Core'
 end
 return false
end
function Q:enqueue(cmd,data)
 local hold=cmd=='hold' or cmd=='stop'
 local status=self.status;local session=self.session
 if not status or not session then return 'No Core session; command not sent' end
 if not hold and not self:fresh() then return 'No live link; command not sent' end
 if status.commandVersion~=3 then return 'Incompatible Core command protocol; update Core' end
 if status.multiBridge~=true and status.captainId and status.captainId~=self.computer then return 'Wrong captain ID: Core expects #'..status.captainId end
 if status.multiBridge==true and not hold and cmd~='ping' and status.orderBusy==true then return 'Core processing an order; wait for fresh status' end
 if status.multiBridge==true and not hold and cmd~='ping' and type(status.orderRevision)~='number' then return 'No current order revision; command not sent' end
 if cmd=='plan_and_depart' and status.directDepartureAvailable~=true then return 'Core does not support direct departure' end
 if self.urgent then return 'HOLD awaiting result; check Core' end
 if self.pending and not hold then return 'Order awaiting result; HOLD remains available' end
 self.serial=math.max(self.serial,status.commandSequence or 0)+1
 local id=tostring(self.computer)..'-'..tostring(self.utc())..'-'..self.serial
 local p={id=id,command=cmd,data=data or {},commandVersion=3,coreSession=session,sequence=self.serial,issuedAt=self.utc(),multiBridge=status.multiBridge==true,orderRevision=status.orderRevision}
 local q={packet=p,nextAt=0,deadline=self.clock()+20}
 if hold then self.pending=nil;self.urgent=q else self.pending=q end
 return hold and 'HOLD queued; delivery not confirmed' or 'Order queued; awaiting Core'
end
function Q:nextSend()
 local q=self.urgent or self.pending
 if not q then return nil end
 local now=self.clock()
 if now>=q.deadline then
  local urgent=self.urgent==q
  if urgent then self.urgent=nil else self.pending=nil end
  return nil,urgent and 'HOLD result unknown; check Core' or 'Order result unknown; check Core'
 elseif now>=q.nextAt then
  q.nextAt=now+2;return q.packet
 end
end
function Q:reply(kind,ack)
 local q=self.urgent or self.pending
 if not q or type(ack)~='table' or ack.id~=q.packet.id or ack.commandVersion~=3 or ack.coreSession~=self.session or ack.sequence~=q.packet.sequence then return nil end
 if kind=='receipt' then return 'Core received order; awaiting result'
 elseif kind=='ack' and type(ack.ok)=='boolean' and type(ack.message)=='string' then
  if self.urgent==q then self.urgent=nil else self.pending=nil end
  return (ack.ok and 'OK: ' or 'REJECTED: ')..ack.message
 end
end
return Q
