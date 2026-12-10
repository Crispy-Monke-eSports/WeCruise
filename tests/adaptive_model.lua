package.path='./core/?.lua;'..package.path
local C=require('domination_config')
local P=require('domination_performance')
local T=require('domination_translation')
local function fixture(t,p)
 p=p or {}
 local s={time=t,poseValid=true,hasPoseInterval=true,pressure=C.pressureReference,tilt=0,heading=0,yawRate=p.yaw or 0,
  x=0,y=185,z=0,vxWorld=p.side or 0,vyWorld=p.vy or 0,vzWorld=p.forward or 3,
  physics={time=t,mass=p.mass or C.referenceMass},radar={ready=true,time=t-.01}}
 s.speed=math.sqrt(s.vxWorld^2+s.vzWorld^2)
 local main=p.main or 90;local yaw=p.diff or 0
 local commands={M1=main*C.forwardSign+yaw,M2=main*C.forwardSign-yaw,T1=(p.sideRPM or 0)*C.sideSign,S1=35,S2=35,S3=35,S4=35}
 local h={time=t,motors={}}
 for n,v in pairs(commands) do h.motors[n]={target=v,hasSource=true,overstress=false,speed=v} end
 local gas={ready=true,time=t,volume=10000}
 local goal={travel=not p.vertical and not p.localMove,localTranslation=p.localMove,brakeOnly=p.brake,noTranslate=p.vertical,x=0,z=1000,speedLimit=7,fullCruise=true,testStage=p.test}
 local diag={controlTime=t-.05,collective=35,desiredV=p.vertical and 1 or 0,cruise=not p.vertical and not p.localMove,stressLimited=p.stress}
 return s,goal,diag,h,gas,commands
end
local function observation(state,t,p,generation)
 local s,g,d,h,gas,commands=fixture(t,p)
 return P.observeFlightModel(state,s,g,d,h,gas,commands,t,generation or 1)
end
local state,out={}
for i=0,8 do out=observation(state,i*.5,{forward=3+.001*(i%2)}) end
assert(out and out.version==1 and math.abs(out.mainForward-30*math.sqrt(1/C.localSideReferenceFactor))<.1)
assert(out.quality.mainForward.count==8 and out.quality.mainForward.residual<1)
local first=out
assert(observation(state,3,{} )==first,'out-of-order sample mutated estimates')
observation(state,4.5,{test='ACCEL'})
observation(state,5,{stress=true})
observation(state,5.5,{mass=1.5*C.referenceMass})
assert(state.mainForward.n==8,'test/stress/load transition trained a fit')
observation(state,6,{})
assert(state.mainForward.n==8,'cross-load episode trained a fit')
observation(state,6.5,{},2)
assert(state.mainForward.n==8,'generation change trained a fit')
observation(state,8,{},2)
assert(state.mainForward.n==8,'large gap trained a fit')
assert(not observation(state,60,{}) and not state.mainForward,'stale fit still applied')
local brake={}
for i=0,7 do
 out=observation(brake,i*.5,{forward=3-i*.025,main=-240,brake=true})
end
assert(out and out.brake and out.brake>0)
local s=fixture(4)
local baseline=P.brake(s)
s.braking={version=1,main=1,side=1,coefficient=brake.brakeCeiling}
assert(P.brake(s)<baseline,'adaptation must only reduce braking credit')
assert(not observation(brake,60,{}))
assert(brake.brakeCeiling==s.braking.coefficient,'expiring estimates must not erase a learned safety limit')
s.braking={version=1,main=1,side=1,coefficient=100};assert(P.brake(s)==baseline)
local partial={}
for i=0,7 do observation(partial,i*.5,{forward=3-i*.025,main=-150,brake=true}) end
assert(partial.brakeCeiling==nil,'partial service braking cannot teach a global low ceiling')
local stopped={}
for i=0,7 do observation(stopped,i*.5,{forward=3,main=-150,brake=true}) end
assert(stopped.brakeCeiling==0,'no measured braking inhibits further propulsion')
assert(P.brakeUnavailable({main=1,coefficient=stopped.brakeCeiling}))
local accel={}
for i=0,7 do out=observation(accel,i*.5,{forward=3+i*.06,main=128}) end
assert(out and math.abs(out.accel-.24)<.001)
local side={}
for i=0,7 do out=observation(side,i*.5,{forward=0,side=-.2,sideRPM=-50,main=0,localMove=true}) end
assert(out and out.sideNegative and not out.sidePositive)
local rise={}
for i=0,7 do out=observation(rise,i*.5,{forward=0,main=0,vertical=true,vy=i*.05}) end
assert(out and math.abs(out.vertical-.1)<.001)
local counter={}
for i=0,7 do out=observation(counter,i*.5,{forward=0,main=0,vertical=true,yaw=2-i*.05,diff=-60*C.yawSign}) end
assert(out and math.abs(out.yaw-.1)<.001)
local function pilot(s,g,health,f)
 local _,_,_,_,_,_,_,_,_,d=T.step(f,s,g,health,.1,0,true,false,false,false,C.mainMax,false,1)
 return f,d
end
local ff={flightModel={mainForward=40}}
local v,g=fixture(1,{forward=6.7})
local f,details=pilot(v,g,ff,{main=0,side=0})
assert(details.learnedMainFeedforward and details.learnedMainFeedforward>0)
f,details=pilot(v,g,{flightModel=ff.flightModel,stressCaps={main=80}},
 {main=0,side=0,appliedMain=5*C.forwardSign,previousForwardDemand=100})
assert(details.learnedMainFeedforward<=5)
v.speed=7;v.vzWorld=7
f,details=pilot(v,g,ff,{main=40*C.forwardSign,side=0,cruiseBias=70})
assert(f.main*C.forwardSign<=0,'model must not push through overspeed')
v.speed=6.7;v.vzWorld=6.7;g.testStage='ACCEL'
f,details=pilot(v,g,ff,{main=0,side=0})
assert(not details.learnedMainFeedforward,'test comparisons must retain original feedforward')
print('Adaptive model: bounded fit, deterministic filtering, fallback and protected speed limit OK')
if arg and arg[1]=='benchmark' then
 -- Use the same input fixture and call cadence as the bounded fit case.
 local n=20000
 collectgarbage('collect')
 local bytes=collectgarbage('count');local t=os.clock();local trial={}
 for i=0,n do observation(trial,i*.5,{forward=3+.001*(i%2)}) end
 local elapsed=os.clock()-t;collectgarbage('collect')
 print(('Synthetic fixture + fit: %d observations, %.3f s CPU, %.2f KiB retained Lua heap')
  :format(n+1,elapsed,collectgarbage('count')-bytes))
end
