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
-- A revoked horizontal drive needs a stop even if regular readback or
-- bearings have failed. A present controller and actual target readback
-- are separate facts: writing zero alone is not verified zero.
function G.stopMotor(name,lease)
 local id=C.motors[name]
 if not id or C.liftSign[name] then return rejected('Invalid propulsion motor') end
 local path=C.motorPrefix..id
 if peripheral.isPresent then
  local ok,present=pcall(peripheral.isPresent,path)
  if ok and present==false then return {ok=true,attempted=false,disconnected=true} end
 end
 local result=G.motor(name,0,lease)
 if not result.ok or result.stale then return result end
 result.writeAccepted=true
 local read,actual=pcall(peripheral.call,path,'getTargetSpeed')
 if (not read or not A.finite(actual) or actual~=0) and permitted(lease) then
  result.stopRetried=true
  if read and A.finite(actual) then
   -- Zero is idempotent and can be retried once. Never accept nonzero RPM.
   local retry=G.motor(name,0,lease)
   retry.started=result.started;retry.stopRetried=true;retry.writeAccepted=true
   if not retry.ok or retry.stale then return retry end
   result=retry
  end
  read,actual=pcall(peripheral.call,path,'getTargetSpeed')
 end
 if read and A.finite(actual) then
  result.readback=actual;result.verified=actual==0
  if not result.verified then result.ok=false;result.error='Target readback did not confirm zero' end
 else result.verified=false;result.verificationUnavailable=true end
 result.stale=not permitted(lease)
 result.finished=os.clock()
 return result
end
function G.burner(name,target,lease)
 if not burners[name] or not integer(target) or target<0 or target>C.gasMax then return rejected('Invalid burner target') end
 -- A requested off level maps to this burner controller's measured floor.
 target=math.max(C.gasMinTarget,target)
 return apply(target,lease,function() local b=assert(peripheral.wrap(name),'missing burner');b.setTargetAmount(target) end)
end
return G
