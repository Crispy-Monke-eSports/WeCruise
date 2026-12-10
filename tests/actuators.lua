-- Generation/freshness checks and correction after a yielding hardware write.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local actual,attempts={},0;local gen=1;local yieldNext=false
local function write(name,target)
 attempts=attempts+1
 if yieldNext then yieldNext=false;coroutine.yield('in-flight') end
 actual[name]=target
end
local readErrors,misreported,offline={},{},{}
peripheral={call=function(name,method,target)
  assert(not offline[name],'detached')
  if method=='setTargetSpeed' then write(name,target)
  elseif method=='getTargetSpeed' then assert(not readErrors[name],'target read failed');return misreported[name] or actual[name]
  else error('unexpected peripheral method') end
 end,
 isPresent=function(name)return not offline[name]end,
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
  hasSource=function()return true end,getNetworkId=function()return 8 end,
  setTargetSpeed=function(v)write(name,v)end}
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
-- A read failure is not disconnection: send zero, but do not claim we
-- independently verified it. Direct set/get success can verify true zero.
local m1,m2=C.motorPrefix..C.motors.M1,C.motorPrefix..C.motors.M2
local liftWrap=peripheral.wrap
peripheral.wrap=function(name)
 local dev=liftWrap(name)
 if not dev or offline[name] then return nil end
 if readErrors[name] then dev.getTargetSpeed=function()error('readback unavailable')end end
 return dev
end
actual[m1]=100;actual[m2]=80;readErrors[m1]=true;offline[m2]=true
local bad=E.pollHealth()
assert(bad.commandable.M1 and not bad.availability.M1 and not bad.verified.M1)
assert(not bad.commandable.M2 and not bad.availability.M2 and not bad.verified.M2)
assert(E.stopDrive() and actual[m1]==0 and actual[m2]==80)
assert(E.driveStop.M1.commanded and not E.driveStop.M1.verified and E.driveStop.M1.verificationUnavailable)
assert(E.driveStop.M2.disconnected and not E.driveStop.M2.commanded and E.cmd.M2==nil)
readErrors[m1]=false;offline[m2]=false
assert(E.stopDrive() and E.driveStop.M1.verified and E.driveStop.M2.verified and actual[m2]==0)
misreported[m1]=3
assert(not E.stopDrive() and E.driveStop.M1.commanded and not E.driveStop.M1.verified and E.driveStop.M1.readback==3,'nonzero readback must not claim stop')
misreported[m1]=nil
local sample={time=os.clock(),dt=.05,pressure=1};E.gas.time=sample.time
local function startBatch(initial)
 E.health=initial;assert(E.stopDrive());yieldNext=true
 local running=coroutine.create(function()success,_,_,stale=E.update(sample,{},function()return true end)end)
 local runningOK,point=coroutine.resume(running)
 assert(runningOK and point=='in-flight',point)
 return running
end
local function checkCorrection(running)
 local resumed,why=coroutine.resume(running);assert(resumed,why)
 assert(stale and success,'awaiting old batch must be invalidated without claiming success')
 assert(actual[m1]==0 and actual[m2]==0 and not E.lastMotorOK,'post-yield zero correction')
end
local base={time=sample.time,availability={M1=true,M2=true,T1=true},commandable={M1=true,M2=true,T1=true}}
local running=startBatch(base)
E.health={time=sample.time,availability=base.availability,commandable=base.commandable,stressCaps={main=50}}
checkCorrection(running)
running=startBatch(base)
E.health={time=sample.time,availability=base.availability,commandable=base.commandable,
 kinetic={net={room=40,motors={M1={prior=0,cost=1},M2={prior=0,cost=1}}}}}
checkCorrection(running)
running=startBatch(base)
E.health={time=sample.time,availability={M1=false,M2=true,T1=true},commandable=base.commandable}
checkCorrection(running)
local t1=C.motorPrefix..C.motors.T1
local rawWrap=peripheral.wrap
local t1Network,t1Anchor=23,42
peripheral.wrap=function(name)
 local dev=rawWrap(name)
 if dev and name==t1 then
  dev.getNetworkId=function()return t1Network end
  dev.getSubnetworkAnchorId=function()return t1Anchor end
 end
 return dev
end
local known=E.pollHealth()
running=startBatch(known)
t1Network,t1Anchor=nil,nil
local gap=E.pollHealth()
assert(not gap.motors.T1.network and gap.topology.T1.network==23 and gap.commandable.T1)
local resumed,why=coroutine.resume(running);assert(resumed,why)
assert(success and not stale and actual[m1]==100 and actual[m2]==100,
 'T1 optional identity dropping out must not stop the mains')
running=startBatch(gap)
t1Network,t1Anchor=23,42
E.pollHealth()
resumed,why=coroutine.resume(running);assert(resumed,why)
assert(success and not stale and actual[m1]==100 and actual[m2]==100,
 'same identity returning after an unknown read is not a topology change')
t1Network,t1Anchor=nil,nil
gap=E.pollHealth()
running=startBatch(gap)
t1Network,t1Anchor=24,43
E.pollHealth()
checkCorrection(running)
peripheral.wrap=rawWrap
running=startBatch(base)
E.health={time=sample.time,availability=base.availability,commandable=base.commandable,stressCaps={main=200}}
local resumed,why=coroutine.resume(running);assert(resumed,why)
assert(success and not stale and actual[m1]==100 and actual[m2]==100,'harmless feasible new health sample should not reset propulsion')
peripheral.wrap=originalWrap
print('PASS: actuator hard limits, stale leases, yielding-write correction and motor reconnect')
-- Burner minimum is not a tolerance for any rotation controller.
local burnerName='ship_hot_air_burner_6'
peripheral.wrap=originalWrap
local result=G.burner(burnerName,0)
assert(result.ok and result.target==5 and actual[burnerName]==5)
local direct=peripheral.call
local mismatchReads=0
peripheral.call=function(name,method,target)
 if name==m1 and method=='getTargetSpeed' then
  mismatchReads=mismatchReads+1
  if mismatchReads==1 then return 5 end
 end
 return direct(name,method,target)
end
local before=attempts
local stop=G.stopMotor('M1')
assert(stop.ok and stop.verified and stop.readback==0 and stop.stopRetried and attempts==before+2)
misreported[m1]=5
stop=G.stopMotor('M1')
assert(not stop.ok and not stop.verified and stop.readback==5 and stop.stopRetried)
misreported[m1]=nil
local live=true
peripheral.call=function(name,method,target)
 if name==m1 and method=='getTargetSpeed' then live=false;return 5 end
 return direct(name,method,target)
end
before=attempts
stop=G.stopMotor('M1',function()return live end)
assert(stop.stale and not stop.verified and attempts==before+1,'never retry a superseded motor stop')
