-- B09/B10: compact local radar context is never collision authorization.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local E=require('domination_environment');local Est=require('domination_estimator');local G=require('domination_guidance')
local R=require('domination_radar');local Path=require('domination_approach_path')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=185,time=1,heading=0,poseValid=true})
H.scan(s,70)
local function contact(name,kind,d)
 local rows={};for n,r in pairs(s.radar.readings)do rows[n]={raw=r.raw,kind=r.kind,range=r.range}end
 rows[name]={raw=d,kind=kind,range=256};return R.project(s,rows)
end
local est=Est.new()
local function publish(scan,gen)
 local p=est:publishPose(s,s.time,s.time)
 assert(est:publishRadar(scan,p,gen,gen,s.time,s.time))
 return est:view()
end
local first=publish(contact('fore_0','terrain',90),1)
assert(#first.radar.localMemory.contacts>0 and #first.radar.localMemory.rays>0)
s.time=1.5;s.physics.time=s.time;H.refresh(s)
local later=publish(contact('port_0','terrain',55),1)
local fore,port=false,false
for _,h in ipairs(later.radar.localMemory.contacts)do
 if h.beam=='fore_0' then fore=true end;if h.beam=='port_0' then port=true end
end
assert(fore and port,'retain distinct observed contacts as rays change')
local plan=assert(Path.plan(s,{x=0,z=250,heading=0},32))
assert(G.approachTerrainFloor(later,plan,100)>100,'known terrain can raise planned height')
later.radar.groups.port.ready=false
assert(R.protect(later,{x=0,z=250,y=185,heading=0,travel=true}).radarHold,'memory cannot authorize missing live radar')
s.time=2;s.physics.time=s.time;H.refresh(s)
local ship=publish(contact('fore_0','ship',60),1)
for _,h in ipairs(E.terrainMemory(ship))do assert(h.kind=='terrain')end
for i=1,60 do s.time=s.time+.2;s.x=i*12;s.physics.time=s.time;H.refresh(s)
 local p=publish(s.radar,1);assert(#p.radar.localMemory.contacts<=48 and #p.radar.localMemory.rays<=32)
end
local fresh=publish(s.radar,2)
assert(fresh.radar.localMemory.generation==2)
for _,h in ipairs(fresh.radar.localMemory.contacts)do assert(h.time==s.time,'generation change clears old memory')end
assert(first.radar.localMemory.generation==1,'prior revision remains immutable')
est:invalidatePose('lost',s.time+.1);s.time=s.time+10;s.physics.time=s.time;H.refresh(s)
local restarted=publish(s.radar,2)
for _,h in ipairs(restarted.radar.localMemory.contacts)do assert(h.time==s.time)end
print('PASS: bounded terrain memory, changing rays, expiration, generation and live guard')
