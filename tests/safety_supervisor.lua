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
local valid,reason=S.valid(d,pose,4,1.2,{blockDrive=true});assert(not valid and reason=='HARDWARE_AUTHORITY')
ctx.bootResume=true;ctx.movementAuthorized=false
g,d=s:evaluate(pose,intent,ctx,1.1)
assert(d.mode=='RECOVERY' and not d.permissions.translate and not d.permissions.rotate and d.permissions.brake and g.recoveryHold and g.brakeOnly and g.emergencyBrake and g.rotationBlocked and g.descentLimit==0)
assert(not g.travel and not g.testActuation and g.x==pose.x and g.z==pose.z)
-- Recovery uses an independent, live gas goal without reviving an old
-- navigation intent. Its lease expires on invalid pose, HOLD or resume.
ctx.recovery={y=105};pose.hasPoseInterval=true;pose.vyWorld=-2;pose.vzWorld=4;pose.vxWorld=0;pose.speed=4;pose.yawRate=1
pose.pitch=0;pose.roll=0;pose.pitchRate=0;pose.rollRate=0;pose.rate=1;pose.dt=.1
g,d=s:evaluate(pose,intent,ctx,1.1)
assert(g.y==105 and g.climbLimit>0 and g.descentLimit==0 and d.permissions.brake)
local F=require('domination_control')
local out,diag=F.step(F.new(),pose,g,{})
assert(diag.emergencyBrake and diag.appliedMain*C.forwardSign<0 and out.M1~=out.M2,'recovery actively counterbrakes velocity and yaw')
local rg=S.gasGoal(pose,nil,ctx,1.1)
assert(rg and rg.recoveryHold and S.gasValid(pose,nil,nil,rg,ctx,1.1,true))
assert(not S.gasValid(pose,nil,nil,rg,ctx,1.1,false),'no stale deflation while sinking')
ctx.holdPending=true
g,d=s:evaluate(pose,intent,ctx,1.1)
assert(not g.recoveryHold and not d.permissions.translate and not S.gasGoal(pose,nil,ctx,1.1))
ctx.holdPending=false;ctx.faultLatched=true
g,d=s:evaluate(pose,intent,ctx,1.1)
assert(g.noTranslate and g.recoveryHold and g.recoveryFillOnly and not d.permissions.translate and not d.permissions.rotate)
local faultGas=S.gasGoal(pose,nil,ctx,1.1)
assert(faultGas and S.gasValid(pose,nil,nil,faultGas,ctx,1.1,true) and not S.gasValid(pose,nil,nil,faultGas,ctx,1.1,false))
assert(not S.valid(d,pose,ctx.generation+1,1.1,{}),'a fault stabilization lease never survives a generation change')
ctx.faultLatched=false;pose.hasPoseInterval=false
g,d=s:evaluate(pose,intent,ctx,1.1)
assert(g.noTranslate and not g.recoveryHold and not S.gasGoal(pose,nil,ctx,1.1),'first sample cannot brake on unknown velocity')
pose.hasPoseInterval=true;pose.vyWorld=0;pose.speed=0;pose.vzWorld=0;pose.yawRate=0;pose.rate=0
ctx.recovery=nil
assert(S.gasGoal(pose,nil,ctx,1.1),'boot revalidation can still control gas')
ctx.bootResume=false;ctx.movementAuthorized=true
intent.goal.arrivalAligned=true;intent.goal.arrivalX=10;intent.goal.arrivalZ=0
g,d=s:evaluate(pose,intent,ctx,1.1);assert(d.arrivalLost and not g.arrivalAligned and g.descentLimit==0)
assert(not S.gasGoal(pose,intent,ctx,1.1))
intent.goal.arrivalAligned=nil;intent.goal.arrivalX=nil;intent.goal.y=90
g=S.gasGoal(pose,intent,ctx,1.1);assert(g)
assert(S.gasValid(pose,intent,intent,g,ctx,1.2) and not S.gasValid(pose,intent,intent,g,ctx,1.51))
local renewed={generation=4,validUntil=1.8,goal=intent.goal}
assert(S.gasValid(pose,intent,renewed,g,ctx,1.51),'fresh equivalent intent may renew a bounded ordinary gas batch')
local newer={generation=4,validUntil=1.6,goal={x=10,y=100,z=0,heading=0}}
assert(not S.gasValid(pose,intent,newer,g,ctx,1.2))
-- A new descent target must still fence writes on an actual new lower bound.
-- A nominal planner revision alone does not revoke a safe batch.
local old={generation=4,validUntil=1.6,goal={x=0,z=0,y=90,heading=0}}
local current={generation=4,validUntil=1.7,goal={x=0,z=0,y=90,heading=0}}
assert(S.gasValid(pose,old,current,S.gasGoal(pose,old,ctx,1.2),ctx,1.2))
current.goal.y=90.066;assert(S.gasValid(pose,old,current,S.gasGoal(pose,old,ctx,1.2),ctx,1.2,false),'small nominal transit rise must not cancel vent batch')
current.goal.y=91;assert(not S.gasValid(pose,old,current,S.gasGoal(pose,old,ctx,1.2),ctx,1.2,false),'material transit rise still fences vent')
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
H.scan(pose,70);pose.radarRevision=101
local climb={generation=4,validUntil=1.6,goal={x=0,z=0,y=120,heading=0}}
local sink={generation=4,validUntil=1.7,goal={x=0,z=0,y=90,heading=0}}
assert(not S.gasValid(pose,climb,sink,S.gasGoal(pose,climb,ctx,1.2),ctx,1.2,true))
pose.vyWorld=-.2
assert(not S.gasValid(pose,climb,sink,S.gasGoal(pose,climb,ctx,1.2),ctx,1.2,true),'normal commanded sinking is not an emergency refill exception')
pose.vyWorld=0
ctx.recovery={y=120};pose.radar.groups.up.distance=0
local roof=S.gasGoal(pose,nil,ctx,1.2)
assert(roof and roof.radarClimbBlocked and not S.gasValid(pose,nil,nil,roof,ctx,1.2,true))
ctx.recovery=nil
pose.y=185;pose.time=2;H.refresh(pose);pose.radarRevision=102
local straight={generation=4,validUntil=2.7,goal={x=0,z=500,y=185,heading=0,travel=true,fullCruise=true}}
local _,axisDecision=s:evaluate(pose,straight,ctx,2)
assert(axisDecision.goal.axisLimits)
pose.radar.groups.fore.distance=200;pose.radarRevision=103
assert(S.valid(axisDecision,pose,4,2.1,{},{M1=-20,M2=-20,T1=0}),'small distant cap changes do not abort safe thrust')
pose.radar.groups.port.distance=5;pose.radarRevision=104
assert(S.valid(axisDecision,pose,4,2.1,{},{M1=-20,M2=-20,T1=0}),'unused side cap cannot revoke pure forward thrust')
assert(not S.valid(axisDecision,pose,4,2.1,{},{M1=-20,M2=-20,T1=-20}),'tightened side cap still revokes a sideward command')
pose.radar.groups.port.ready=false;pose.radarRevision=105
assert(not S.valid(axisDecision,pose,4,2.1,{},{M1=-20,M2=-20,T1=0}),'missing geometry still revokes the batch')
-- Loss of the new resource interval must revoke ordinary movement, not
-- remove the independent braking/stabilization permission.
H.scan(pose,70);pose.radarRevision=106;ctx.health={capabilityAvailable=true}
local _,qualified=s:evaluate(pose,straight,ctx,2)
assert(qualified.permissions.translate)
ctx.health={capabilityAvailable=false}
assert(not S.valid(qualified,pose,4,2.1,ctx.health))
local stopped,restricted=s:evaluate(pose,straight,ctx,2)
assert(stopped.brakeOnly and stopped.rotationBlocked and not restricted.permissions.translate and restricted.permissions.stabilize and restricted.permissions.brake)
local gasHold=S.gasGoal(pose,straight,ctx,2)
assert(gasHold and gasHold.motionConstraint=='CAPABILITY_INTERVAL' and gasHold.descentLimit==0)
assert(not S.gasValid(pose,straight,straight,gasHold,ctx,2,false),'resource hold cannot deflate on the old trajectory')
pose.poseValid=false;g,d=s:evaluate(pose,intent,ctx,1.1);assert(not g and d.stopDrive and not d.permissions.stabilize)
print('PASS: Safety Supervisor decisions, authority, freshness, gas lease and arrival revocation')
