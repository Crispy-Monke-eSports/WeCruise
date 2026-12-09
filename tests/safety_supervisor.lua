package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local H=dofile('tests/fixtures/fixed_flight.lua')
local S=require('domination_safety');local s=S.new()
local pose={time=1,poseRevision=2,sensorRevision=3,x=0,y=100,z=0,heading=0,vyWorld=0,speed=0,yawRate=0,tilt=0,poseValid=true}
H.pose(pose);H.scan(pose,70)
local ctx={generation=4,movementAuthorized=true,activeRoute=true,health={}}
local intent={generation=4,revision=8,validUntil=1.5,goal={x=10,y=101,z=0,heading=0,travel=true,vlimit=.5}}
local g,d=s:evaluate(pose,intent,ctx,1.1)
assert(d.mode=='NORMAL' and d.permissions.translate and d.permissions.stabilize and d.permissions.brake)
assert(d.validUntil==1.5 and d.generation==4 and d.sensorRevision==3)
assert(S.valid(d,pose,4,1.2,{}) and not S.valid(d,pose,5,1.2,{}) and not S.valid(d,pose,4,1.51,{}))
assert(not S.valid(d,pose,4,1.2,{blockDrive=true}))
ctx.bootResume=true;ctx.movementAuthorized=false
g,d=s:evaluate(pose,intent,ctx,1.1);assert(d.mode=='RECOVERY' and not d.permissions.translate and g.noTranslate and g.descentLimit==0)
ctx.bootResume=false;ctx.movementAuthorized=true
intent.goal.arrivalAligned=true;intent.goal.arrivalX=10;intent.goal.arrivalZ=0
g,d=s:evaluate(pose,intent,ctx,1.1);assert(d.arrivalLost and not g.arrivalAligned and g.descentLimit==0)
assert(not S.gasGoal(pose,intent,ctx,1.1))
intent.goal.arrivalAligned=nil;intent.goal.arrivalX=nil;intent.goal.y=90
g=S.gasGoal(pose,intent,ctx,1.1);assert(g)
assert(S.gasValid(pose,intent,intent,g,ctx,1.2) and not S.gasValid(pose,intent,intent,g,ctx,1.51))
local newer={generation=4,validUntil=1.6,goal={x=10,y=100,z=0,heading=0}}
assert(not S.gasValid(pose,intent,newer,g,ctx,1.2))
-- A new descent target must still fence writes on an actual new lower bound.
-- A nominal planner revision alone does not revoke a safe batch.
local old={generation=4,validUntil=1.6,goal={x=0,z=0,y=90,heading=0}}
local current={generation=4,validUntil=1.7,goal={x=0,z=0,y=90,heading=0}}
assert(S.gasValid(pose,old,current,S.gasGoal(pose,old,ctx,1.2),ctx,1.2))
-- A physically safe arrival target remains usable when only the nominal
-- buffered target moves; a real rise in the terrain invalidates both leases.
local L=require('domination_arrival')
local target={x=0,z=0,clearance=1}
local a=L.assess(pose,target,0,pose.time)
assert(a.assessmentStatus=='SAFE')
local y=a.approvedArrivalY+C.arrivalControlMargin
local arrival={generation=4,validUntil=1.6,goal={x=0,z=0,y=y,heading=0,arrivalX=0,arrivalZ=0,arrivalHeading=0,arrivalClearance=1,arrivalRequestedY=y,arrivalAligned=true,descentLimit=.3,climbLimit=.3}}
local ag,ad=s:evaluate(pose,arrival,ctx,1.1)
assert(ag.arrivalAligned)
local newerArrival={generation=4,validUntil=1.6,goal={}}
for k,v in pairs(arrival.goal)do newerArrival.goal[k]=v end
newerArrival.goal.y=y+.1
assert(S.gasValid(pose,arrival,newerArrival,ag,ctx,1.2),'nominal rise inside existing physical margin is harmless')
H.scan(pose,71);pose.radarRevision=100
assert(not S.valid(ad,pose,4,1.2,{}) and not S.gasValid(pose,arrival,newerArrival,ag,ctx,1.2),'physical floor rise revokes leases')
pose.poseValid=false;g,d=s:evaluate(pose,intent,ctx,1.1);assert(not g and d.stopDrive and not d.permissions.stabilize)
print('PASS: Safety Supervisor decisions, authority, freshness, gas lease and arrival revocation')
