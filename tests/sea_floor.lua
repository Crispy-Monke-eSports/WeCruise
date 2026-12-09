-- Sea-level floor, absolute arrival and stale fast-loop/blackbox goals.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.cruiseY=226;local V=require('domination_vertical');local M=require('domination_mission');local F=require('domination_control');local Z=require('domination_balloons')
local disk=dofile('tests/mock_blackbox_fs.lua');local X=require('domination_blackbox')
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0;local function check(x,msg)assert(x,msg);n=n+1 end
local function pose(y,terrain)
 local s={x=0,z=0,y=y,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,time=0,dt=.05,pressure=1,q={w=1,x=0,y=0,z=0}}
 H.pose(s,C.seaHullOffset);H.scan(s,terrain-C.seaHullOffset);return s
end
local function setY(s,y)
 s.y=y;s.radar.clearance=y-s.radar.surfaceRefY;s.radar.measured=s.radar.clearance
end
local gas={ready=true}
local function align(s,clearance)
 local m=M.new();assert(M.plan(m,{x=0,z=0,clearance=clearance,heading=0},s,'sea-test'));assert(M.clearance(m,'sea-test',s));m.phase='ALIGN';H.step(M,m,s,gas);s.time=s.time+C.arrivalAlignDwell+.1;return m,H.step(M,m,s,gas)
end
local function settle(m,s)
 H.step(M,m,s,gas);s.time=s.time+C.arrivalVerifiedDwell+.1;return H.step(M,m,s,gas)
end
check(C.seaHullOffset==18 and V.floorY()==82,'calibrated LZ 01 floor: hull Y64, pose Y82')
local calibrated=pose(89,52) -- physical seabed Y34 + 18-block pose offset
local cm,cg=align(calibrated,1)
check(cg.y==82,'calibrated seabed arrival target')
setY(calibrated,82);cg=settle(cm,calibrated)
check(cm.phase=='ARRIVED' and calibrated.radar.clearance==30 and cm.arrivalY==82,'calibrated arrival at hull Y64 despite 30-block radar clearance')
setY(calibrated,81.99);cg=H.step(M,cm,calibrated,gas)
check(cg.noTranslate and cg.descentLimit==0 and V.goal(calibrated,cg)>0,'calibrated below-floor correction')
local land=pose(95,88) -- physical terrain surface Y70
local lm,lg=align(land,1);check(math.abs(lg.y-(89+C.arrivalControlMargin))<1e-6,'calibration preserves one-block land clearance with positive control margin')
C.seaHullOffset=0 -- idealized reference for the generic regression cases below
check(V.floorY()==64,'generic Overworld hull-level floor Y64')
local s=pose(90,34);local m,g=align(s,1)
check(m.phase=='DESCEND' and g.y==64,'seabed target 35 overridden by sea floor')
check(m.arrivalY==64,'effective arrival height persisted')
setY(s,64.4);settle(m,s);check(m.phase=='DESCEND','not arrived above tolerance')
setY(s,64);s.vyWorld=-.2;settle(m,s);check(m.phase~='ARRIVED','must brake and settle, not just cross floor')
s.vyWorld=0;g=settle(m,s);check(m.phase=='ARRIVED' and g.y==64 and s.radar.clearance==30,'arrived at sea floor with 30 blocks to seabed')
check(M.status(m,s).seaLimitedArrival and M.status(m,s).groundClearance==30,'sea-floor status does not fake radar')
check(m.announcements[#m.announcements]=='arrival','normal arrival event')
g=H.step(M,m,s,gas);check(m.phase=='ARRIVED' and V.goal(s,g)==0,'holds sea floor')
local oldEvents=table.concat(m.announcements,',')
local old=X.snapshot(m,true,false,nil,s.time);old.arrivalY=35 -- older authorized arrival
check(X.save(old),'legacy below-floor checkpoint accepted for revalidation')
local _,restored=X.load();check(restored.phase=='ARRIVED' and restored.arrivalY==35,'old saved height read, not trusted as target')
setY(s,63.5);M.resume(restored,s);g=H.step(M,restored,s,gas)
check(restored.parkedStatus=='REVALIDATING' and g.y>=64 and g.noTranslate and g.descentLimit==0 and V.goal(s,g)>0,'restored below-floor ship climbs without granting translation or descent')
setY(s,64);s.time=s.time+C.arrivalAlignDwell+.1;H.step(M,restored,s,gas);settle(restored,s)
check(restored.phase=='ARRIVED' and not restored.returning and table.concat(restored.announcements,',')==oldEvents,'silent recovery at sea floor')
s=pose(90,75);m,g=align(s,4);check(math.abs(g.y-(79+C.arrivalControlMargin))<1e-6,'higher terrain clearance still wins')
setY(s,79);settle(m,s);check(m.phase=='ARRIVED' and not M.status(m,s).seaLimitedArrival,'normal land arrival preserved')
s=pose(90,34);m,g=align(s,40);check(math.abs(g.y-(103+C.arrivalControlMargin))<1e-6,'higher ordered clearance remains relative to water, not the seabed')
s=pose(90,34);m,g=align(s,1);setY(s,64);s.heading=10;settle(m,s);check(m.phase=='ALIGN','sea floor does not bypass heading gate')
s=pose(90,34);m,g=align(s,1);setY(s,64);s.x=3;settle(m,s);check(m.phase~='ARRIVED','sea floor does not bypass destination gate')
s=pose(90,34);m,g=align(s,1);setY(s,64);s.radar=nil;settle(m,s);check(m.phase=='ALIGN','sea floor does not bypass lost radar gate')
s=pose(90,34);m,g=align(s,1);setY(s,63.99);g=settle(m,s);check(m.phase~='ARRIVED' and g.y>=64 and V.goal(s,g)>0,'below floor never counted as arrived')
s=pose(65,34);local stale={x=0,z=0,heading=0,y=20,vlimit=1.5,descentLimit=1.5}
local safe=V.protect(s,stale);check(safe.y==64 and stale.y==20,'stale target clamped without mutating shared goal')
s.vyWorld=-1;check(V.seaSinkLimit(s)==0 and V.goal(s,stale)>=0,'brake inside stopping envelope even with stale lower target')
local _,down=V.limits(s,20,true);check(down==0,'slow navigation cap brakes inside envelope')
s=pose(90,34);check(V.goal(s,stale)<0,'descent allowed with adequate stopping room')
s=pose(64,34);check(V.goal(s,stale)==0,'never demand descent at floor')
s=pose(63,34);m=M.new();g=H.step(M,m,s,gas);check(g.y==64 and g.noTranslate and V.goal(s,g)>0 and m.phase=='STANDBY','standby recovery vertical only')
check(M.plan(m,{x=100,z=200,clearance=1},s,'pending'),'pending plan')
g=H.step(M,m,s,gas);check(m.phase=='WAIT_CLEARANCE' and not m.dest and g.noTranslate and g.heading==s.heading and g.y==64,'pending not authorized by floor protection')
local f=F.new();local out,diag=F.step(f,s,{x=100,z=200,heading=90,y=226,fullCruise=true,travel=true,vlimit=1.4})
check(out.M1==0 and out.M2==0 and out.T1==0 and diag.verticalTarget>0,'fast actuator path blocks propulsion and commands climb below floor')
local state={totalTarget=10000,zones={}};local volumes=Z.allocate(10000,0)
for _,k in ipairs(Z.order) do state.zones[k]={commanded=volumes[k],volume=volumes[k]} end
s=pose(63,34);s.vyWorld=-.2;local _,plan=Z.plan(state,s,stale,{collective=48,pitchDemand=0,appliedMain=0},nil,1)
check(plan.total>=state.totalTarget,'gas does not decrease below floor while sinking')
C.seaHullOffset=3;check(V.floorY()==67,'positive hull reference offset supported');s=pose(67,34);m,g=align(s,1);settle(m,s);check(m.phase=='ARRIVED' and m.arrivalY==67,'calibrated hull offset changes arrival floor');C.seaHullOffset=0
for y=64,80,.25 do
 s=pose(y,34)
 for i=0,15 do
  s.vyWorld=-i/10
  local v=V.goal(s,stale);local speed=math.max(0,-v)
  check(speed*C.seaBrakeDelay+speed*speed/(2*C.descentBrake)<=y-64+1e-8,'command obeys conservative braking envelope')
 end
end
print('PASS: '..n..' sea-level safety, arrival, recovery and braking-envelope assertions.')
