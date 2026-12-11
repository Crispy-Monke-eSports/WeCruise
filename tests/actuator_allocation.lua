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
local function demand(main,yaw,side,pitch,roll,collective)
 return Mix.demand(main,yaw,side,pitch or 0,roll or 0,collective or 0)
end
for _,sign in ipairs({1,-1}) do
 local w=demand(sign*200,sign*40,sign*256)
 local out,d=Mix.allocate(w,{mainCap=100,sideCap=128})
 assert(math.abs(out.M1)<=100 and math.abs(out.M2)<=100 and out.T1==sign*128)
 assert(d.infeasible and d.limits.main==100 and near(d.requested.yaw-d.achieved.yaw,d.residual.yaw))
 assert(d.achieved.yaw*sign>0 and d.achieved.forward*sign*C.forwardSign>0)
 local request=demand(0,sign*180,0)
 local starting=demand(0,sign*100,0).yaw
 local assist,da=Mix.allocate(request,{mainCap=180,assistRPM=80,initialYaw=starting})
 local unassisted,du=Mix.allocate(request,{mainCap=180,initialYaw=starting})
 assert(assist.T1==sign*80 and assist.M1==unassisted.M1 and assist.M2==unassisted.M2)
 assert(math.abs(da.achieved.yaw)>math.abs(du.achieved.yaw),'T1 adds moment instead of replacing differential pull')
 local absent=Mix.allocate(request,{mainCap=180,assistRPM=80,initialYaw=starting,available={T1=false}})
 assert(absent.T1==0 and absent.M1==unassisted.M1)
 local spent=Mix.allocate(request,{mainCap=180,assistRPM=80,initialYaw=starting,kinetic={group={room=0,motors={T1={prior=0,cost=1}}}}})
 assert(spent.T1==0 and spent.M1==unassisted.M1,'no boost if shared capacity is spent')
end
local req=demand(180,120,0)
local emergency,e=Mix.allocate(req,{mainCap=200,brakeFirst=true})
local turnFirst,t=Mix.allocate(req,{mainCap=200})
assert(math.abs(e.residual.forward)<math.abs(t.residual.forward),'emergency braking claims the common budget first')
assert(math.abs(emergency.M1)<=200 and math.abs(emergency.M2)<=200)
local negative=C.motorEffect.T1.negative
C.motorEffect.T1.negative=.8
local trim=Mix.allocate(demand(0,0,-80),{})
assert(trim.T1<-80,'only measured signed direction receives correction')
local positive=Mix.allocate(demand(0,0,80),{})
assert(positive.T1==80)
C.motorEffect.T1.negative=-1
assert(Mix.allocate(demand(0,0,-80),{}).T1==-80,'invalid coefficient falls back')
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
local request=demand(60,0,-80)
local limited,dl=Mix.allocate(request,{kinetic=budgets})
assert(K.feasible(limited,budgets))
assert(limited.T1==-9 and dl.limits.kinetic,'network budget constrains T1 before command')
local liftBudget={shared={room=90,motors={S1={prior=0,cost=1},S2={prior=0,cost=1},S3={prior=0,cost=1},
 S4={prior=0,cost=1},M1={prior=0,cost=1},M2={prior=0,cost=1}}}}
local command=demand(150,30,0,8,-4,40)
local candidate,log=Mix.allocate(command,{kinetic=liftBudget,available={S2=false}})
assert(K.feasible(candidate,liftBudget) and candidate.S2==0 and log.limits.kinetic)
assert(log.infeasible and log.unavailable[1]=='S2' and log.requested.collective==40)
local wrench=Mix.wrench(candidate)
assert(near(log.achieved.pitch,wrench.pitch) and near(log.achieved.roll,wrench.roll))
assert(near(log.lift.collectiveResidual,40-wrench.collective))
local hold=demand(0,0,0,0,0,40)
local symmetric,balanced=Mix.allocate(hold,{kinetic={left={room=80,motors={S1={prior=0,cost=1},S3={prior=0,cost=1}}}}})
assert(symmetric.S1+symmetric.S3>=-80 and math.abs(balanced.achieved.pitch)<1 and math.abs(balanced.achieved.roll)<1,
 'asymmetric network pressure cannot be independently clipped into an attitude impulse')
local raw,diagnostic=Mix.allocate(command,{kinetic=liftBudget,override={S1=256}})
assert(raw.S1==256 and K.feasible(raw,liftBudget,{S1=256}),'exact timed test outputs retained without spending them twice')
local pose={x=0,z=0,y=185,time=5,dt=.1,heading=0,tilt=2,pitch=1.5,roll=-1.5,
 pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vyWorld=-.055,vxWorld=0,vzWorld=0,pressure=.65}
H.pose(pose);H.scan(pose,90)
pose.q={w=math.sqrt(1-2*(.014)^2),x=.014,y=0,z=-.014}
local ctrl=F.new()
local _,frozen=F.step(ctrl,pose,{x=0,z=0,y=185,heading=0,brakeOnly=true},
 {kinetic={all={room=0,motors={S1={prior=0,cost=1},S2={prior=0,cost=1},S3={prior=0,cost=1},S4={prior=0,cost=1}}}}})
assert(frozen.allocation.achieved.pitch==0 and frozen.allocation.achieved.roll==0 and frozen.allocation.achieved.collective==0)
assert(frozen.components.attitude.pitchTrimConstrained and frozen.components.attitude.rollTrimConstrained
 and frozen.components.vertical.trimConstrained and ctrl.pTrim==0 and ctrl.rTrim==0 and ctrl.vTrim==0,
 'actual multiaxis residual freezes only increments demanding unavailable stabilization')
local unwinding=F.new()
unwinding.pTrim=-10*math.abs(frozen.components.attitude.pitchTrimDelta)/frozen.components.attitude.pitchTrimDelta
local oldTrim=unwinding.pTrim
local _,recovered=F.step(unwinding,pose,{x=0,z=0,y=185,heading=0,brakeOnly=true},
 {kinetic={all={room=0,motors={S1={prior=0,cost=1},S2={prior=0,cost=1},S3={prior=0,cost=1},S4={prior=0,cost=1}}}}})
assert(not recovered.components.attitude.pitchTrimConstrained and math.abs(unwinding.pTrim)<math.abs(oldTrim),
 'a saturated axis still allows an integrator to unwind')
local idle={M1={network=9,target=30},T1={target=0,speed=0,hasSource=false,overstress=false}}
local meter={[9]={used=50,capacity=100,impact={M1=1,T1=2},idle={T1=true}}}
local idleBudget=K.budgets(idle,meter)
assert(idleBudget['number:9'].motors.T1.prior==0 and not K.feasible({T1=21},idleBudget))
idle.M1.overstress=false
local retained=assert(K.retain({time=1,budgets=idleBudget},idle,meter,2))
assert(retained['number:9'].motors.M1.prior==30 and retained['number:9'].room==idleBudget['number:9'].room)
local charged=K.forCommands(retained,{M1=40,T1=0})
assert(charged['number:9'].room==30 and charged['number:9'].motors.M1.prior==40)
assert(K.forCommands(retained,{M1=0,T1=0})['number:9'].room==40,'no credit below measured baseline')
meter[9].used=85
local tight=assert(K.retain({time=1,budgets=idleBudget},idle,meter,2))
assert(K.forCommands(tight,{M1=40,T1=0})['number:9'].room==5,'new incoherent usage only restricts additional authority')
meter[9].used=50
assert(not K.retain({time=1,budgets=idleBudget},idle,meter,1+C.healthTimeout+.01))
assert(K.transitionFeasible({M1=70,T1=0},{M1=60,T1=0},idleBudget))
assert(not K.transitionFeasible({M1=70,T1=0},{M1=30,T1=20},idleBudget),'pending reduction cannot fund a concurrent rise')
idle.T1.target=1;assert(next(K.budgets(idle,meter))==nil,'active unidentified RSC cannot qualify a budget')
assert(not K.retain({time=1,budgets=idleBudget},idle,meter,2))
meters[12].capacity=0
motors.M2.network=14
assert(next(K.budgets(motors,meters))==nil,'topology changes and invalid capacity disable prediction')
s.physics.center={C.radarOrigin[1]+.5,C.radarOrigin[2]+18,C.radarOrigin[3]+.5}
s.physics.time=s.time
local physical=Mix.physicalWrench({M1=-256,M2=-256,T1=0,S1=-48,S2=-48,S3=-48,S4=-48},s)
assert(physical.quality=='MODEL' and physical.force[2]>0 and physical.force[3]>0 and math.abs(physical.moment[2])<1e-6)
local lateral=Mix.physicalWrench({M1=0,M2=0,T1=256,S1=0,S2=0,S3=0,S4=0},s)
assert(lateral.force[1]<0 and lateral.moment[2]>0 and math.abs(math.abs(lateral.force[1]/physical.force[3])-.054)<.001)
assert(Mix.physicalWrench({},s,{},s.time).quality=='PARTIAL')
assert(Mix.sideYawCoefficient(s)>.18 and Mix.sideYawCoefficient(s)<.21)
local demand2=demand(240,0,0,0,0,40)
local budget2={shared={room=240,motors={M1={prior=0,cost=1},M2={prior=0,cost=1},S1={prior=0,cost=1},S2={prior=0,cost=1},S3={prior=0,cost=1},S4={prior=0,cost=1}}}}
local fit,diag2=Mix.allocate(demand2,{kinetic=budget2,liftFeedforward=function(v)return 15*math.abs((v.M1 or 0)+(v.M2 or 0))/512,0 end})
assert(K.feasible(fit,budget2) and math.abs(diag2.residual.pitch)<1.5)
print('PASS: allocation saturation, signed trim, side leases, predictive counter-yaw, degraded lift and measured budgets')

-- B16: unrelated writes do not invalidate an independently metered network.
local motorRows={S1={network='lift',target=-40,speed=64,hasSource=true,overstress=false,identityCoherent=true,started=1},
 M1={network='drive',target=60,speed=64,hasSource=true,overstress=false,identityCoherent=true,started=1}}
local meterRows={lift={capacity=1000,used=300,impact={S1=1},started=1},drive={capacity=1000,used=300,impact={M1=1},started=1}}
local fence={S1=true,M1=true}
local q,anchors,status,age=K.qualify(nil,motorRows,meterRows,nil,fence,1)
assert(q['string:lift'] and q['string:drive'] and age==1)
fence.S1=false;motorRows.S1.inFlight=true;motorRows.S1.identityCoherent=false
motorRows.M1.started=1.5;meterRows.drive.started=1.5
q,anchors,status,age=K.qualify(anchors,motorRows,meterRows,nil,fence,1.5)
assert(status['string:lift']=='RETAINED' and status['string:drive']=='MEASURED' and age==1)
assert(anchors['string:lift'].time==1 and anchors['string:drive'].time==1.5)
motorRows.M1.started=5;meterRows.drive.started=5
q,anchors,status=K.qualify(anchors,motorRows,meterRows,nil,fence,5)
assert(not q['string:lift'] and status['string:lift']=='EXPIRED' and q['string:drive'])
fence.S1=true;motorRows.S1.inFlight=nil;motorRows.S1.identityCoherent=true;motorRows.S1.started=5;meterRows.lift.started=5
q,anchors,status=K.qualify(anchors,motorRows,meterRows,nil,fence,5)
assert(status['string:lift']=='MEASURED')
motorRows.S1.overstress=true
q,anchors,status=K.qualify(anchors,motorRows,meterRows,nil,fence,5.1)
assert(not q['string:lift'] and status['string:lift']=='TOPOLOGY_OR_HEALTH_CHANGED' and q['string:drive'])
print('PASS: independent network fences, retained age, expiry and overload contradiction')

-- B13: qualified moving curve keeps a common forward-force floor while
-- ordinary differential demand can still use the remaining budget.
for _,sign in ipairs({1,-1}) do
 local request=demand(90*C.forwardSign,sign*180,0,0,0,25)
 local o,d=Mix.allocate(request,{mainCap=180,curveDrive=true})
 assert(o.M1*C.forwardSign>=0 and o.M2*C.forwardSign>=0)
 assert(d.achieved.forward>=.55*request.forward-.01 and d.achieved.yaw*request.yaw>0)
 assert(d.priority=='qualified-curve-forward-reserve')
 local e,de=Mix.allocate(request,{mainCap=180,curveDrive=true,brakeFirst=true})
 assert(de.priority=='emergency-braking-then-yaw')
 local _,lost=Mix.allocate(request,{curveDrive=true,available={M1=false}})
 assert(lost.priority=='yaw-then-drive')
end
print('PASS: forward reserve in qualified curve; emergency and lost motor bypass')
