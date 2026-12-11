package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local Z=require('domination_balloons')
local E=require('domination_engine')
local S=require('domination_safety')
local F=dofile('tests/fixtures/fixed_flight.lua')
local pose=F.pose({x=0,y=120,z=0,time=1,poseValid=true,hasPoseInterval=true,pitchRate=0,rollRate=0,dt=.1})
F.scan(pose,70)
os.clock=function()return pose.time end
parallel={waitForAll=function(...)for _,job in ipairs({...})do job()end end}
local values,names,devices,writes={},{},{},{}
local paused=false
local byZone=Z.allocateIndependent(10000,0,0)
for _,zone in ipairs(Z.order) do
 local key=zone
 for n,v in pairs(Z.targets(key,byZone[key])) do
  local id=n;names[#names+1]=id;values[id]=v
  devices[id]={getTargetAmount=function()return values[id]end,
   setTargetAmount=function(target)
    if paused then paused=false;coroutine.yield(id,target) end
    writes[#writes+1]={id=id,target=target};values[id]=target
   end,
   getBalloonCapacity=function()return Z.zones[key].capacity end,
   isActive=function()return true end,hasBalloon=function()return true end,getSignalStrength=function()return 15 end,
   getBalloonFilledVolume=function()return byZone[key]end,getBalloonTargetVolume=function()return byZone[key]end}
 end
end
peripheral={getNames=function()return names end,wrap=function(id)return devices[id]end}
local ctx={generation=1,health={},movementAuthorized=true,activeRoute=true}
local function intent(y)
 return {generation=ctx.generation,validUntil=pose.time+10,goal={x=0,y=y,z=0,heading=0}}
end
local live=intent(110)
local function cycle(reconcile)
 local g=S.gasGoal(pose,live,ctx,pose.time)
 local old,gen=live,ctx.generation
 return E.setGas(g,pose,function(increasing,correcting)
  return gen==ctx.generation and S.gasValid(pose,old,live,g,ctx,pose.time,increasing,correcting)
 end,nil,reconcile)
end
local before={trim=0};E.gasPlan=before
paused=true
local co=coroutine.create(cycle)
local ok,id,target=coroutine.resume(co)
assert(ok and coroutine.status(co)=='suspended',id)
local previous=values[id]
assert(target<previous,'scenario must begin with a vent commanded before yield')
ctx.generation=2
live=intent(130)
ok,id=coroutine.resume(co)
assert(ok and coroutine.status(co)=='dead',id)
local first=id
local vent=assert(first.staleVent,'late vent must be reported for a new read and decision')
id=writes[1].id
local row=first.rows[id]
assert(#writes==1 and row.writeStale and not row.expected and values[id]==target)
assert(E.gasPlan==before,'superseded command did not commit the outer loop plan')
assert(vent.rows[id].target==target and vent.rows[id].previous==previous)
-- Even a recently authorized fill cannot reconcile with a fresh roof hazard
-- or with a pending/confirmed HOLD. A read of the stale target is still safe.
ctx.holdPending=true
cycle(vent)
assert(#writes==1)
ctx.holdPending=false;ctx.movementAuthorized=false
local denied=cycle(vent)
assert(not denied.fault and #writes==1,'a stabilized HOLD cannot restore obsolete buoyancy')
ctx.movementAuthorized=true
pose.radar.groups.up.distance=0
denied=cycle(vent)
assert(not denied.fault and #writes==1,'ceiling clearance is required for corrective fill')
F.scan(pose,70)
-- If readback is not the obsolete target, don't overwrite unknown state.
values[id]=previous
cycle(vent)
assert(#writes==1)
values[id]=target
-- A burner-system fault blocks even an otherwise permissible correction.
local targetGetter=devices[id].getBalloonCapacity
devices[id].getBalloonCapacity=function()return 0 end
assert(cycle(vent).fault and #writes==1)
devices[id].getBalloonCapacity=targetGetter
ctx.testStage='FULL_LIFT'
live.goal.testStage=ctx.testStage
assert(S.gasGoal(pose,live,ctx,pose.time).testActuation)
assert(not cycle(vent).fault and #writes==1,'reconciliation never executes a test override')
ctx.testStage=nil;live.goal.testStage=nil
local corrected=cycle(vent)
assert(not corrected.fault and #writes==2,'the fresh fill must address only the burner that vented')
assert(writes[2].id==id and writes[2].target>target and writes[2].target<=previous)
assert(corrected.rows[id].target==target and corrected.rows[id].expected==writes[2].target)
assert(E.gasPlan==before,'correction does not advance the global gas integrator')
-- Rejection before entering a yielding gateway call is also incomplete.
local writesBefore=#writes
local deniedBefore=E.setGas(S.gasGoal(pose,live,ctx,pose.time),pose,function(increasing)
 return increasing==nil
end)
assert(not deniedBefore.fault and #writes==writesBefore and E.gasPlan==before,'pre-write revocation cannot commit outer integrator')
local rejected=0;for _,r in pairs(deniedBefore.rows) do if r.writeRejected then rejected=rejected+1 end end
assert(rejected>0,'fixture exercises pre-write rejection')
-- Full survey pass and the ordinary four-representative poll retain per-burner targets.
local calls=0
for _,dev in pairs(devices) do local f=dev.getBalloonCapacity;dev.getBalloonCapacity=function() calls=calls+1;return f() end end
pose.time=pose.time+11;F.scan(pose,70)
local firstPoll=E.setGas(nil,pose);assert(firstPoll.fullChamberPoll and calls==42 and firstPoll.ready)
calls=0;pose.time=pose.time+.75
local fastPoll=E.setGas(nil,pose);assert(not fastPoll.fullChamberPoll and calls==4 and fastPoll.ready)
for _,row in pairs(fastPoll.rows) do assert(row.capacity and row.target and row.sharedStarted) end
assert(fastPoll.measuredAt<=fastPoll.publishedAt)
print('PASS: late vent readback, HOLD/roof fencing and one authorized corrective fill')
