package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local R=require('domination_radar');local V=require('domination_vertical');local A=require('domination_math')
local count=0;local function check(x,msg)assert(x,msg);count=count+1 end
local function near(a,b)return math.abs(a-b)<.0001 end
local contacts,missing={},{};local n=0
for name,p in pairs(R.layout) do n=n+1;if name:match('^down') then contacts[name]={kind='terrain',distance=20+p[2]-.01} end end
peripheral={getType=function(name) return not missing[name] and 'radar' or nil end,wrap=function(name)return {getContact=function()return contacts[name:sub(12)]end,getRange=function()return 256 end}end}
local s={x=0,y=100,z=0,pivot={20481039.5,119,20485128.5},unitScale=true,pressure=1,physics={time=1,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}},q={w=1,x=0,y=0,z=0},tilt=0,heading=0,time=1,vyWorld=0,speed=0,yawRate=0}
-- The radar driver timestamps reads on the same simulated clock as the pose.
os.clock=function() return s.time end
check(n==19,'19 fixed sensors');check(near(R.lowest(s),-18),'level lower hull');check(near(V.floorY(s),82),'sea floor')
local r=R.sample(s);s.radar=r;check(r.ready and r.kind=='terrain' and near(r.clearance,20),'height-corrected clearance');check(r.groups.down.count==6 and r.groups.aft.count==1 and r.groups.fore.count==4 and r.groups.port.count==3 and r.groups.starboard.count==3 and r.groups.up.count==2,'counts')
contacts.down_0.distance=50;r=R.sample(s);check(near(r.clearance,20),'hole under center not used')
contacts.down_1.distance=12-.01;r=R.sample(s);check(near(r.clearance,1),'raised mount correction')
contacts.down_1.distance=31-.01;missing.ship_radar_down_3=true;s.radar=R.sample(s);check(not s.radar.ready,'missing down sensor');local g={x=0,z=1000,y=80,heading=0,travel=true,fullCruise=true};local safe=V.protect(s,g);check(safe.radarHold and safe.descentLimit==0,'brake and no descent')
missing.ship_radar_down_3=nil;contacts.fore_1={kind='ship',distance=30};s.radar=R.sample(s);s.speed=7;safe=V.protect(s,g);check(safe.brakeOnly and not safe.fullCruise,'ship contact brakes')
contacts.fore_1=nil;contacts.up_1={kind='terrain',distance=2};s.radar=R.sample(s);g.y=120;safe=V.protect(s,g);check(safe.climbLimit==0 and safe.radarClimbBlocked,'up blocked');check(V.goal(s,g)==0,'fast vertical guard')
-- A missing upper beam must stop translation AND yaw in the fast guard.
contacts.up_1=nil;s.speed=0;missing.ship_radar_up_1=true;s.radar=R.sample(s)
safe=V.protect(s,g);check(safe.radarHold and safe.brakeOnly and safe.rotationBlocked and not safe.travel,'missing up radar brakes travel')
local turn={x=s.x,z=s.z,y=s.y,heading=90,alignTurn=true,brakeOnly=true,avoidance=true}
safe=V.protect(s,turn);check(safe.radarHold and safe.rotationBlocked and not safe.alignTurn,'missing up radar blocks turn')
missing.ship_radar_up_1=nil;contacts.up_1={kind='terrain',distance=2};s.radar=R.sample(s)
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked,'overhead obstacle blocks travel')
-- A cached no-return is not permission after the pose has moved toward the ceiling.
contacts.up_1.distance=10;s.radar=R.sample(s);s.y=s.y+8
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked,'vertical drift consumes up clearance')
s.y=s.y-8;contacts.up_1=nil;s.radar=R.sample(s);s.unitScale=false
safe=V.protect(s,g);check(safe.radarHold and safe.radarClimbBlocked and safe.radarDescentBlocked,'invalid current geometry invalidates cached scan')
s.unitScale=true;s.radar=R.sample(s)
-- Updated save: the former down_6 is aft_0, facing -Z at the same mount.
check(R.layout.down_6==nil and R.layout.aft_0[1]==0 and R.layout.aft_0[2]==7 and R.layout.aft_0[3]==-33,'updated mount and name')
contacts.aft_0={kind='terrain',distance=30};s.radar=R.sample(s)
check(near(s.radar.groups.aft.distance,14.01),'aft gap corrected to rear hull face')
check(near(s.radar.clearance,20),'aft hit does not affect ground clearance')
check(near(s.radar.hits.aft_0.z,-63.51),'aft hit transformed along negative Z')
safe=V.protect(s,turn);check(safe.radarHold and safe.rotationBlocked,'aft obstacle blocks yaw')
s.vzWorld=-3;s.speed=3;safe=V.protect(s,g);check(safe.radarHold and safe.brakeOnly and not safe.travel,'rearward braking envelope')
s.vzWorld=0;s.speed=0;contacts.aft_0=nil;missing.ship_radar_aft_0=true;s.radar=R.sample(s)
check(s.radar.ready and not s.radar.groups.aft.ready,'aft outage independent of downward group')
safe=V.protect(s,g);check(safe.radarHold and safe.rotationBlocked and not safe.travel,'aft outage inhibits horizontal motion')
missing.ship_radar_aft_0=nil;s.radar=R.sample(s);s.time=3;safe=V.protect(s,g);check(safe.radarHold and safe.climbLimit==0 and safe.descentLimit==0,'stale snapshot blocks motion')
s.pivot[2]=121;check(near(V.floorY(s),84),'moving COM');s.q={w=math.cos(math.rad(3)),x=math.sin(math.rad(3)),y=0,z=0};check(V.floorY(s)>84,'tilt hull envelope');s.unitScale=false;check(not R.sample(s).ready,'unverified geometry')
-- Low-level fine corrections must not bypass directional radar protection.
s.pivot={20481039.5,119,20485128.5};s.q={w=1,x=0,y=0,z=0};s.unitScale=true;s.tilt=0;s.time=4;s.physics.time=4;s.speed=0;s.vyWorld=0;s.yawRate=0
for n,p in pairs(R.layout) do if n:match('^down') then contacts[n]={kind='terrain',distance=1.05+p[2]-.01} end end
s.radar=R.sample(s)
local final={x=.2,z=.25,y=s.y-.05,heading=0,arrivalX=.2,arrivalZ=.25,arrivalHeading=0,arrivalPrecision=true,arrivalAligned=true,arrivalClearance=1}
safe=V.protect(s,final);check(not safe.radarHold and safe.precisionDriveLimit==12 and safe.speedLimit<=.15,'small correction at one block clearance')
local F=require('domination_control')
s.dt=.05;s.pitch=0;s.roll=0;s.pitchRate=0;s.rollRate=0;s.rate=0;s.vxWorld=0;s.vzWorld=0
local f=F.new();local out
for i=1,100 do out=F.step(f,s,final) end
check(math.abs(out.M1)<=12 and math.abs(out.M2)<=12 and math.abs(out.T1)<=12,'fine correction motor commands bounded')
check(out.M1~=0 or out.M2~=0 or out.T1~=0,'small correction actually possible')
missing.ship_radar_aft_0=true;s.radar=R.sample(s);safe=V.protect(s,final);check(safe.radarHold,'aft outage still blocks fine correction')
missing.ship_radar_aft_0=nil;s.radar=R.sample(s);final.arrivalX=2;final.x=2;safe=V.protect(s,final);check(safe.radarHold and not V.arrivalSafe(s,safe),'rewritten target cannot authorize false descent')
final.arrivalX=.2;final.x=.2;final.arrivalHeading=20;final.heading=20;safe=V.protect(s,final);check(safe.radarHold and safe.rotationBlocked,'large yaw blocked near ground')
final.arrivalHeading=0;final.heading=0;contacts.fore_0={kind='terrain',distance=3};s.radar=R.sample(s);safe=V.protect(s,final);check(safe.radarHold,'forward obstacle blocks fine correction')
contacts.fore_0=nil
local M=require('domination_mission')
local function updateRadar(y,agl)
 s.y=y;s.time=s.time+1;s.physics.time=s.time
 for n,p in pairs(R.layout) do if n:match('^down') then contacts[n]={kind='terrain',distance=agl+p[2]-.01} end end
 s.radar=R.sample(s)
end
s.x=0;s.z=0;updateRadar(100,1.05)
local mission=M.new();check(M.plan(mission,{x=.2,z=.25,clearance=1,heading=0},s,'arrival'),'arrival plan')
check(M.clearance(mission,'arrival',s),'arrival authorized');mission.phase='ALIGN'
local goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(goal.arrivalPrecision and not goal.radarHold and goal.descentLimit==0,'ALIGN can make light correction before descent permission')
s.x=.2;s.z=.25
for i=1,8 do updateRadar(99.95,1);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false}) end
check(mission.phase=='ARRIVED' and near(goal.y,99.95+C.arrivalControlMargin),'final alignment reaches ARRIVED at one-block measured clearance with positive control margin')
-- Actual flight drifted just beyond .35 blocks behind the final heading.
-- A safe local reverse correction must not cause another climb and turn.
local approach=M.new();check(M.start(approach,{x=0,z=0,clearance=1,heading=0},s),'short arrival fixture')
approach.phase='DESCEND';approach.arrivalAligned=true;s.x=0;s.z=.36;updateRadar(99.95,1)
local correction=M.step(approach,s,{ready=true},{collective=48,saturated=false})
check(approach.phase=='ALIGN' and correction.arrivalCorrection and not correction.arrivalRecovery and not approach.arrivalReposition and correction.y>=s.y and correction.y<=s.y+C.arrivalControlMargin+1e-6,'sub-block behind error keeps local altitude with control reserve')
safe=V.protect(s,correction)
check(safe.reverseAuthorized and safe.precisionDriveLimit==12 and not safe.radarHold and safe.descentLimit==0,'rear-clear precision reverse authorized')
local fine=F.new();local command
for j=1,100 do command=F.step(fine,s,correction) end
check((command.M1+command.M2)*C.forwardSign<0,'bounded reverse actually corrects behind error')
missing.ship_radar_aft_0=true;s.radar=R.sample(s)
safe=V.protect(s,correction);check(safe.radarHold and not safe.reverseAuthorized,'missing aft reading blocks correction')
missing.ship_radar_aft_0=nil;s.x=0;s.z=.1
for j=1,12 do updateRadar(99.95,1);correction=M.step(approach,s,{ready=true},{collective=48,saturated=false}) end
check(approach.phase=='ARRIVED' and not approach.arrivalCorrectionY,'precision correction completes original arrival')
-- High above the verified landing site, the same precision correction
-- can proceed with gentle descent instead of stopping the vertical loop.
local joined=M.new();check(M.start(joined,{x=0,z=0,clearance=1,heading=0},s),'coordinated arrival fixture')
joined.phase='DESCEND';joined.arrivalAligned=true;s.x=0;s.z=.36;updateRadar(120,21.05)
local both=M.step(joined,s,{ready=true},{collective=48,saturated=false})
check(joined.phase=='DESCEND' and both.arrivalAligned and both.arrivalCorrection and both.verticalCoordinated and both.descentLimit>0 and both.descentLimit<=.12 and both.y<s.y,'position and height corrected in one verified arrival goal')
local live=V.protect(s,both)
check(live.arrivalAligned and not live.radarHold and live.reverseAuthorized and live.descentLimit>0,'combined precision motion survives live guard')
updateRadar(99.95,1);both=M.step(joined,s,{ready=true},{collective=48,saturated=false})
check(both.arrivalCorrection and both.descentLimit==0 and both.y<=s.y+C.arrivalControlMargin+.01,'combined arrival never climbs back to earlier correction altitude')
-- Restore the preceding parked fixture.
s.x=.2;s.z=.25;updateRadar(99.95,1)
-- Unknown terrain blocks a major parked correction; small deviations
-- remain parked and never become a new departure.
s.x=2;s.z=0;mission.phase='ALIGN';mission.arrivalAligned=false;missing.ship_radar_down_3=true;updateRadar(99.95,1)
goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(mission.arrivalBlocker=='PARKED_HOLD' and goal.rotationBlocked and not goal.travel and goal.descentLimit==0,'missing terrain blocks parked reapproach')
check(mission.phase=='ARRIVED' and mission.parkedStatus=='REVALIDATING' and not mission.returning,'parked arrival retained without safe correction')
missing.ship_radar_down_3=nil
s.x=.4;s.z=.25;updateRadar(99.95,1);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(mission.phase=='ARRIVED' and not mission.returning and not goal.arrivalRecovery,'small parked drift never starts correction')
s.x=.2;s.z=.25;updateRadar(99.95,1);missing.ship_radar_down_3=true;s.radar=R.sample(s)
goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(mission.phase=='ARRIVED' and not mission.arrivalDecisionId and goal.descentLimit==0,'parked radar loss never becomes another flight')
missing.ship_radar_down_3=nil
for j=1,10 do updateRadar(99.95,1);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false}) end
check(mission.phase=='ARRIVED' and mission.parkedStatus=='HOLDING','parked hold recovers automatically')
local FM=require('domination_flight_manager');local manager=FM.new(mission);manager:arrivalLost()
check(manager:view().phase=='ARRIVED' and manager:view().parkedStatus=='REVALIDATING','fast revocation preserves completed mission')
-- Major displacement restarts the same authorized route, not a new flight.
local arrivalTime=mission.arrivedAt;local announcements=table.concat(mission.announcements,',')
s.x=2;s.z=0;mission.phase='ARRIVED';mission.arrivalAligned=false;updateRadar(99.95,1)
goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(goal.arrivalRecovery and goal.brakeOnly and goal.rotationBlocked and goal.y>s.y and goal.descentLimit==0,'large correction climbs vertically first')
check(mission.returning and mission.savedArrived and mission.flightId=='arrival' and mission.arrivedAt==arrivalTime,'same completed flight enters correction')
updateRadar(106,7.05);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
check(mission.phase=='ALIGN' and not mission.arrivalReposition and not goal.alignTurn and (goal.localTranslation or goal.arrivalRecovery) and goal.y<C.cruiseY,'near parked correction retains heading and local maneuver height')
local X=require('domination_blackbox');local checkpoint=X.snapshot(mission,true,false,nil,s.time)
check(checkpoint.returning and checkpoint.arrived,'checkpoint preserves correction and original arrival')
-- Return to intended pose, revalidate and descend without new announcements.
s.x=.2;s.z=.25;updateRadar(106,7.05);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false})
for j=1,14 do updateRadar(99.95,1);goal=M.step(mission,s,{ready=true},{collective=48,saturated=false}) end
check(mission.phase=='ARRIVED' and not mission.returning and table.concat(mission.announcements,',')==announcements,'correction ends at same arrival without duplicate audio')
-- Short reverse correction at cruise height, never at landing height.
s.x=0;s.z=0;s.heading=0;s.yawRate=0;s.vyWorld=0;s.speed=0;s.vxWorld=0;s.vzWorld=0;s.pressure=1
updateRadar(C.cruiseY,100)
local reverse={x=0,z=-4,y=C.cruiseY,heading=0,reverseCorrection=true,reverseCruiseY=C.cruiseY}
safe=V.protect(s,reverse)
check(safe.reverseAuthorized and safe.speedLimit<=C.reverseCorrectionSpeed and safe.precisionDriveLimit==C.reverseCorrectionRPM,'cruise reverse permission')
local reverseF=F.new()
for i=1,100 do out=F.step(reverseF,s,reverse) end
check((out.M1+out.M2)*C.forwardSign<0 and math.abs(out.M1)<=24 and math.abs(out.M2)<=24,'bounded actual reverse thrust')
missing.ship_radar_aft_0=true;s.radar=R.sample(s)
safe=V.protect(s,reverse);check(not safe.reverseAuthorized and safe.brakeOnly,'rear radar loss revokes reverse')
missing.ship_radar_aft_0=nil;contacts.aft_0={kind='terrain',distance=30};s.radar=R.sample(s)
check(not V.protect(s,reverse).reverseAuthorized,'rear obstacle revokes reverse')
contacts.aft_0=nil;updateRadar(C.cruiseY-3,100)
check(not V.protect(s,reverse).reverseAuthorized,'reverse blocked outside cruise altitude')
updateRadar(C.cruiseY,100);reverse.z=-9
check(not V.protect(s,reverse).reverseAuthorized,'long reverse disallowed')
reverse.z=-4;reverse.x=4
check(not V.protect(s,reverse).reverseAuthorized,'off-axis reverse disallowed')
-- Reproduce the reported false arrival: center four blocks above the ground,
-- one outlying beam makes the conservative hull estimate one block.
s.x=0;s.z=0;s.heading=0;updateRadar(100,4)
contacts.down_2.distance=.99;s.radar=R.sample(s)
check(near(R.centerClearance(s),4) and near(s.radar.clearance,-2),'central clearance differs from global envelope')
check(near(s.radar.localClearance,1),'actual elevated hull still has one block local clearance')
local ok,why=R.arrivalEvidence(s,1,.25,false)
check(not ok and why=='CENTER_TOO_HIGH','four-block central clearance cannot confirm one-block arrival')
local landing=M.new();check(M.plan(landing,{x=0,z=0,heading=0,clearance=1},s,'central'),'central arrival plan')
check(M.clearance(landing,'central',s),'central arrival clearance');landing.phase='ALIGN'
for i=1,12 do
 updateRadar(100,4);contacts.down_2.distance=.99;s.radar=R.sample(s)
 goal=M.step(landing,s,{ready=true},{collective=48,saturated=false})
end
check(landing.phase=='WAIT_CAPTAIN_DECISION' and not landing.arrivedAt and landing.arrivalAssessment.assessmentStatus=='BLOCKED','no false arrival after dwell')
check(goal.y>=100-.001,'do not lower through limiting terrain to reach center target')
check(near(landing.arrivalAssessment.requestedArrivalY,97) and near(landing.arrivalAssessment.minimumSafeY,100),'central request distinct from hull safety bound')
check(not M.changeArrivalHeight(landing,{arrivalDecisionId='stale',clearance=4}),'stale decision rejected')
check(M.changeArrivalHeight(landing,{arrivalDecisionId=landing.arrivalDecisionId,clearance=4}),'captain may select new clearance')
for i=1,12 do
 updateRadar(100,4);contacts.down_2.distance=.99;s.radar=R.sample(s)
 goal=M.step(landing,s,{ready=true},{collective=48,saturated=false})
end
check(landing.phase=='ARRIVED' and landing.originalTarget.clearance==1 and landing.dest.clearance==4,'new clearance requires reassessment and preserves original')
-- The real flight has a one-block terrain step under an outlying beam.
local localLanding=M.new();updateRadar(100,2);contacts.down_2.distance=.99;s.radar=R.sample(s)
check(M.plan(localLanding,{x=0,z=0,clearance=1,heading=0},s,'one-block'),'one-block plan')
check(M.clearance(localLanding,'one-block',s),'one-block clearance');localLanding.phase='ALIGN'
for n=1,12 do
 updateRadar(100,2);contacts.down_2.distance=.99;s.radar=R.sample(s)
 goal=M.step(localLanding,s,{ready=true},{collective=48,saturated=false})
end
check(localLanding.phase=='ARRIVED' and not localLanding.arrivalDecisionId and near(goal.y,100+C.arrivalControlMargin),'one-block margin correction auto-arrives')
localLanding.phase='ALIGN';localLanding.arrivedAt=nil;localLanding.arrivalAligned=false
missing.ship_radar_down_2=true;updateRadar(100,2)
goal=M.step(localLanding,s,{ready=true},{collective=48,saturated=false})
check(localLanding.phase=='ALIGN' and not localLanding.arrivalDecisionId and goal.descentLimit==0,'missing beam holds without captain dialog')
missing.ship_radar_down_2=nil
-- Replay the geometry of the recorded 3.67-block relocation with the
-- initial 6.29-block hull gap and a small final-heading correction.
s.x=0;s.z=0;s.heading=0;s.speed=0;s.yawRate=0;s.vyWorld=0
updateRadar(95.17,6.29)
local short=M.new();check(M.plan(short,{x=-1.35,z=3.41,heading=351.15,clearance=1},s,'short'),'short plan')
check(M.clearance(short,'short',s) and short.localManeuver and short.departY<97,'local departure does not climb to 185')
for j=1,10 do
 updateRadar(short.departY,7);goal=M.step(short,s,{ready=true},{collective=48,saturated=false})
end
check(short.phase=='ALT_HOLD' and goal.localManeuver and not goal.fullCruise and not goal.travel and goal.speedLimit<=.35,'short maneuver maintains a local forward/lateral setpoint')
-- Reproduce the latest 5.29-block off-axis relocation (51.66 degrees).
s.x,s.z=0,0;updateRadar(95.17,6.29)
local offAxis=M.new();check(M.start(offAxis,{x=-3.976,z=3.491,heading=0,clearance=1},s) and offAxis.localManeuver,'off-axis short trip avoids cruise climb')
local reverseLocal=M.new();check(M.start(reverseLocal,{x=0,z=-4,heading=0,clearance=1},s) and reverseLocal.localManeuver,'bounded reverse local trip')
updateRadar(reverseLocal.departY,7)
local localGoal={x=0,z=-4,y=s.y,heading=0,localManeuver=true,localTranslation=true,speedLimit=C.localManeuverSpeed,precisionDriveLimit=C.localManeuverRPM}
check(V.protect(s,localGoal).reverseAuthorized,'full radar permits low-speed local reverse')
missing.ship_radar_aft_0=true;s.radar=R.sample(s)
check(not V.protect(s,localGoal).reverseAuthorized and V.protect(s,localGoal).brakeOnly,'rear radar loss stops local translation')
missing.ship_radar_aft_0=nil
local fixedY=short.departY
s.x=-1.35;s.z=3.41;updateRadar(fixedY,7);goal=M.step(short,s,{ready=true},{collective=48,saturated=false})
check(short.phase=='ALIGN' and goal.y>=fixedY-.001,'short maneuver enters final alignment without extra cruise climb')
s.y=fixedY+.5;updateRadar(s.y,7.5);goal=M.step(short,s,{ready=true},{collective=48,saturated=false})
check(goal.alignmentHold and goal.y< s.y and goal.descentLimit<=C.descentNear,'alignment damps altitude overshoot above known maneuver clearance')
-- Gas settling offloads collective instead of chasing each small velocity bounce.
local Z=require('domination_balloons');local zones={};local volumes=Z.allocateIndependent(10000,0,0)
for _,n in ipairs(Z.order) do zones[n]={volume=volumes[n],commanded=volumes[n]} end
local gas={zones=zones,totalTarget=10000}
s.vyWorld=.25
local hold={x=s.x,z=s.z,y=s.y,heading=s.heading,alignmentHold=true,climbLimit=.35,descentLimit=.18}
local _,plan=Z.plan(gas,s,hold,{collective=46,pitchDemand=0,goalY=hold.y,controlTime=s.time,verticalMode='ALIGN_HOLD'},nil,1)
check(plan.fineSettling and near(plan.total,9976),'fine gas mode offloads measured collective')
_,plan=Z.plan(gas,s,hold,{collective=46,pitchDemand=0,goalY=hold.y,controlTime=s.time-1,verticalMode='ALIGN_HOLD'},nil,1)
check(not plan.fineSettling,'stale fast-loop collective cannot enable fine gas mode')
_,plan=Z.plan(gas,s,hold,{collective=46,pitchDemand=0,goalY=hold.y,controlTime=s.time,verticalMode='OTHER'},nil,1)
check(not plan.fineSettling,'old mode cannot enable fine gas mode')
s.vyWorld=.7;_,plan=Z.plan(gas,s,hold,{collective=46,pitchDemand=0,goalY=hold.y,controlTime=s.time,verticalMode='ALIGN_HOLD'},nil,1)
check(not plan.fineSettling,'large vertical excursion retains ordinary gas response')
-- Old flight: yaw integral saturated throughout rate-limited REALIGN.
s.vyWorld=0;s.speed=0;s.vxWorld=0;s.vzWorld=0;s.pitch=0;s.roll=0;s.pitchRate=0;s.rollRate=0;s.rate=0;s.yawRate=0;s.dt=.05
updateRadar(185,100)
local steer=F.new();steer.yTrim=12;steer.yawHeading=0
local turnGoal={x=s.x,z=s.z,y=s.y,heading=-30,alignTurn=true,brakeOnly=true}
local control
for j=1,80 do _,control=F.step(steer,s,turnGoal) end
check(control.yawRateLimited and math.abs(steer.yTrim)<.001,'large rate-limited turn does not accumulate yaw trim')
steer.yTrim=-12;steer.yawHeading=-30
_,control=F.step(steer,s,{x=s.x,z=s.z,y=s.y,heading=0})
check(math.abs(steer.yTrim)<.01,'new heading does not inherit obsolete turn trim')
-- Hold the acquired travel course until the final alignment phase.
s.x=0;s.z=0;updateRadar(185,100)
local approach=M.new();check(M.start(approach,{x=0,z=7,heading=90,clearance=1},s),'short cruise approach fixture')
approach.phase='ALT_HOLD';goal=M.step(approach,s,{ready=true},{collective=48,saturated=false})
check(goal.travel and near(goal.heading,0),'final docking heading cannot replace travel heading mid-approach')
-- Terrain bound must rise immediately and can only descend at the configured rate.
s.x=0;s.z=0;updateRadar(120,30)
local oscill=M.new();check(M.start(oscill,{x=0,z=0,heading=0,clearance=1},s),'terrain oscillation fixture');oscill.phase='ALIGN'
for j=1,4 do updateRadar(120,30);goal=M.step(oscill,s,{ready=true},{collective=48,saturated=false}) end
local y0=oscill.arrivalCommandY
updateRadar(120,29.4);goal=M.step(oscill,s,{ready=true},{collective=48,saturated=false})
check(near(oscill.arrivalCommandY,y0+.6),'higher observed terrain raises command without delay')
updateRadar(120,30);goal=M.step(oscill,s,{ready=true},{collective=48,saturated=false})
check(near(oscill.arrivalCommandY,y0+.6-C.arrivalTargetLowerRate),'lower terrain reading cannot abruptly drop descent target')
-- Actual sink of 1.83 blocks/s can violate the landing braking envelope,
-- even when the sea-floor braking envelope has not yet been reached.
s.vyWorld=-1.83;updateRadar(120,12)
local stop={x=s.x,z=s.z,y=109,heading=s.heading,arrivalX=s.x,arrivalZ=s.z,arrivalHeading=s.heading,arrivalAligned=true,arrivalClearance=1,arrivalRequestedY=109,climbLimit=0,descentLimit=1.5}
safe=V.protect(s,stop)
check(safe.arrivalAligned and safe.arrivalBraking and safe.descentLimit==0 and V.goal(s,stop)>=0,'measured sink triggers landing brake without losing alignment')
check(V.seaSinkLimit(s)>0,'landing braking independent of sea floor')
_,plan=Z.plan(gas,s,stop,{collective=56,pitchDemand=0,desiredV=-1.5,goalY=109,controlTime=s.time,verticalMode='ARRIVAL'},nil,1)
check(plan.arrivalBraking and plan.total>=gas.totalTarget,'gas does not deflate during arrival braking')
-- A slightly different radar target must still follow the fresh velocity ramp.
s.vyWorld=0;updateRadar(140,50)
local descent={x=s.x,z=s.z,y=91,heading=0,arrivalX=s.x,arrivalZ=s.z,arrivalHeading=0,arrivalAligned=true,arrivalClearance=1,arrivalRequestedY=91,descentLimit=1.5}
_,plan=Z.plan(gas,s,descent,{collective=48,pitchDemand=0,desiredV=-.11,goalY=91.4,controlTime=s.time-.1,verticalMode='ARRIVAL'},nil,1)
check(plan.followedFastRamp and near(plan.desiredV,-.11),'gas tracks current ramp through minor radar target changes')
-- Actual descent transition: fast loop still at -.077 block/s while the
-- old gas plan requested -1.36 block/s error against a -.137 block/s sink.
-- No large deflation is permitted before a matching fast arrival sample.
s.vyWorld=-.137;updateRadar(185,96)
local entry={x=s.x,z=s.z,y=90,heading=0,arrivalX=s.x,arrivalZ=s.z,arrivalHeading=0,arrivalAligned=true,arrivalClearance=1,arrivalRequestedY=90,descentLimit=1.5}
_,plan=Z.plan(gas,s,entry,{collective=54,pitchDemand=0,desiredV=0,goalY=185,controlTime=s.time-.05,verticalMode='ALIGN_HOLD'},nil,.8)
check(plan.waitingFastRamp and plan.total>=gas.totalTarget,'arrival entry cannot bypass vertical slew')
_,plan=Z.plan(gas,s,entry,{collective=54,pitchDemand=0,desiredV=-.077,goalY=89.9,controlTime=s.time-.05,verticalMode='ARRIVAL'},nil,.8)
check(not plan.waitingFastRamp and plan.followedFastRamp and near(plan.desiredV,-.077) and plan.total>=gas.totalTarget,'fresh measured entry follows ramp instead of full deflation')
_,plan=Z.plan(gas,s,entry,{collective=54,pitchDemand=0,desiredV=-1.5,goalY=90,controlTime=s.time-1,verticalMode='ARRIVAL'},nil,.8)
check(plan.waitingFastRamp and plan.total>=gas.totalTarget,'stale same-height diagnostics cannot bypass ramp')
-- Far destination: seek 256 RPM, not the historical nominal airspeed.
-- Hold the pose fixed to test the command policy, not physical dynamics.
s.x=0;s.z=0;s.heading=0;s.pressure=.614;s.vyWorld=0;s.vxWorld=0;s.vzWorld=4;s.speed=4;s.dt=.1
updateRadar(185,110)
local cruise={x=0,z=4000,y=185,heading=0,travel=true,fullCruise=true,cruiseAltitudeHold=true,climbLimit=.5,descentLimit=.5}
local ff=F.new();ff.limit=256;ff.stable=100
local initial,after,out
local checked=V.protect(s,cruise)
check(checked.speedLimit==checked.radarSpeedLimit and checked.forwardStoppingMargin==10,'clear cruise uses actual radar braking envelope without detour padding')
s.speed=1;s.vzWorld=1
updateRadar(185,110)
for j=1,150 do out,after=F.step(ff,s,cruise) end
check(after.cruisePowerFraction==1 and after.cruiseBiasActive and after.appliedMain*C.forwardSign==C.mainMax,'clear route seeks full 256 RPM')
check(out.M1*C.forwardSign==C.mainMax and out.M2*C.forwardSign==C.mainMax,'both main motors reach full RPM when aligned')
check(after.trackingSpeedGoal<after.speedGoal,'tracking leaves stopping-envelope headroom')
-- Extended measured range proves that referenceSpeed is not an implicit cap.
local groups=s.radar.groups
local oldFore=groups.fore.distance
groups.fore.distance=1000
checked=V.protect(s,cruise)
check(checked.speedLimit>C.referenceSpeed,'no nominal speed cap on measured open route')
local limited={};for k,v in pairs(cruise)do limited[k]=v end;limited.speedLimit=2;limited.avoidance=true
check(V.protect(s,limited).speedLimit<=2,'explicit detour speed cap retained')
groups.fore.distance=oldFore
s.speed=after.speedGoal+.1;s.vzWorld=s.speed
_,after=F.step(ff,s,cruise)
check(after.cruiseBias>=0 and after.appliedMain*C.forwardSign<=0,'live overspeed cuts positive cruise thrust without resetting drag compensation')
s.speed=4;s.vzWorld=4;ff.cruiseBias=150
cruise.z=10;_,after=F.step(ff,s,cruise)
check(after.cruiseBias==0 and not after.cruiseBiasActive and after.appliedMain*C.forwardSign<=0,'destination braking never inherits cruise bias')
cruise.z=4000
s.speed=1;s.vzWorld=1;updateRadar(185,110)
contacts.fore_1={kind='terrain',distance=20};s.radar=R.sample(s)
ff.main=C.mainMax*C.forwardSign;ff.appliedMain=ff.main
out,after=F.step(ff,s,cruise)
check(after.radarHold and after.cruisePowerFraction==0 and after.emergencyBrake and after.emergencyBrakeFraction==1,'new obstacle interrupts maximum thrust')
check(after.appliedMain*C.forwardSign<=-250 and out.M1*C.forwardSign<0 and out.M2*C.forwardSign<0,'hazard applies near full counter-thrust immediately')
s.vzWorld=.3;s.speed=.3
_,after=F.step(ff,s,cruise)
check(after.emergencyBrakeFraction>0 and after.emergencyBrakeFraction<1,'counter-thrust tapers near stop')
s.vzWorld=.1;s.speed=.1
_,after=F.step(ff,s,cruise)
check(after.emergencyBrakeFraction==0 and after.appliedMain==0,'brake does not initiate backwards travel')
s.vzWorld=1;s.speed=1
_,after=F.step(ff,s,cruise,{blockDrive=true})
check(after.appliedMain==0,'motor failure blocks counter-thrust')
contacts.fore_1=nil
updateRadar(185,110)
_,after=F.step(ff,s,cruise,{blockDrive=true})
check(after.appliedMain==0 and after.cruisePowerFraction==0,'hardware safety overrides full-power request')
s.speed=0;s.vzWorld=0;s.vyWorld=-.28
local heightHold={x=s.x,z=s.z,y=s.y,heading=s.heading,cruiseAltitudeHold=true,climbLimit=.5,descentLimit=.5}
_,plan=Z.plan(gas,s,heightHold,{collective=54,pitchDemand=0,goalY=s.y,controlTime=s.time},nil,1)
check(plan.fineSettling and near(plan.total,gas.totalTarget+40),'cruise lift reserve uses slow collective offload')
s.vyWorld=-.7;_,plan=Z.plan(gas,s,heightHold,{collective=54,pitchDemand=0,goalY=s.y,controlTime=s.time},nil,1)
check(not plan.fineSettling,'large cruise sink retains normal gas recovery')
-- Complete sea arrival with 3 blocks above Y63, not above seabed Y52.
s.x=0;s.z=0;s.heading=0;s.speed=0;s.vxWorld=0;s.vzWorld=0;s.vyWorld=0;s.tilt=0;s.yawRate=0
updateRadar(185,115)
local ocean=M.new();check(M.start(ocean,{x=0,z=0,heading=0,clearance=3},s),'ocean route')
ocean.phase='ALIGN'
for j=1,10 do updateRadar(185,115);goal=M.step(ocean,s,{ready=true},{collective=48,saturated=false}) end
check(ocean.phase=='DESCEND' and goal.arrivalAligned and near(goal.y,84+C.arrivalControlMargin) and not ocean.arrivalDecisionId,'ocean descent uses water reference')
for j=1,12 do updateRadar(84,14);goal=M.step(ocean,s,{ready=true},{collective=48,saturated=false}) end
check(ocean.phase=='ARRIVED' and near(ocean.arrivalY,84+C.arrivalControlMargin) and near(R.hoverClearance(s),3),'arrive 3 blocks above configured sea level')
print('PASS: '..count..' fixed-build radar assertions.')
