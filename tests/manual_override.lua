package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local F=require('domination_flight_manager')
local S=require('domination_safety')
local C=require('domination_config')
local Control=require('domination_control')
local H=dofile('tests/fixtures/fixed_flight.lua')
local pose=H.pose({x=0,y=185,z=0,heading=0,time=1,poseRevision=1,sensorRevision=1,poseValid=true,
 hasPoseInterval=true,dt=.05,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vxWorld=0,vzWorld=0,vyWorld=0,speed=0})
H.scan(pose,70)
pose.radar.groups.fore.distance=0
pose.radar.groups.aft.distance=0
local f=F.new()
assert(f:plan({x=0,z=5000,clearance=1},pose,'route'))
assert(f:clearance({planId='route',planRevision=1},pose))
local route=f:view().dest
local originalGeneration=f.generation
local safety=S.new()
local decision
for _,direction in ipairs({'forward','reverse'}) do
 assert(f:startManual(direction,pose))
 assert(f:contract().movementAuthorized and f.generation>originalGeneration)
 assert(f:view().flightId=='route' and f:view().dest.z==route.z)
 assert(f:step(pose,nil,nil,1)==nil,'autonomous navigation paused')
 assert(not f:plan({x=1,z=2,clearance=1},pose,'other'))
 assert(not f:publishIntent({x=0,y=200,z=5000},f.generation,1,1))
 local intent=f:intent(1)
 local ctx={generation=f.generation,movementAuthorized=true,activeRoute=true,manualOverride=direction,health={capabilityAvailable=true}}
 local g,d=safety:evaluate(pose,intent,ctx,1)
 decision=d
 assert(d.mode=='MANUAL_OVERRIDE' and d.permissions.translate and g.manualOverride==direction)
 local out,diag=Control.step(Control.new(),pose,g,ctx.health)
 local target=C.mainMax*C.forwardSign*(direction=='forward' and 1 or -1)
 assert(out.M1==target and out.M2==target and out.T1==0,('expected %d, got %d,%d'):format(target,out.M1,out.M2))
 assert(diag.manualOverride==direction)
 local limited=Control.step(Control.new(),pose,g,{capabilityAvailable=true,stressCaps={main=100}})
 assert(math.abs(limited.M1)<=100 and math.abs(limited.M2)<=100,'hardware stress limit remains authoritative')
 pose.radarRevision=(pose.radarRevision or 0)+1
 assert(S.valid(d,pose,f.generation,1,ctx.health,out),'horizontal radar revision cannot revoke manual thrust')
 assert(not S.valid(d,pose,f.generation,1,{blockDrive=true},out))
 local blocked={capabilityAvailable=true,blockDrive=true}
 local _,d2=safety:evaluate(pose,intent,{generation=f.generation,movementAuthorized=true,activeRoute=true,manualOverride=direction,health=blocked},1)
 assert(not d2.permissions.translate and not d2.goal.manualOverride)
end
pose.x=12;pose.z=-20
assert(f:stopManual(pose))
assert(not f.manualOverride and f:view().flightId=='route' and f:view().dest.z==route.z and f:view().planRevision==1)
assert(f:contract().movementAuthorized and not f:intent(1),'resume must produce fresh navigation intent')
assert(not S.valid(decision,pose,f.generation,1,{}),'old manual motor lease revoked')
assert(f:startManual('forward',pose))
assert(not F.new(f:snapshot()).manualOverride,'manual override is never checkpointed')
f:requestHold()
assert(not f.manualOverride and not f:contract().movementAuthorized and not f:intent(1))
f:hold(pose,'HOLD',false)
assert(not f:view().dest)
assert(f:startManual('reverse',pose))
f:beginRecovery()
assert(not f.manualOverride and not f:intent(1))
assert(not f:startManual('invalid',pose))
print('PASS: manual full forward/reverse, obstruction, mission suspension and resume, health, HOLD, recovery and restart fencing')
