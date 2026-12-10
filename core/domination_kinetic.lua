-- Optional predictive stress budget for a surveyed, measured network.
-- A stale, incomplete or incoherent row grants no authority; the existing
-- reactive derating remains in force independently of this bound.
local A=require('domination_math')
local C=require('domination_config')
local K={}
function K.budgets(motors,meters)
 local out={}
 for id,r in pairs(meters or {}) do
  if A.finite(r.used) and A.finite(r.capacity) and r.used>=0 and r.capacity>0 then
   local rows,complete={},true
   for n,m in pairs(motors) do
    if m.network==id then
     local coeff=r.impact and r.impact[n]
     if not A.finite(m.target) or m.error or not A.finite(coeff) or coeff<=0 then complete=false
     else rows[n]={prior=math.abs(m.target),cost=coeff} end
    elseif r.impact and r.impact[n]~=nil then complete=false end
   end
   if complete and next(rows) then
    out[type(id)..':'..tostring(id)]={room=math.max(0,r.capacity*(1-C.kineticHeadroom)-r.used),motors=rows}
   end
  end
 end
 return out
end
function K.summary(budgets,motors)
 local room,known
 for _,group in pairs(budgets) do
  room=math.min(room or math.huge,group.room)
  known=known or {}
  for n in pairs(group.motors) do known[n]=true end
 end
 if not known then return nil end
 local complete=true
 for n in pairs(motors) do if not known[n] then complete=false end end
 return {room=room,complete=complete}
end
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
