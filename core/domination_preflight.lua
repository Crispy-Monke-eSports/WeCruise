-- READ ONLY. Run on a parked and restrained ship before starting Core.
local C=require('domination_config');local Z=require('domination_balloons')
local function safe(f,...)
 if type(f)~='function' then return '<unsupported>' end
 local ok,v=pcall(f,...);if not ok then return '<error: '..tostring(v)..'>' end
 if v==nil then return '<nil>' end
 if type(v)=='table' then local good,t=pcall(textutils.serialize,v,{compact=true});return good and t or tostring(v) end
 return tostring(v)
end
local out={}
local function log(s) out[#out+1]=s;print(s) end
log('LZ01 v1.4.0 preflight - READ ONLY')
for _,n in ipairs({'M1','M2','T1','S1','S2','S3','S4'}) do
 local id=C.motorPrefix..C.motors[n];local d=peripheral.wrap(id)
 log(n..' '..id..' liftSign='..tostring(C.liftSign[n] or '-'))
 if not d then log('  MISSING') else
  for _,k in ipairs({'getTargetSpeed','getSpeed','hasSource','isOverstressed','getNetworkId','getSubnetworkAnchorId','getSelfId'}) do log('  '..k..' '..safe(d[k])) end
 end
end
local count=0
for _,n in ipairs(peripheral.getNames()) do
 if n:match(C.burnerPrefix) then
  count=count+1;local d=peripheral.wrap(n) or {};log(n.." zone="..tostring(Z.lookup[n] or "UNMAPPED"))
  for _,k in ipairs({'getTargetAmount','getSignalStrength','isActive','hasBalloon','getGasOutput','getBalloonCapacity','getBalloonFilledVolume','getBalloonTargetVolume','getBalloonLift','getBalloonVolumeChange','getBalloonHeight'}) do log('  '..k..' '..safe(d[k])) end
 elseif n:match('propeller_bearing') or n:match('radar') then
  local d=peripheral.wrap(n) or {};log(n..' speed='..safe(d.getRotationSpeed)..' thrust='..safe(d.getThrust)..' anchor='..safe(d.getSubnetworkAnchorId)..' radar='..safe(d.getRange))
 end
end
log('Burners '..count..'/'..C.burnerCount)
if sublevel then
 for _,k in ipairs({'getLogicalPose','getMass','getCenterOfMass','getInertiaTensor','getLinearVelocity','getAngularVelocity'}) do log(k..' '..safe(sublevel[k])) end
 local ok,p=pcall(sublevel.getLogicalPose);if ok and aero then log('pressure '..safe(aero.getAirPressure,p.position)) end
end
fs.makeDir('/data')
local f=fs.open('/data/domination_preflight.txt','w');if f then for _,line in ipairs(out) do f.writeLine(line) end;f.close() end
print('Report: /data/domination_preflight.txt. No actuators were written.')
