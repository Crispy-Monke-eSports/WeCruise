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
-- An interval describes every possible setpoint during the acquisition
-- window, including recently completed writes within motor settling time.
-- Revisions identify commands, NOT source/overload/topology measurements.
-- Never credit a pending decrease or an unverified external target change.
function K.commandInterval(m,history,revision,from,now,name)
 if not m or m.error or m.overstress~=false or not m.connected or not m.commandable
  or not A.finite(m.started) or not A.finite(m.finished or m.readFinished)
  or m.started>now or (m.finished or m.readFinished)>now or now-m.started>C.capabilityMaxAge
  or not A.finite(from) or not A.finite(revision) or revision<0 or revision%1~=0 then return nil,'SOURCE_STALE_OR_INVALID' end
 local cap=C.liftSign[name] and C.liftMax or name=='T1' and C.sideMax or C.mainMax
 local function valid(v) return A.finite(v) and math.abs(v)<=cap and (not C.liftSign[name] or v*C.liftSign[name]>=0) end
 if not valid(m.target) or not valid(m.expected) then return nil,'TARGET_UNKNOWN' end
 local lo,hi=math.min(m.target,m.expected),math.max(m.target,m.expected)
 local seen=m.observedRevision or 0
 if seen<0 or seen%1~=0 or seen>revision then return nil,'REVISION_INVALID' end
 if not m.inFlight and seen==revision and math.abs(m.target-m.expected)>C.motorTolerance then return nil,'EXTERNAL_TARGET' end
 local function include(v)
  lo=math.min(lo,v);hi=math.max(hi,v)
 end
 local oldest=math.max(1,revision-C.capabilityJournalSize+1)
 local complete=revision==0
 for rev=revision,oldest,-1 do
  local e=history and history[rev%C.capabilityJournalSize]
  if not e or e.revision~=rev or not A.finite(e.started) or e.started>now then return nil,'JOURNAL_GAP' end
  if not e.pending and A.finite(e.finished) and e.finished<from and rev<=seen and not (m.inFlight and rev==seen) then complete=true;break end
  if not e.pending and (not A.finite(e.finished) or e.finished<e.started or e.finished>now) then return nil,'WRITE_TIME' end
  if e.ok~=true and not e.pending and e.attempted~=false then return nil,'WRITE_UNCERTAIN' end
  if e.pending or e.attempted~=false then
   if not valid(e.prior) or not valid(e.target) then return nil,'TARGET_UNKNOWN' end
   include(e.prior);include(e.target)
  end
  if rev==1 then complete=true end
 end
 if not complete then return nil,'JOURNAL_TRUNCATED' end
 return {lower=lo,upper=hi,minAbs=lo<=0 and hi>=0 and 0 or math.min(math.abs(lo),math.abs(hi)),
  maxAbs=math.max(math.abs(lo),math.abs(hi)),sourceAt=m.started,revision=revision}
end
-- Meter read can fall anywhere inside the independently observed command
-- intervals. Charge the worst possible INCREASE on top of measured usage.
-- This deliberately overcounts simultaneous decreases. A source or identity
-- loss, invalid meter, or missing history never qualifies a new interval.
function K.intervalBudget(h,journal,revisions,now)
 if not h or h.blockDrive or h.gyroFault or h.degraded or not A.finite(now) then return nil,'HEALTH_RESTRICTED' end
 local budgets,intervals={},{};local oldest=now;local count=0
 for id,meter in pairs(h.meters or {}) do
  if not A.finite(meter.used) or not A.finite(meter.capacity) or meter.used<0 or meter.capacity<=0
   or not A.finite(meter.started) or not A.finite(meter.finished) or meter.started>meter.finished or meter.finished>now
   or now-meter.started>C.capabilityMaxAge then return nil,'METER_STALE_OR_INVALID' end
  local motors,extra={},0
  oldest=math.min(oldest,meter.started)
  for n,cost in pairs(meter.impact or {}) do
   local m=h.motors and h.motors[n];local known=h.topology and h.topology[n]
   if not A.finite(cost) or cost<=0 or not m or not known or not A.finite(m.started) then return nil,'MOTOR_OR_COST_UNKNOWN' end
   local bound,why=K.commandInterval(m,journal[n],revisions[n] or 0,math.min(meter.started,m.started or now)-C.motorSettle,now,n)
   if not bound then return nil,why end
   local idle=not C.liftSign[n] and bound.maxAbs==0 and m.speed==0 and m.hasSource==false
    and (meter.idle and meter.idle[n] or known.network==id) and (m.network==nil or m.network==id)
   local source=m.network==id and known.network==id and m.anchor~=nil and known.anchor==m.anchor
    and m.hasSource==true and A.finite(m.speed) and (bound.maxAbs==0 or math.abs(m.speed)>=.1)
   if not source and not idle then return nil,'SOURCE_OR_TOPOLOGY' end
   if C.liftSign[n] and bound.minAbs<1 then return nil,'LIFT_SOURCE_AT_ZERO' end
   if intervals[n] then return nil,'DUPLICATE_NETWORK_MOTOR' end
   intervals[n]=bound;oldest=math.min(oldest,bound.sourceAt)
   motors[n]={prior=bound.maxAbs,cost=cost}
   extra=extra+(bound.maxAbs-bound.minAbs)*cost;count=count+1
  end
  if not next(motors) then return nil,'EMPTY_METER' end
  for n,m in pairs(h.motors or {}) do if m.network==id and not motors[n] then return nil,'UNACCOUNTED_MOTOR' end end
  local usedUpper=meter.used+extra
  budgets[type(id)..':'..tostring(id)]={room=math.max(0,meter.capacity*(1-C.kineticHeadroom)-usedUpper),
   motors=motors,capacity=meter.capacity,used=meter.used,usedUpper=usedUpper,intervalCharge=extra,network=id,provisional=meter.provisional}
 end
 for n in pairs(C.motors) do if not intervals[n] then return nil,'INCOMPLETE_NETWORK' end end
 if count==0 then return nil,'METER_UNAVAILABLE' end
 return {quality='INTERVAL_ESTIMATED',sourceAt=oldest,validUntil=oldest+C.capabilityMaxAge,budgets=budgets,intervals=intervals},nil
end

return K
