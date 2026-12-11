-- Optional predictive stress budget for a surveyed, measured network.
-- A stale, incomplete or incoherent row grants no authority; the existing
-- reactive derating remains in force independently of this bound.
local A=require('domination_math')
local C=require('domination_config')
local K={}
function K.budgets(motors,meters,topology)
 local out={}
 for id,r in pairs(meters or {}) do
  if A.finite(r.used) and A.finite(r.capacity) and r.used>=0 and r.capacity>0 then
   local rows,complete={},true
   for n,m in pairs(motors) do
    local idle=r.idle and r.idle[n] and m.network==nil and m.target==0
     and m.speed==0 and m.hasSource==false and m.overstress==false and not m.error
     and (not topology or not topology[n] or topology[n].network==nil or topology[n].network==id)
    if m.network==id or idle then
     local coeff=r.impact and r.impact[n]
     if not A.finite(m.target) or m.error or not A.finite(coeff) or coeff<=0 then complete=false
     else rows[n]={prior=math.abs(m.target),cost=coeff} end
    elseif r.impact and r.impact[n]~=nil then complete=false end
   end
   for n in pairs(r.impact or {}) do if not rows[n] then complete=false end end
   if complete and next(rows) then
    out[type(id)..':'..tostring(id)]={room=math.max(0,r.capacity*(1-C.kineticHeadroom)-r.used),motors=rows,provisional=r.provisional or nil,network=id,capacity=r.capacity,used=r.used}
   end
  end
 end
 return out
end
-- A measurement anchor is immutable. Incoherent polls do not renew its age
-- or move the charged RPM baseline. Only a verified new anchor credits reductions.
function K.retain(anchor,motors,meters,now)
 if not anchor or not A.finite(anchor.time) or now<anchor.time or now-anchor.time>C.healthTimeout then return nil,'EXPIRED' end
 local retained={}
 for key,group in pairs(anchor.budgets) do
  local meter=meters and meters[group.network]
  if not meter or not A.finite(meter.used) or not A.finite(meter.capacity) then return nil,'METER_UNAVAILABLE' end
  if meter.capacity~=group.capacity or meter.used>=meter.capacity*(1-C.kineticHeadroom) then return nil,'CAPACITY_CHANGED_OR_LOW' end
  for n in pairs(group.motors) do
   local m=motors[n]
   local idle=m and meter.idle and meter.idle[n] and m.network==nil and m.target==0 and m.speed==0 and m.hasSource==false
   if not m or m.error or m.overstress~=false then return nil,'TOPOLOGY_OR_HEALTH_CHANGED' end
   if m.network~=group.network and not idle then
    -- An incoherent missing/changed ID is no proof of a new topology.
    -- Do not credit reductions or renew the anchor on this sample.
    if m.network~=nil or m.identityCoherent~=false or m.hasSource~=true or not A.finite(m.speed) or math.abs(m.speed)<.1 then return nil,'TOPOLOGY_OR_HEALTH_CHANGED' end
   end
  end
  local view={};for k,v in pairs(group) do view[k]=v end
  -- A newer, incoherent meter can restrict further increases but cannot
  -- move the measurement anchor or credit a reduction.
  view.observedRoom=math.max(0,meter.capacity*(1-C.kineticHeadroom)-meter.used)
  retained[key]=view
 end
 return retained,'RETAINED'
end
-- Independently fence each metered network. An unrelated RSC write must
-- not invalidate an otherwise coherent measurement. A changed identity
-- or health observation is never allowed to renew the previous anchor.
function K.qualify(previous,motors,meters,topology,fence,now)
 local budgets,anchors,status={}, {}, {}
 local oldest
 for id,meter in pairs(meters or {}) do
  local key=type(id)..':'..tostring(id)
  local coherent=true
  for n,m in pairs(motors) do
   local known=topology and topology[n]
   if meter.impact and meter.impact[n]~=nil or m.network==id or known and known.network==id then
    if not fence[n] or m.identityCoherent==false or m.inFlight or m.error or m.overstress~=false then coherent=false end
   end
  end
  local old=previous and previous[key]
  local anchor,view,why
  if coherent then
   local direct=K.budgets(motors,{[id]=meter},topology)[key]
   if direct then
    local stamp=A.finite(meter.started) and meter.started or now
    for n in pairs(direct.motors) do local at=motors[n].started;if A.finite(at) then stamp=math.min(stamp,at) end end
    if stamp<=now and now-stamp<=C.healthTimeout then
     anchor={time=stamp,budgets={[key]=direct}};view=direct;why='MEASURED'
    else why='EXPIRED' end
   else why='TOPOLOGY_OR_HEALTH_CHANGED' end
  else
   local retained
   retained,why=K.retain(old,motors,meters,now)
   if retained then anchor=old;view=retained[key] end
  end
  status[key]=why
  if view then budgets[key]=view;anchors[key]=anchor;oldest=math.min(oldest or anchor.time,anchor.time) end
 end
 for key in pairs(previous or {}) do if not status[key] then status[key]='METER_UNAVAILABLE' end end
 return budgets,anchors,status,oldest
end
-- Parallel writes cannot spend a pending reduction. Check the peak of
-- acknowledged starting commands and the candidate. A pure reduction
-- remains permitted even if a newer measurement says we are over budget.
-- Charge acknowledged increases against the unchanged measured anchor.
-- A pending or acknowledged decrease never credits extra capacity until
-- a new coherent meter observation. The allocator sees this rebased room.
function K.forCommands(budgets,commanded)
 if not budgets then return nil end
 local out={}
 for id,group in pairs(budgets) do
  local g={};for k,v in pairs(group) do g[k]=v end
  g.motors={};local spent=0
  for n,m in pairs(group.motors) do
   local prior=math.max(m.prior,math.abs(commanded[n] or m.prior))
   spent=spent+(prior-m.prior)*m.cost
   g.motors[n]={prior=prior,cost=m.cost}
  end
  g.room=math.min(math.max(0,group.room-spent),group.observedRoom or math.huge);out[id]=g
 end
 return out
end
function K.transitionFeasible(before,after,budgets)
 for _,group in pairs(budgets or {}) do
  local existing,peak=0,0
  for n,m in pairs(group.motors) do
   local a=before[n];local b=after[n]
   if a==nil then a=m.prior end
   if b==nil then b=a end
   local old=math.max(0,math.abs(a)-m.prior)*m.cost
   existing=existing+old
   peak=peak+math.max(old,math.max(0,math.abs(b)-m.prior)*m.cost)
  end
  if peak>math.max(group.room,existing)+1e-7 or peak-existing>(group.observedRoom or math.huge)+1e-7 then return false end
 end
 return true
end
function K.summary(budgets,motors)
 local room,known,provisional
 for _,group in pairs(budgets) do
  room=math.min(room or math.huge,group.room);provisional=provisional or group.provisional
  known=known or {}
  for n in pairs(group.motors) do known[n]=true end
 end
 if not known then return nil end
 local complete=true
 for n in pairs(motors) do if not known[n] then complete=false end end
 return {room=room,complete=complete,provisional=provisional or nil}
end
-- Build a reservation view for candidate targets. A motor slowing down
-- cannot fund a concurrent acceleration; only observed target RPM counts.
-- Exact experimental targets are charged first, but not silently clipped.
function K.reservation(budgets,targets,except)
 local byMotor={}
 for _,group in pairs(budgets or {}) do
  local remaining=group.room
  for n,m in pairs(group.motors) do
   if n~=except and targets[n]~=nil then
    remaining=remaining-math.max(0,math.abs(targets[n])-m.prior)*m.cost
   end
  end
  for n,m in pairs(group.motors) do
   byMotor[n]=math.floor(m.prior+math.max(0,remaining)/m.cost+1e-8)
  end
 end
 return byMotor
end
function K.feasible(targets,budgets,override)
 for _,group in pairs(budgets or {}) do
  local fixed,ordinary=0,0
  for n,m in pairs(group.motors) do
   if targets[n]~=nil then
    local rise=math.max(0,math.abs(targets[n])-m.prior)*m.cost
    if override and override[n]~=nil then fixed=fixed+rise else ordinary=ordinary+rise end
   end
  end
  if ordinary>math.max(0,group.room-fixed)+1e-7 then return false end
 end
 return true
end
-- Hypothetical group projection for braking forecasts only. Never apply
-- this to the final motor mix; reserve capacity inside the allocator.
function K.limit(out,budgets,override,liftOnly)
 local limited=false
 for _,group in pairs(budgets or {}) do
  local committed,normal,reducible=0,0,{}
  for n,m in pairs(group.motors) do
   local value=out[n]
   if value~=nil then
    local extra=math.max(0,math.abs(value)-m.prior)*m.cost
    if (override and override[n]~=nil) or ((not not C.liftSign[n])~=liftOnly) then
     committed=committed+extra
    else
     normal=normal+extra;reducible[n]=extra
    end
   end
  end
  local room=math.max(0,group.room-committed)
  if normal>room then
   local fraction=room/normal
   for n,extra in pairs(reducible) do if extra>0 then
    local value,m=out[n],group.motors[n]
    -- No credit for pending decreases: writes run in parallel.
    out[n]=(value<0 and -1 or 1)*math.floor(m.prior+(math.abs(value)-m.prior)*fraction)
   end end
   limited=true
  end
 end
 return limited
end
return K
