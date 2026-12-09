-- Exclusive boundary for flight-critical motor and burner writes.
-- The caller owns controller policy. This gateway enforces physical target
-- bounds and a caller-supplied generation/freshness lease at write time.
local C=require('domination_config');local A=require('domination_math')
local G={}
local burners={}
for _,zone in pairs(C.burnerZones) do for _,suffix in ipairs(zone.suffixes) do burners['ship_hot_air_burner_'..suffix]=true end end
local function permitted(lease)
 if not lease then return true end
 local ok,valid=pcall(lease);return ok and not not valid
end
local function integer(x) return A.finite(x) and x==math.floor(x) end
local function rejected(reason) return {ok=false,attempted=false,error=reason} end
local function apply(target,lease,write)
 if not permitted(lease) then return {ok=false,attempted=false,stale=true,error='Superseded before write'} end
 local started=os.clock()
 local ok,why=pcall(write)
 local stale=not permitted(lease)
 return {ok=ok,attempted=true,stale=stale,target=target,started=started,finished=os.clock(),error=not ok and tostring(why) or nil}
end
function G.motor(name,target,lease,experiment)
 local id=C.motors[name]
 if not id or not integer(target) then return rejected('Invalid motor or RPM') end
 local limit=name=='T1' and C.sideMax or (C.liftSign[name] and C.liftMax or C.mainMax)
 if math.abs(target)>256 then return rejected('Motor target outside controller range') end
 if math.abs(target)>limit or (C.liftSign[name] and target*C.liftSign[name]<0) then
  -- Exceptional output must match an exact fixed test-stage command AND
  -- possess a live supervisor lease. No generic override or network RPM API.
  local expected=experiment and type(lease)=='function' and require('domination_test_flight').motorOverride(experiment)
  if not expected or expected[name]~=target then return rejected('Motor target outside hard envelope') end
 end
 return apply(target,lease,function() peripheral.call(C.motorPrefix..id,'setTargetSpeed',target) end)
end
function G.burner(name,target,lease)
 if not burners[name] or not integer(target) or target<0 or target>C.gasMax then return rejected('Invalid burner target') end
 return apply(target,lease,function() local b=assert(peripheral.wrap(name),'missing burner');b.setTargetAmount(target) end)
end
return G
