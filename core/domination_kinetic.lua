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
    out[type(id)..':'..tostring(id)]={room=math.max(0,r.capacity*(1-C.kineticHeadroom)-r.used),motors=rows,provisional=r.provisional or nil}
   end
  end
 end
 return out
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
