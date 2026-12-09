-- Communication gateway: validates, fences, queues and acknowledges orders.
-- The flight manager alone applies logical effects. Network sends are external.
local B=require('domination_bus')
local A=require('domination_math')
local G={};G.__index=G
local function hold(cmd)return cmd.command=='hold' end
local function expired(cmd,utc)
 return not A.finite(utc) or utc-cmd.issuedAt>B.commandFreshness or cmd.issuedAt-utc>2000
end
local function trimData(cmd)
 local d=cmd.data or {}
 if cmd.command=='plan' or cmd.command=='plan_and_depart' then
  return {x=type(d.x)=='number' and d.x or nil,z=type(d.z)=='number' and d.z or nil,
   clearance=type(d.clearance)=='number' and d.clearance or nil,
   label=type(d.label)=='string' and d.label:sub(1,48) or nil,
   heading=type(d.heading)=='number' and d.heading or type(d.heading)=='string' and d.heading:sub(1,32) or d.heading~=nil and 'INVALID' or nil}
 elseif cmd.command=='depart' then
  return {planId=type(d.planId)=='string' and d.planId:sub(1,101) or nil,planRevision=type(d.planRevision)=='number' and d.planRevision or nil}
 elseif cmd.command=='arrival.change_height' or cmd.command=='arrival.authorize_search' then
  return {planId=type(d.planId)=='string' and d.planId:sub(1,101) or nil,planRevision=type(d.planRevision)=='number' and d.planRevision or nil,arrivalDecisionId=type(d.arrivalDecisionId)=='string' and d.arrivalDecisionId:sub(1,141) or nil,clearance=type(d.clearance)=='number' and d.clearance or nil}
 elseif cmd.command=='set_announcements' then
  if type(d.enabled)=='boolean' then return {enabled=d.enabled} end
  return {}
 end
 return {}
end
function G.new(session)
 return setmetatable({session=session,senders={},sourceCount=0,received=0,rejected=0,normal={},pending={},cache={},history={},out={},priorityOut={},droppedResponses=0},G)
end
function G:response(cmd,state,message)
 return {id=cmd.id,ok=state=='COMMITTED',message=message,state=state,commandVersion=B.commandVersion,coreSession=self.session,
  sequence=A.finite(cmd.sequence) and cmd.sequence or nil}
end
function G:queueResponse(cmd,kind,body)
 local q=hold(cmd) and self.priorityOut or self.out
 local cap=hold(cmd) and 16 or 64
 if #q>=cap then table.remove(q,1);self.droppedResponses=self.droppedResponses+1 end
 q[#q+1]={kind=kind,body=body,to=cmd.source}
end
function G:cacheResult(cmd,reply)
 local key=cmd.key or cmd.id;self.cache[key]=reply;self.history[#self.history+1]=key
 if #self.history>32 then self.cache[table.remove(self.history,1)]=nil end
end
function G:complete(cmd,ok,message)
 self.pending[cmd.key or cmd.id]=nil
 local reply=self:response(cmd,ok and 'COMMITTED' or 'REJECTED',message or (ok and 'Flight accepted' or 'Rejected'))
 self:cacheResult(cmd,reply);self:queueResponse(cmd,'ack',reply)
 if not ok then self.rejected=self.rejected+1 end
end
function G:admit(cmd,utc,source)
 -- Rednet sender, never a payload field, namespaces requests and replies.
 if type(cmd)~='table' or not B.validPeer(source) then return false end
 local request={id=cmd.id,command=cmd.command,sequence=cmd.sequence,source=source}
 local function reject(reason)
  self.rejected=self.rejected+1
  if type(request.id)=='string' and #request.id<=100 then
   self:queueResponse(request,'ack',self:response(request,'REJECTED',reason))
  end
  return false
 end
 local valid,why=B.validCommand(cmd,self.session)
 if not valid then return reject(why) end
 local key=source..':'..cmd.id
 local cached=self.cache[key]
 if cached then
  if cached.sequence~=cmd.sequence then return reject('Begärans ID används redan') end
  self:queueResponse(request,'ack',cached);return false
 end
 local pending=self.pending[key]
 if pending then
  if pending.sequence~=cmd.sequence then return reject('Begärans ID används redan') end
  self:queueResponse(request,'receipt',self:response(request,'RECEIVED','Order köad'));return false
 end
 if expired(cmd,utc) then return reject('Ordern är för gammal') end
 -- Reclaim only a fence whose accepted timestamps can no longer be valid.
 -- Every bridge keeps its own sequence and boot epoch; an older boot cannot
 -- replace a newer one. A restarted bridge starts at sequence one.
 for id,fence in pairs(self.senders) do
  if utc-fence.latest>B.commandFreshness then
   self.senders[id]=nil;self.sourceCount=self.sourceCount-1
  end
 end
 local fence=self.senders[source]
 if fence and (cmd.clientStartedUtc<fence.started or
   (cmd.clientStartedUtc==fence.started and cmd.sequence<=fence.sequence)) then
  return reject('Ordern tillhör en äldre bryggstart eller sekvens')
 end
 if not fence then
  if self.sourceCount>=32 then return reject('För många aktiva bryggor') end
  self.sourceCount=self.sourceCount+1
 end
 self.senders[source]={started=cmd.clientStartedUtc,sequence=cmd.sequence,latest=math.max(fence and fence.latest or 0,cmd.issuedAt)}
 local order={id=cmd.id,key=key,source=source,command=cmd.command,sequence=cmd.sequence,issuedAt=cmd.issuedAt,
  orderRevision=cmd.orderRevision,data=trimData(cmd)}
 if hold(order) then
  if self.urgent then self:complete(self.urgent,false,'Superseded by newer HOLD') end
  for _,old in ipairs(self.normal)do self:complete(old,false,'Superseded by HOLD') end
  self.normal={};self.urgent=order
 elseif #self.normal>=16 then
  self:complete(order,false,'Command queue full');return false
 else self.normal[#self.normal+1]=order end
 self.received=self.received+1;self.pending[key]=order
 self:queueResponse(order,'receipt',self:response(order,'RECEIVED','Order queued'))
 return true,hold(order)
end
function G:take(utc)
 if self.urgent then local q=self.urgent;self.urgent=nil;return q end
 while #self.normal>0 do
  local q=table.remove(self.normal,1)
  if expired(q,utc) then self:complete(q,false,'Order expired in queue') else return q end
 end
end
function G:nextResponse()
 local q=#self.priorityOut>0 and self.priorityOut or self.out
 return table.remove(q,1)
end
function G:status()
 return {received=self.received,rejected=self.rejected,queued=#self.normal+(self.urgent and 1 or 0),
  bridges=self.sourceCount,responseDepth=#self.out+#self.priorityOut,droppedResponses=self.droppedResponses}
end
return G
