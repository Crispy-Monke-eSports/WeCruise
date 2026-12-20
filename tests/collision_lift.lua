package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local M=require('domination_mission')
local V=require('domination_vertical')
local F=require('domination_control')
local S=require('domination_safety')
local E=require('domination_engine')
local R=require('domination_radar')
local Z=require('domination_balloons')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({y=180,time=10,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=1,rollRate=0,rate=1,
 vxWorld=0,vzWorld=7,speed=7,dt=.05,poseRevision=1,radarRevision=1})
local function scan(ground,fore,up,kind)
 local rows=H.scan(s,ground).readings
 if fore then rows.fore_0={raw=fore,kind=kind or 'terrain',range=256} end
 if up then rows.up_0={raw=up,kind='terrain',range=256} end
 s.radar=R.project(s,rows);s.radarRevision=s.radarRevision+1
end
local goal={x=0,z=5000,heading=0,y=180,travel=true,fullCruise=true,radarAdvisory=true,cruiseClearance=true,descentLimit=1}
local ctx={movementAuthorized=true,activeRoute=true,generation=1,health={}}
local intent={goal=goal,generation=1,validUntil=11}
local function checkLift(out)
 local faster=false
 for n,sign in pairs(C.liftSign) do
  local rpm=out[n]*sign
  assert(rpm>=64 and rpm<=C.collisionLiftMax,n..' at '..rpm)
  if rpm>64 then faster=true end
 end
 assert(faster,'pitch correction above the floor')
end
scan(70)
local normal=V.protect(s,goal)
scan(70,30)
assert(not S.gasValid(s,intent,intent,normal,ctx,s.time,false),'old vent revoked immediately')
local g,d=S.new():evaluate(s,intent,ctx,s.time)
assert(g.collisionLift and g.emergencyBrake and not d.permissions.descend)
local ctl=F.new()
local out,diag=F.step(ctl,s,g,{})
checkLift(out);assert(diag.collisionLift)
local limited=F.step(F.new(),s,g,{stressCaps={lift=50}})
for n in pairs(C.liftSign) do assert(math.abs(limited[n])<=50) end
local network={room=4*64+4,motors={}}
for n in pairs(C.liftSign) do network.motors[n]={prior=0,cost=1} end
local restricted=F.step(F.new(),s,g,{kinetic={test=network}})
checkLift(restricted)
assert(require('domination_kinetic').feasible(restricted,{test=network}))
local names,values,motors={}, {}, {}
local function add(name) names[#names+1]=name;values[name]=50 end
for name in pairs(Z.lookup) do add(name) end
add('ship_hot_air_burner_extra')
local writes=0
os.clock=function()return s.time end
parallel={waitForAll=function(...)for _,job in ipairs({...}) do job() end end}
peripheral={getNames=function()return names end,call=function(name,method,target)
 assert(method=='setTargetSpeed');motors[name]=target
end,wrap=function(name)
 return {setTargetAmount=function(target) values[name]=target;writes=writes+1 end,
 getTargetAmount=function()return values[name] end,getBalloonCapacity=function()return C.burnerZones[Z.lookup[name] or 'FORE'].capacity end,
 getBalloonFilledVolume=function()return 100 end,getBalloonTargetVolume=function()return 100 end,
 isActive=function()return true end,hasBalloon=function()return true end,getSignalStrength=function()return 15 end}
end}
E.health={time=s.time};E.gas={time=s.time,ready=true}
local function valid(out)return S.valid(d,s,1,s.time,E.health,out) end
assert(E.update(s,g,valid,d,1))
checkLift(E.cmd)
assert(writes==43,'all burners including an extra must be written in the first motor cycle')
for _,name in ipairs(names) do assert(values[name]==500) end
assert(E.update(s,g,valid,d,1) and writes==43,'no repeated writes on every motor tick')
table.remove(names)
local gas=E.setGas(g,s)
assert(gas.ready and gas.targetsAt500==42 and gas.plan.collisionLift)
for _,name in ipairs(names) do values[name]=20 end
gas=E.setGas(g,s)
for _,name in ipairs(names) do assert(values[name]==500,'gas cycle also bypasses slew') end
scan(70,30,3)
assert(not valid() and not V.protect(s,g).collisionLift,'roof revokes boost and old lease')
assert(not S.gasValid(s,intent,intent,g,ctx,s.time,true))
scan(70,30);s.radar.groups.up.ready=false
assert(not V.protect(s,g).collisionLift)
s.y=C.guardY-1;scan(70,30)
assert(not V.protect(s,g).collisionLift)
s.y=180;scan(70,30,nil,'ship')
assert(V.protect(s,goal).collisionLift)
s.radar.time=s.time-2;assert(not V.protect(s,g).collisionLift)
scan(177);s.vyWorld=-1
assert(V.protect(s,goal).collisionLift,'sinking into terrain')
s.vyWorld=0
scan(70)
out,diag=F.step(ctl,s,g,{})
assert(not diag.collisionLift and math.abs(out.S1)<64,'normal lift restored')
local m=M.new();assert(M.start(m,{x=0,z=5000,heading=0,clearance=1},s))
m.phase='CRUISE';m.balloonCruise='CRUISE';m.effectiveCruiseY=235
local function step()
 return M.step(m,s,{ready=true,time=s.time},{collective=48},s.time)
end
scan(70,40)
local avoid=step()
assert(m.avoid and avoid.collisionLift and avoid.brakeOnly,'detour handoff retains lift')
s.y=215;s.speed=0;s.vzWorld=0;s.rate=0;s.pitchRate=0
scan(190);step()
s.time=s.time+C.avoidSettle+.1;s.physics.time=s.time;scan(190)
local high=step()
assert(not m.avoid and high.y>=s.y and V.goal(s,high)>=0,'terrain still under the ship')
scan(70);s.radar.groups.down.ready=false
assert(V.goal(s,step())>=0,'unverified descent corridor')
scan(70);s.radar.groups.fore.ready=false
assert(V.goal(s,step())>=0,'unverified forward corridor')
scan(70)
local back=step()
assert(m.dest.z==5000 and back.travel and back.y==180 and not back.balloonFill and V.goal(s,back)<0)
local ordinary=E.setGas(back,s)
assert(not ordinary.fault and not ordinary.plan.collisionLift and values[names[1]]<500,'normal burner regulation resumes')
s.y=180;scan(70);assert(V.goal(s,step())==0)
print('PASS: immediate collision lift, extra burner, balancing, stress, roof and terrain-aware return')
