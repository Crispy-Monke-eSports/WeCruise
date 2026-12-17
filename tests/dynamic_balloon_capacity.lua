-- Balloons grow or shrink when the ship is rebuilt. The gas model must adopt
-- the live getBalloonCapacity() of each chamber instead of faulting on the
-- surveyed numbers, and every allocation must respect the new sizes.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local A=require('domination_math');local C=require('domination_config')
local Z=require('domination_balloons')
local E=require('domination_engine')
local S=require('domination_safety')
local F=dofile('tests/fixtures/fixed_flight.lua')
local n=0
local function check(ok,msg) n=n+1;assert(ok,msg) end
local function near(a,b,t) return math.abs(a-b)<=(t or 1e-6) end
local function sum(t) local s=0;for _,k in ipairs(Z.order) do s=s+t[k] end;return s end

local pose=F.pose({x=0,y=120,z=0,time=1,poseValid=true,hasPoseInterval=true,pitchRate=0,rollRate=0,dt=.1})
F.scan(pose,70)
os.clock=function()return pose.time end
parallel={waitForAll=function(...)for _,job in ipairs({...})do job()end end}

local survey={};for _,k in ipairs(Z.order) do survey[k]=Z.zones[k].capacity end
local cap={};for k,v in pairs(survey) do cap[k]=v end
local override={}
local values,names,devices={},{},{}
local function groupSum(key) local t=0;for _,name in ipairs(Z.zones[key].names) do t=t+values[name] end;return math.min(t,cap[key]) end
local start=Z.allocateIndependent(9000,0,0)
for _,zone in ipairs(Z.order) do
 local key=zone
 for name,v in pairs(Z.targets(key,start[key])) do
  local id=name;names[#names+1]=id;values[id]=v
  devices[id]={getTargetAmount=function()return values[id]end,
   setTargetAmount=function(t) assert(t>=0 and t<=C.gasMax and t==math.floor(t));values[id]=t end,
   getBalloonCapacity=function()return override[id] or cap[key] end,
   isActive=function()return true end,hasBalloon=function()return true end,getSignalStrength=function()return 15 end,
   getBalloonFilledVolume=function()return groupSum(key)end,getBalloonTargetVolume=function()return groupSum(key)end,
   getBalloonLift=function()return groupSum(key)*1.5 end}
 end
end
table.sort(names)
peripheral={getNames=function()return names end,wrap=function(id)return devices[id]end}
local function poll(full)
 pose.time=pose.time+(full and 11 or .75);F.scan(pose,70)
 return E.setGas(nil,pose)
end

-- 1. Unchanged ship: survey and measurement agree.
local gas=poll(true)
check(gas.ready and not gas.fault and gas.fullChamberPoll,'surveyed ship polls cleanly')
check(Z.capacity==C.burnerCapacity,'measured capacity equals survey')

-- 2. Rebuild: FORE grew, MID chambers shrank unevenly, AFT shrank.
cap={FORE=5900,MID_A=1200,MID_B=1350,AFT=4800}
gas=poll(true)
check(not gas.fault and gas.ready,'rebuilt balloons are not a fault')
for _,k in ipairs(Z.order) do
 check(Z.zones[k].capacity==cap[k] and gas.zones[k].capacity==cap[k],'zone adopts measured capacity '..k)
end
check(Z.capacity==5900+1200+1350+4800 and gas.capacity==Z.capacity,'total capacity follows rebuild')

-- 3. A balloon larger than its burners can command is limited to n*gasMax.
cap.FORE=7000
gas=poll(true)
check(not gas.fault and Z.zones.FORE.capacity==#Z.zones.FORE.names*C.gasMax,'capacity limited by burner authority')
cap.FORE=5900;gas=poll(true);check(Z.zones.FORE.capacity==5900,'back to buildable capacity')

-- 4. Allocations stay inside each live chamber and preserve the collective.
for _,total in ipairs({0,1,500,3000,6000,9000,Z.capacity-50,Z.capacity,Z.capacity+500}) do
 for _,trim in ipairs({-900,-300,0,120,850}) do
  for _,reserve in ipairs({0,200}) do
   local v,b,cut=Z.allocateIndependent(total,trim,reserve)
   local legacy,lb,lcut=Z.allocate(total,trim,reserve)
   local clamped=A.clamp(total,0,Z.capacity)
   check(near(sum(v)+cut,clamped,1e-6),'independent allocation preserves collective '..total)
   -- Legacy mode forces equal MID volumes; with unequal MID chambers it can
   -- reach at most the smaller one, so it may fall short only by that gap.
   local gap=math.abs(Z.zones.MID_A.capacity-Z.zones.MID_B.capacity)
   check(sum(legacy)+lcut<=clamped+1e-6 and sum(legacy)+lcut>=clamped-gap-1e-6,'legacy allocation preserves collective '..total)
   for _,k in ipairs(Z.order) do
    check(v[k]>=-1e-6 and v[k]<=Z.zones[k].capacity+1e-6,'independent bounds '..k..' '..total..' '..trim)
    check(legacy[k]>=-1e-6 and legacy[k]<=Z.zones[k].capacity+1e-6,'legacy bounds '..k..' '..total..' '..trim)
   end
   check(math.abs(b)<=C.gasPitchMax+1e-6 and math.abs(lb)<=C.gasPitchMax+1e-6,'trim limit')
  end
 end
end
for _,k in ipairs(Z.order) do
 local t=Z.targets(k,Z.zones[k].capacity);local s=0;for _,x in pairs(t) do s=s+x end
 check(s==Z.zones[k].capacity,'full chamber target matches live capacity '..k)
end

-- 5. Full-balloon departure fills to the rebuilt total, not the survey.
local filled,plan=Z.plan({},pose,{y=200,balloonFill=true},nil,nil,.75)
local s=0;for _,x in pairs(filled) do s=s+x end
check(plan.fullBalloon and plan.total==Z.capacity and s==Z.capacity,'full fill uses rebuilt capacity')

-- 6. Regulated plan through the real engine stays within the rebuilt chambers.
local ctx={generation=1,health={},movementAuthorized=true,activeRoute=true}
local live={generation=1,validUntil=pose.time+1e6,goal={x=0,y=130,z=0,heading=0}}
for i=1,20 do
 pose.time=pose.time+.75;F.scan(pose,70);live.validUntil=pose.time+10
 local g=S.gasGoal(pose,live,ctx,pose.time)
 gas=E.setGas(g,pose,function()return true end)
 check(not gas.fault,'regulated cycle after rebuild')
 for _,k in ipairs(Z.order) do
  local t=0;for _,name in ipairs(Z.zones[k].names) do t=t+values[name] end
  check(t<=Z.zones[k].capacity+#Z.zones[k].names,'burner commands respect rebuilt chamber '..k)
 end
end
check(E.gasPlan and E.gasPlan.total and E.gasPlan.total<=Z.capacity,'integrator bounded by rebuilt capacity')

-- 7. Burners of one chamber that disagree keep the last accepted size.
local odd=Z.zones.AFT.names[5];override[odd]=3000
gas=poll(true)
check(gas.degraded and not gas.ready and Z.zones.AFT.capacity==4800,'inconsistent chamber is degraded and not adopted')
override[odd]=nil;gas=poll(true);check(gas.ready,'consistent again')

-- 8. A change seen by the four-representative poll is adopted and forces a full poll next.
cap.MID_A=1500
gas=poll(false)
check(not gas.fullChamberPoll and Z.zones.MID_A.capacity==1500,'representative poll adopts new size')
gas=poll(false)
check(gas.fullChamberPoll and gas.ready and Z.zones.MID_A.capacity==1500,'next poll revalidates all burners')


-- 9. Extra burners added to a balloon are found by their shared chamber and adopted.
local function addBurner(id,key,target)
 values[id]=target;names[#names+1]=id;table.sort(names)
 devices[id]={getTargetAmount=function()return values[id]end,
  setTargetAmount=function(t) assert(t>=0 and t<=C.gasMax and t==math.floor(t));values[id]=t end,
  getBalloonCapacity=function()return cap[key] end,isActive=function()return true end,hasBalloon=function()return true end,getSignalStrength=function()return 15 end,
  getBalloonFilledVolume=function()return key=='NONE' and 1234.5 or groupSum(key)end,getBalloonTargetVolume=function()return key=='NONE' and 77 or groupSum(key)end,
  getBalloonLift=function()return 1 end}
end
local foreBefore=#Z.zones.FORE.names
addBurner('ship_hot_air_burner_fore_2','FORE',0)
gas=poll(true)
check(not gas.fault and gas.degraded,'new burner is not a fault; one cycle degraded while adopting')
check(Z.lookup.ship_hot_air_burner_fore_2=='FORE' and #Z.zones.FORE.names==foreBefore+1,'new burner adopted into its balloon')
gas=poll(true)
check(gas.ready and not gas.fault and gas.rows.ship_hot_air_burner_fore_2.zone=='FORE','adopted burner is polled as part of FORE')
live.validUntil=pose.time+10
for i=1,6 do pose.time=pose.time+.75;F.scan(pose,70);live.validUntil=pose.time+10
 gas=E.setGas(S.gasGoal(pose,live,ctx,pose.time),pose,function()return true end);check(not gas.fault,'regulated with extra burner') end
check(values.ship_hot_air_burner_fore_2>=C.gasMinTarget,'adopted burner receives commands')
local G=require('domination_actuators')
check(not G.burner('ship_not_a_burner',10).ok,'gateway still rejects non-burner peripherals')
-- A burner that matches no known balloon blocks readiness but is not a fault.
cap.NONE=999;addBurner('ship_hot_air_burner_99','NONE',0)
gas=poll(true)
check(not gas.fault and gas.degraded and not Z.lookup.ship_hot_air_burner_99,'unmatched burner is reported, not guessed')
local said=false;for _,m in ipairs(gas.issues) do said=said or m:find('ship_hot_air_burner_99',1,true)~=nil end
check(said,'unmatched burner named in issues')
print('PASS: '..n..' dynamic balloon capacity assertions')
