package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local G=require('domination_geometry');local E=require('domination_environment')
local D=require('domination_radar_driver');local R=require('domination_radar')
local s={x=0,y=120,z=0,time=1,tilt=0,q={w=1,x=0,y=0,z=0},pivot={20481039.5,119,20485128.5},unitScale=true}
local readings={};local count=0
for name,p in pairs(G.layout)do
 count=count+1
 readings[name]={kind=name:match('^down') and 'terrain' or 'NO RETURN',raw=name:match('^down') and 20+p[2]-.01 or 256,range=256}
end
-- Pure projection cannot perform hardware I/O.
peripheral={getType=function()error('unexpected hardware access')end}
local scan=E.project(s,readings);assert(scan.ready and count==19 and math.abs(scan.clearance-20)<.001)
assert(not readings.down_0.hit and scan.readings.down_0.ray.worldDirection[2]==-1)
assert(scan.readings.aft_0.ray.worldDirection[3]==-1)
assert(math.abs(R.centerClearance({radar=scan,time=1,x=s.x,y=s.y,z=s.z,pivot=s.pivot,q=s.q,unitScale=true})-20)<.001)
readings.down_3=nil;scan=E.project(s,readings);assert(not scan.ready and scan.readings.down_3.kind=='UNKNOWN')
local calls=0
peripheral={getType=function()return 'radar'end,wrap=function()return {getContact=function()calls=calls+1;return nil end,getRange=function()calls=calls+1;return 256 end}end}
local row=D.read('down_0');assert(row.kind=='NO RETURN' and row.range==256 and row.rawDistance==nil and calls==2)
print('PASS: independent geometry, radar driver, pure projection and unknown returns')
