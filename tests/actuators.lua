-- Generation/freshness checks and correction after a yielding hardware write.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local actual,attempts={},0;local gen=1;local yieldNext=false
local function write(name,target)
 attempts=attempts+1
 if yieldNext then yieldNext=false;coroutine.yield('in-flight') end
 actual[name]=target
end
peripheral={call=function(name,method,target)assert(method=='setTargetSpeed');write(name,target)end,
 wrap=function(name)return {setTargetAmount=function(target)write(name,target)end}end}
local G=require('domination_actuators')
assert(not G.motor('M1',257).ok and not G.motor('M1',0/0).ok and not G.motor('S1',1).ok and not G.motor('bad',0).ok)
assert(not G.burner('unmapped',100).ok and not G.burner('ship_hot_air_burner_6',501).ok and attempts==0)
assert(G.motor('M1',10,function()return false end).stale and attempts==0)
local extreme=require('domination_test_flight').motorOverride('OVERDRIVE_PITCH_UP')
assert(math.abs(extreme.S1)==256 and extreme.S1==-extreme.S3)
assert(not G.motor('S1',extreme.S1).ok)
assert(not G.motor('S1',extreme.S1,function()return true end,'PITCH_UP').ok)
assert(not G.motor('S1',extreme.S1,nil,'OVERDRIVE_PITCH_UP').ok)
assert(G.motor('S1',extreme.S1,function()return false end,'OVERDRIVE_PITCH_UP').stale and attempts==0)
assert(G.motor('S1',extreme.S1,function()return true end,'OVERDRIVE_PITCH_UP').ok)
assert(not G.motor('S1',257,function()return true end,'OVERDRIVE_PITCH_UP').ok)
assert(G.motor('T1',256).ok and G.motor('T1',-256).ok and not G.motor('T1',257).ok and not G.motor('T1',-257).ok)
yieldNext=true
local result;local co=coroutine.create(function()result=G.burner('ship_hot_air_burner_6',100,function()return gen==1 end)end)
local ok,w=coroutine.resume(co);assert(ok and w=='in-flight');gen=2;assert(coroutine.resume(co));assert(result.ok and result.stale and result.attempted,'detect post-yield stale burner')
-- Real engine uses the gateway and stops propulsion after a generation change.
package.loaded.domination_control={new=function()return {}end,step=function()return {M1=100,M2=100,T1=30,S1=-20,S2=-20,S3=-20,S4=-20},{collective=20}end}
package.loaded.domination_sensors={}
parallel={waitForAll=function(...)for _,job in ipairs({...})do job()end end}
local E=require('domination_engine')
E.health={time=0,issues={},blockDrive=false,gyroFault=false};E.gas={time=0,ready=true}
gen=3;yieldNext=true;local stale,success
co=coroutine.create(function()local h;success,_,h,stale=E.update({time=0,dt=.05,pressure=1},{},function()return gen==3 end)end)
ok,w=coroutine.resume(co);assert(ok and w=='in-flight');gen=4
ok,w=coroutine.resume(co);assert(ok,w);assert(success and stale and not E.lastMotorOK,'stale cycle reported without inventing success')
for _,name in ipairs({'M1','M2','T1'})do assert(actual[C.motorPrefix..C.motors[name]]==0,'stale propulsion corrected '..name)end
-- The engine never attempts commands against a controller whose fresh
-- readback failed. A later successful poll must force a fresh write.
local missing=C.motorPrefix..C.motors.S1
local originalWrap=peripheral.wrap
local absent=true
peripheral.wrap=function(name)
 if name==missing and absent then return nil end
 return {getTargetSpeed=function()return actual[name] or 0 end,
  getSpeed=function()return 20 end,isOverstressed=function()return false end,
  hasSource=function()return true end,getNetworkId=function()return 8 end}
end
actual[missing]=-10
local broken=E.pollHealth()
assert(not broken.availability.S1 and broken.blockDrive and broken.gyroFault and broken.availability.S2)
E.update({time=broken.time,dt=.05,pressure=1},{},function()return true end)
assert(actual[missing]==-10 and E.cmd.S1==nil,'unavailable motor is not written or treated as commanded')
absent=false
local recovered=E.pollHealth()
assert(recovered.availability.S1)
E.update({time=recovered.time,dt=.05,pressure=1},{},function()return true end)
assert(actual[missing]==-20,'next valid generation rewrites recovered motor')
peripheral.wrap=originalWrap
print('PASS: actuator hard limits, stale leases, yielding-write correction and motor reconnect')
