-- Read-only HAL contract: partial observations remain visible, unknown does
-- not become zero, and no policy callback can obtain a peripheral handle.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack
local C=require('domination_config');local H=require('domination_hardware')
local devices,calls={},{}
parallel={waitForAll=function(...)for _,job in ipairs({...})do job() end end}
peripheral={wrap=function(n)return devices[n]end,getNames=function()local t={};for n in pairs(devices)do t[#t+1]=n end;return t end}
local function read(k,v)return function()calls[#calls+1]=k;return v end end
local function noWrite()error('HAL must never write')end
devices[C.motorPrefix..C.motors.M1]={getTargetSpeed=read('target',256),getSpeed=function()error('network read failed')end,
 isOverstressed=read('overstress',false),hasSource=read('source',true),getNetworkId=read('network',11),
 setTargetSpeed=noWrite}
local m={};H.motor('M1',m)
assert(m.target==256 and m.speed==nil and m.overstress==false and m.hasSource and m.network==11 and m.anchor==nil)
assert(not pcall(H.motor,'M2',{}),'missing motor remains a read error')
local n='ship_propeller_bearing_0';devices[n]={getRotationSpeed=read('rotation',2),getThrust=read('thrust',3)}
local b=H.bearingRows();assert(b[n].rotation==2 and b[n].thrust==3 and b[n].anchor==nil)
local burner
for k in pairs(require('domination_balloons').lookup)do burner=k;break end
assert(burner)
devices[burner]={getTargetAmount=read('gasTarget',500),getBalloonFilledVolume=read('volume',150),isActive=read('active',true),setTargetAmount=noWrite}
local row={};local seen=false
H.burner(burner,row,function(v) assert(v==500 and calls[#calls]=='gasTarget' and row.volume==nil);seen=true end)
assert(seen and row.volume==150 and row.active==true and row.capacity==nil)
assert(#H.burnerNames()==1 and H.burnerNames()[1]==burner)
local aborted={};assert(not pcall(H.burner,burner,aborted,function()error('invalid target')end))
assert(aborted.target==500 and aborted.volume==nil,'target validation precedes slow reads')
print('PASS: read-only motor, bearing and burner HAL, optional unknowns and readback ordering')
-- A flaky read gets one extra attempt, before any slow optional values.
local count=0
devices[burner].getTargetAmount=function()
 count=count+1
 if count==1 then error('transient read failure') end
 return C.gasMinTarget
end
row={};H.burner(burner,row,function(v) assert(v==C.gasMinTarget) end)
assert(count==2 and row.targetRetried and row.target==C.gasMinTarget)
count=0
devices[burner].getTargetAmount=function()
 count=count+1;return count==1 and 5 or 30
end
row={};H.burner(burner,row,function(v) assert(v==30) end,function(v)return v==30 end)
assert(count==2 and row.targetRetried and row.target==30)
count=0
devices[burner].getTargetAmount=function() count=count+1;error('persistent read failure') end
assert(not pcall(H.burner,burner,{}) and count==2)
