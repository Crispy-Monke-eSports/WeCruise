package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local F=require('domination_control')
local Mix=require('domination_mixer')
local K=require('domination_kinetic')
local Yaw=require('domination_yaw')
local S=require('domination_safety')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,z=0,y=185,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pressure=.65,dt=.1,poseRevision=1,radarRevision=1}
H.pose(s);H.scan(s,90)
local function near(a,b,tol) return math.abs(a-b)<(tol or .001) end
for _,sign in ipairs({1,-1}) do
 local out,w=Mix.horizontal(sign*200,sign*40,sign*256,256,nil,false,{main=100,side=128})
 assert(out.M1==sign*100 and out.M2==sign*20 and out.T1==sign*128)
 local d=Mix.allocation(w,out,100,128)
 assert(d.infeasible and d.limits.main==100 and near(d.requested.yaw-d.achieved.yaw,d.residual.yaw))
 local assist,request=Mix.horizontal(0,sign*180,0,64,nil,false,nil,nil,80)
 local unassisted=Mix.horizontal(0,sign*180,0,64,nil,false)
 assert(assist.T1==sign*80 and math.abs(assist.M1)<math.abs(unassisted.M1))
 assert(near(Mix.wrench(assist).yaw,Mix.wrench(request).yaw,.01))
 local absent=Mix.horizontal(0,sign*180,0,64,nil,false,nil,{T1=false},80)
 assert(absent.T1==0 and absent.M1==unassisted.M1)
end
local emergency=Mix.horizontal(180,120,0,200,nil,false,nil,nil,nil,true)
assert(emergency.M1==200 and emergency.M2==160,'emergency braking claims the common budget first')
local negative=C.motorEffect.T1.negative
C.motorEffect.T1.negative=.8
local trim=Mix.horizontal(0,0,-80,64,nil,false)
assert(trim.T1<-80,'only measured signed direction receives correction')
local positive=Mix.horizontal(0,0,80,64,nil,false)
assert(positive.T1==80)
C.motorEffect.T1.negative=-1
assert(Mix.horizontal(0,0,-80,64,nil,false).T1==-80,'invalid coefficient falls back')
C.motorEffect.T1.negative=negative

local turn={x=0,z=0,y=185,heading=90,alignTurn=true,departureTurn=true,brakeOnly=true}
local o,d=F.step(F.new(),s,turn,{})
assert(o.T1~=0 and d.allocation.assistRPM==o.T1,'swept corridor permits bounded turn aid')
local protected=require('domination_vertical').protect(s,turn)
local decision={generation=9,producedAt=s.time,validUntil=s.time+.5,poseRevision=s.poseRevision,
 radarRevision=s.radarRevision,goal=protected,healthDriveAllowed=true,healthGyroAllowed=true}
assert(decision.goal.turnSideAuthorized)
s.radar.groups.port.ready=false;s.radarRevision=2
o=F.step(F.new(),s,turn,{})
assert(o.T1==0,'side radar loss withdraws assist')
assert(not S.valid(decision,s,9,s.time,{}),'new scan invalidates old lateral lease')
H.scan(s,90)
o=F.step(F.new(),s,turn,{blockDrive=true});assert(o.T1==0 and o.M1==0 and o.M2==0)
o=F.step(F.new(),s,turn,{availability={T1=false},blockDrive=true});assert(o.T1==0)
local oldHeading=s.heading
for _,sign in ipairs({1,-1}) do
 s.heading=sign>0 and 359 or 1;s.yawRate=sign*4
 local f=F.new();local dYaw
 local goal=sign>0 and 1 or 359
 local _,_,rg,_,_,_,detail=Yaw.step(f,s,{alignTurn=true},.1,goal,sign*2,false,256,0,false,{stressCaps={main=50}})
 assert(detail.stoppingAngle>2 and rg*sign>0 and math.abs(rg)<math.abs(s.yawRate))
 dYaw=f.yaw
 assert(dYaw*sign*C.yawSign<0,'predictive counter-yaw has correct sign')
end
s.heading=oldHeading;s.yawRate=0
for _,lost in ipairs({'S1','S2','S3','S4'}) do
 local out,_,scale,actual,detail=Mix.mix(0,0,Mix.force(48),{[lost]=false},48)
 assert(out[lost]==0 and actual>0 and scale==0 and detail.infeasible)
 for n,rpm in pairs(out) do assert(rpm*C.liftSign[n]>=0 and math.abs(rpm)<=48) end
end
local dead=Mix.mix(3,2,40,{S1=false,S2=false,S3=false,S4=false})
for _,rpm in pairs(dead) do assert(rpm==0) end

local motors={M1={network=9,target=30},M2={network=9,target=60},T1={network=12,target=0},S1={network=9,target=-20}}
local meters={[9]={used=80,capacity=100,impact={M1=1,M2=1,S1=1}},[12]={used=0,capacity=10,impact={T1=1}}}
local budgets=K.budgets(motors,meters)
assert(budgets['number:9'].room==10 and budgets['number:12'].room==9 and K.summary(budgets,motors).complete)
local out={M1=60,M2=0,S1=-25,T1=-80}
assert(K.limit(out,budgets,nil,false))
assert(out.M1==35 and out.M2==0 and out.S1==-25 and out.T1==-9,'reserve lift; no optimistic credit for concurrent decreases')
assert(not K.limit(out,budgets,nil,true))
meters[12].capacity=0
motors.M2.network=14
assert(next(K.budgets(motors,meters))==nil,'topology changes and invalid capacity disable prediction')
print('PASS: allocation saturation, signed trim, side leases, predictive counter-yaw, degraded lift and measured budgets')
