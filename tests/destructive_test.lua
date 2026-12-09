package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local T=require('domination_test_flight');local S=require('domination_safety');local F=require('domination_control');local Z=require('domination_balloons')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=433,y=185,z=63,time=1,dt=.05,heading=0,tilt=40,pitch=40,roll=0,pitchRate=10,rollRate=0,yawRate=10,rate=10,speed=0,vyWorld=-1,vxWorld=0,vzWorld=0,pressure=1,poseRevision=1,radarRevision=1}
H.pose(s);H.scan(s,60)
local goal={x=s.x,y=s.y,z=s.z,heading=0,testStage='TOTAL_LOSS',testActuation='TOTAL_LOSS',brakeOnly=true}
local i={generation=1,validUntil=2,goal=goal}
local ctx={generation=1,movementAuthorized=true,activeRoute=true,testStage='TOTAL_LOSS',health={}}
local sup=S.new()
local g,d=sup:evaluate(s,i,ctx,1.1);assert(g.testActuation=='TOTAL_LOSS')
local out=F.step(F.new(),s,g,{})
for _,rpm in pairs(out) do assert(rpm==0,'all motors cut even under extreme tilt') end
local targets,plan=Z.plan({},s,g,{},nil,.5);assert(plan.testActuation=='TOTAL_LOSS')
local count=0;for _,v in pairs(targets) do assert(v==0);count=count+1 end;assert(count==C.burnerCount)
s.radarRevision=2;assert(S.valid(d,s,1,1.1,{}),'authorized pulse ignores radar restriction')
assert(not S.valid(d,s,2,1.1,{}) and not S.valid(d,s,1,1.1,{gyroFault=true}),'generation and real faults win')
local gasGoal=S.gasGoal(s,i,ctx,1.1);assert(gasGoal.testActuation=='TOTAL_LOSS')
ctx.testStage='TRIAL_RECOVER';assert(not S.gasValid(s,i,i,gasGoal,ctx,1.1),'old drain cannot survive stage change')
g=sup:evaluate(s,i,ctx,1.1);assert(not g.testActuation,'forged or stale stage stripped')
ctx.testStage='TOTAL_LOSS';ctx.movementAuthorized=false;g=sup:evaluate(s,i,ctx,1.1);assert(not g.testActuation,'no route authority')
ctx.movementAuthorized=true;ctx.holdPending=true;g=sup:evaluate(s,i,ctx,1.1);assert(not g.testActuation,'HOLD wins')
ctx.holdPending=false;ctx.testStage='BANKED_PORT';i.goal.testStage='BANKED_PORT';g=sup:evaluate(s,i,ctx,1.1);out=F.step(F.new(),s,g,{})
assert(math.abs(out.M1)==C.mainMax and out.M1==-out.M2 and math.abs(out.T1)==C.sideMax and out.S1~=out.S2,'max combined yaw, lateral and roll despite normal limits')
local forward=T.motorOverride('FULL_FORWARD');local brake=T.motorOverride('FULL_BRAKE')
assert(forward.M1==C.forwardSign*C.mainMax and brake.M1==-forward.M1 and brake.M2==-forward.M2)
local banked=T.motorOverride('FORWARD_BANK_PORT');assert(math.abs(banked.M1-banked.M2)==C.mainMax and math.abs(banked.T1)==C.sideMax)
ctx.testStage='FULL_LIFT';i.goal.testStage='FULL_LIFT';g=sup:evaluate(s,i,ctx,1.1)
local filled,fillPlan=Z.plan({},s,g,{},nil,.5);assert(fillPlan.total==Z.capacity)
for _,rpm in pairs(T.motorOverride('FULL_LIFT')) do assert(math.abs(rpm)==C.liftMax) end
ctx.testStage='OVERDRIVE_BANK_PORT';i.goal.testStage='OVERDRIVE_BANK_PORT';g=sup:evaluate(s,i,ctx,1.1);out=F.step(F.new(),s,g,{})
assert(math.abs(out.T1)==256 and math.abs(out.S1)==256 and out.S1==-out.S2)
ctx.holdPending=true;g=sup:evaluate(s,i,ctx,1.1);out=F.step(F.new(),s,g,{})
assert(math.abs(out.T1)<=C.sideMax and math.abs(out.S1)<=C.liftMax,'normal limits restored after HOLD')
for _,mode in ipairs({'SIDE_PORT','SIDE_STARBOARD'})do
 local isolated=T.motorOverride(mode)
 assert(isolated.M1==0 and isolated.M2==0 and math.abs(isolated.T1)==256 and isolated.S1==nil,'only T1 drives horizontal motion')
 ctx.holdPending=false;ctx.testStage=mode;i.goal.testStage=mode;g=sup:evaluate(s,i,ctx,1.1);out=F.step(F.new(),s,g,{})
 assert(out.M1==0 and out.M2==0 and out.T1==isolated.T1,'supervised isolated T1 command reaches allocation')
end
assert(T.motorOverride('SIDE_PORT').T1==-T.motorOverride('SIDE_STARBOARD').T1)
local mission={testFlight=T.new(s,true),phase='ALT_HOLD'}
mission.testFlight.trial=19;mission.testFlight.stage='OVERDRIVE_BANK_PORT'
assert(T.interruptOverstress(mission,s))
assert(mission.testFlight.stage=='TRIAL_RECOVER' and mission.testFlight.faultResults[1].reason=='KINETIC_OVERSTRESS' and mission.testFlight.faultResults[1].interrupted)
assert(not T.interruptOverstress(mission,s),'same overload is not recorded twice')
local oldTrial=mission.testFlight.trial
s.time=s.time+20;H.refresh(s)
local recovering=T.step(mission,s,{ready=true},{transientOverstress=true},s.time)
assert(recovering.recoveryHold and not recovering.testStage and mission.testFlight.stage=='TRIAL_RECOVER' and mission.testFlight.trial==oldTrial,'wait for actual network recovery before spending next trial')
local targets={S1=64,S2=32,S3=-48,S4=-16,M1=200,M2=-100,T1=256}
local scale=F.limitStress(targets,nil,{lift=32,main=100,side=128})
assert(scale.lift==.5 and targets.S1==32 and targets.S2==16 and targets.S3==-24 and targets.S4==-8 and targets.M1==100 and targets.M2==-50 and targets.T1==128)
targets={S1=256,S2=-256,S3=32,S4=-32,M1=0,M2=0,T1=256}
F.limitStress(targets,{S1=256,S2=-256,T1=256},{lift=16,main=100,side=128})
assert(targets.S1==256 and targets.S2==-256 and targets.T1==256 and targets.S3==16,'only exact destructive overrides exempt from learned caps')
print('PASS: destructive test authority, maximum maneuver outputs, gas/motor loss and HOLD fencing')
