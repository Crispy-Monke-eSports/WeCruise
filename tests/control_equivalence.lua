-- Differential test: identical inputs, no independent physical simulation.
-- CI supplies the actual previous commit; normal standalone suite skips this
-- comparator only when that reference was not supplied.
if not arg[1] then print('SKIP: control equivalence requires historical source');return end
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');
local A=require('domination_math')
local New=require('domination_control');local Old=dofile('tests/fixtures/isolated_model.lua')(arg[1],'domination_control')
local R=require('domination_radar');local State=require('domination_state')
local function compare(a,b,path)
 assert(type(a)==type(b),path..' type')
 if type(a)=='table' then
  for k,v in pairs(a)do compare(v,b[k],path..'.'..k)end
  for k in pairs(b)do assert(a[k]~=nil,path..' extra '..k)end
 else assert(a==b,path..' expected '..tostring(a)..' got '..tostring(b))end
end
local s={x=0,y=185,z=0,time=1,dt=.1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=.65,q={w=1,x=0,y=0,z=0},pivot={20481039.5,118.854527,20485128.5},unitScale=true}
local function scan(obstacle)
 local rows={}
 for n,p in pairs(R.layout)do
  local down=n:match('^down');rows[n]={raw=down and 100+p[2]-.01 or 256,range=256,kind=down and 'terrain' or 'NO RETURN'}
 end
 if obstacle then rows.fore_0={raw=15,range=256,kind='terrain'} end
 s.radar=R.project(s,rows)
end
local old,new=Old.new(),New.new()
for i=1,1800 do
 local block=math.floor((i-1)/100)%9
 s.time=s.time+.1
 s.heading=block==2 and 12 or 0
 s.q={w=math.cos(math.rad(s.heading)/2),x=0,y=math.sin(math.rad(s.heading)/2),z=0}
 s.pitch=block==3 and 3.2 or .05*math.sin(i);s.roll=.2*math.cos(i);s.tilt=math.sqrt(s.pitch^2+s.roll^2)
 s.pitchRate=.1*math.sin(i);s.rollRate=.2*math.cos(i);s.yawRate=block==2 and .7 or 0;s.rate=math.abs(s.yawRate)
 s.vzWorld=block==4 and 5 or block==5 and -0.2 or i%60/15;s.speed=math.abs(s.vzWorld)
 s.vyWorld=block==6 and -1.6 or .05*math.sin(i)
 s.physics={time=s.time,mass=13527.625,inertia={{1,0,0},{0,7451125.96,0},{0,0,1}}}
 scan(block==4)
 local goal={x=0,z=4000,y=185,heading=0,travel=true,fullCruise=true}
 if block==2 then goal.alignTurn=true;goal.heading=180;goal.brakeOnly=true end
 if block==5 then goal.z=-.4;goal.travel=false;goal.fullCruise=false;goal.reverseAuthorized=true end
 if block==6 then goal.z=0;goal.y=100;goal.arrivalAligned=true;goal.arrivalRequestedY=100;goal.arrivalClearance=1;goal.arrivalX=0;goal.arrivalZ=0;goal.arrivalHeading=0;goal.travel=false;goal.fullCruise=false end
 if block==7 then goal=nil end
 local health={degraded=block==8,blockDrive=block==8 and i%2==0,gyroFault=block==8 and i%3==0}
 local a,b=Old.step(State.copy(new),State.copy(s),State.copy(goal),health)
 local x,y=New.step(new,State.copy(s),State.copy(goal),health)
 local components=y.components;assert(components and components.attitude and components.vertical and components.translation and components.yaw)
 assert(components.translation.mainAllocated==y.appliedMain and components.translation.sideAllocated==x.T1)
 local aDetail=components.attitude
 assert(math.abs((aDetail.pitchP+aDetail.pitchD+aDetail.pitchI+aDetail.finalPitchFF)*y.pressureGain-y.pitchDemand)<1e-8,'pitch decomposition')
 assert(math.abs((aDetail.rollP+aDetail.rollD+aDetail.rollI+aDetail.finalRollFF)*y.pressureGain-y.rollDemand)<1e-8,'roll decomposition')
 -- The motor allocation, yaw, throttle and vertical targets intentionally
 -- changed after measured flights. Compare unchanged inner attitude
 -- terms from identical initial state, not divergent outer-loop history.
 for _,k in ipairs({'pitchError','rollError','pitchP','pitchD','pitchI','rollP','rollD','rollI','pitchTrimDelta','rollTrimDelta'}) do
  assert(math.abs(b.components.attitude[k]-y.components.attitude[k])<1e-8,'unchanged attitude term '..k)
 end
 assert(b.pressureGain==y.pressureGain,'pressure gain unchanged')
 for n,rpm in pairs(x)do
  local max=n=='T1' and C.sideMax or C.liftSign[n] and (y.collisionLift and C.collisionLiftMax or C.liftMax) or C.mainMax
  assert(math.abs(rpm)<=max and (not C.liftSign[n] or rpm*C.liftSign[n]>=0),'normal actuator bound '..n)
 end
 if health.blockDrive or health.gyroFault then assert(x.M1==0 and x.M2==0 and x.T1==0,'fault fences propulsion') end
end
print('PASS: 1800 same-input inner attitude calibration comparisons and normal actuator bounds')
