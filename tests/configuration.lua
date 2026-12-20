-- Compare every baseline configuration key and check extracted physical mappings.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local function compare(old,new,path)
 if type(old)=='table'then
  check(type(new)=='table',path..' table preserved')
  for k,v in pairs(old)do
   -- These two historical fields selected/configured the deleted single-radar model.
   local changed={cruiseY=180,dynamicCruiseRolling=false,brakeAccel=.45,alignRate=5,alignYawMax=192,localManeuverRPM=48,sideMax=256,mainSlew=36,recoveryRamp=12,climbMax=1.8,cruiseSpeedMargin=.25,cruiseSpeedIntegral=12,cruiseSpeedBiasMax=256,buildId='flight-v2-20261211'}
   if path=='baseline' and changed[k]~=nil then check(new[k]==changed[k],k..' calibrated after recorded flight')
   elseif path=='baseline' and k=='recorderSegmentLimit' then check(new[k]==32,'detail retention increased for full-flight diagnosis')
   elseif path=='baseline' and k=='recorderCriticalQueue' then check(new[k]==256,'critical recorder queue intentionally increased')
   elseif path=='baseline' and (k=='fixedRadarLayout' or k=='arrivalDwell' or k=='localManeuverCone' or k=='rotorLiftRadius' or k=='rotorMainRadius' or k=='rotorSideRadius' or k=='rotorAxialMargin') then check(new[k]==nil,k..' removed')
   else compare(v,new[k],path..'.'..tostring(k)) end
  end
 else check(old==new,path..' unchanged')end
end
if arg and arg[1] then compare(assert(loadfile(arg[1]))(),C,'baseline') end
local R=require('domination_radar');local Z=require('domination_balloons')
local sensors,motors,burners,volume=0,0,0,0;local ids={}
for _,p in pairs(R.layout)do sensors=sensors+1;check(#p==3,'radar mount XYZ')end
for n,id in pairs(C.motors)do motors=motors+1;check(not ids[id],'unique motor '..n);ids[id]=true end
for _,zone in ipairs(Z.order)do
 local z=Z.zones[zone];volume=volume+z.capacity
 for _,name in ipairs(z.names)do burners=burners+1;check(Z.lookup[name]==zone and not ids[name],'unique burner '..name);ids[name]=true end
end
check(sensors==19 and motors==7 and burners==42,'exact mapped hardware counts')
check(volume==13500 and volume==Z.capacity,'calibrated chamber capacity')
check(C.recorderFlushInterval>0 and C.recorderBatchSize>0 and C.recorderStorageReserve>0,'explicit recorder policy')
print('PASS: '..count..' configuration and calibration assertions')
