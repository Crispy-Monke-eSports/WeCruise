package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local M=require('domination_mission');local V=require('domination_vertical');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=185,time=1,heading=0,poseValid=true,hasPoseInterval=true,
 pitchRate=0,rollRate=0,vyWorld=0,vxWorld=0,vzWorld=4,speed=4,dt=.1})
H.scan(s,70)
local d={x=0,z=700,heading=0,clearance=10}
local m=M.new();assert(M.start(m,d,s));m.phase='CRUISE';m.effectiveCruiseY=C.cruiseY
M.resume(m,s)
assert(m.phase=='CRUISE' and not m.departBraking,'verified cruise resumes without replaying departure')
m.phase='CRUISE';s.radar.groups.up.ready=false;M.resume(m,s)
assert(m.phase=='DEPART' and m.departBraking,'missing clearance still requires guarded reacquisition')
s.vzWorld=0;s.speed=0;s.y=130;s.time=2;H.refresh(s)
local climb=M.new();assert(M.start(climb,d,s))
climb.effectiveCruiseY=C.cruiseY;climb.departY=C.cruiseY
s.vyWorld=.5;s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=5}
local entry=M.step(climb,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(not entry.climbTransit,'do not switch on a single qualified sample')
s.time=s.time+C.approachEntryDwell+.05;H.refresh(s);s.liftReserve.estimatedAt=s.time
local goal=M.step(climb,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(goal.climbTransit and goal.travel and goal.fullCruise and goal.speedLimit>C.approachDescentSpeed and climb.reserveAvailable,'verified lift permits faster concurrent climb')
s.speed=4;s.vzWorld=4;s.time=s.time+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
local moving=M.step(climb,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(moving.climbTransit and moving.travel and not moving.radarHold,'crossing old two-block limit cannot stop straight climb')
s.liftReserve.headroom=2.1
local limited=V.protect(s,moving)
assert(not limited.radarHold and limited.speedLimit<moving.speedLimit,'falling reserve reduces speed without emergency counterthrust')
s.liftReserve.headroom=5;s.y=C.cruiseY-2;s.vyWorld=.4;s.time=s.time+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
local joined=M.step(climb,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(climb.phase~='DEPART' and joined.travel and joined.fullCruise and not joined.climbTransit,'moving aligned climb joins cruise before exact altitude settling')
s.radar.groups.up.ready=false
assert(V.protect(s,goal).radarHold,'concurrent climb still obeys live ceiling data')
s.vyWorld=0;s.y=185;s.speed=5;s.vzWorld=5;s.time=3;H.refresh(s)
assert(P.approachWindow(s,70)>C.approachDescentDistance,'top of descent accounts for altitude and braking')
s.y=155;s.vyWorld=0;s.speed=0;s.vzWorld=0;s.liftReserve=nil;s.time=3.5;H.refresh(s)
local approach=M.new();assert(M.start(approach,d,s));approach.phase='ALT_HOLD';approach.effectiveCruiseY=185;approach.approachTransitY=120
M.resume(approach,s)
assert(approach.phase=='ALT_HOLD' and approach.approachTransitY==120 and not approach.arrivalAligned)
s.y=100;s.vyWorld=0;s.speed=0;s.vzWorld=0;s.liftReserve=nil;s.time=4;H.refresh(s)
local rolling=M.new();assert(M.start(rolling,d,s));assert(rolling.departY<C.cruiseY,'long clear route must not select unnecessary high cruise')
local fixed=C.dynamicCruiseRolling;C.dynamicCruiseRolling=false
local high=M.new();assert(M.start(high,d,s));assert(high.departY==C.cruiseY,'optional fixed long-route policy selects standard altitude')
C.dynamicCruiseRolling=fixed
s.y=185;s.time=5;H.refresh(s)
local straight={x=0,z=700,y=185,heading=0,travel=true,fullCruise=true}
s.radar.groups.port.distance=5
local protected=V.protect(s,straight)
assert(protected.safetyResult.level=='LIMITED' and protected.safetyResult.axis=='port')
assert(not protected.radarHold and protected.axisLimits.port<protected.axisLimits.starboard
 and protected.axisLimits.fore>protected.axisLimits.port,'side clearance limits only the affected axis during straight travel')
s.vxWorld=2;s.speed=2
local emergency=V.protect(s,straight)
assert(emergency.radarHold and emergency.emergencyBrake and emergency.safetyResult.level=='EMERGENCY' and emergency.safetyResult.axis=='port','actual lateral stopping violation still forces a hold')
s.vxWorld=0;s.speed=0;s.radar.groups.port.ready=false
local missing=V.protect(s,straight)
assert(missing.radarHold and missing.safetyResult.level=='EMERGENCY' and missing.safetyResult.axis=='port','unknown lateral geometry never grants translation')
H.refresh(s);s.radar.groups.port.distance=20
local turn=V.protect(s,{x=s.x,z=s.z,y=s.y,heading=45,alignTurn=true,brakeOnly=true})
assert(turn.radarHold and not turn.emergencyBrake and turn.safetyResult.level=='REPLAN','stationary blocked sweep is a replan, not emergency')
assert(turn.safetyResult.axis=='port' and turn.safetyResult.required>turn.safetyResult.available)
H.refresh(s);s.radar.groups.port.ready=false
local transit={x=s.x,z=s.z,y=s.y-10,heading=s.heading,transitDescent=true,descentLimit=.3}
local blocked=V.protect(s,transit)
assert(blocked.radarHold and blocked.radarDescentBlocked and blocked.descentLimit==0 and not blocked.transitDescent)
local unknown=H.pose({x=0,z=0,y=185,time=6,poseRevision=10,poseValid=true});H.scan(unknown,70)
local departure=M.new();assert(M.start(departure,d,unknown))
P.update(departure,unknown,{ready=true,time=6},{collective=48,saturated=false},63,6)
assert(departure.reserveReason=='LIFT_RESERVE_UNKNOWN' and not departure.reserveReady)
unknown.liftReserve={quality='OBSERVED',estimatedAt=6,headroom=.6}
P.update(departure,unknown,{ready=true,time=6},{collective=47,saturated=false},63,6)
assert(departure.reserveReason=='NO_PROPULSION_RESERVE' and not departure.reserveReady)
unknown.liftReserve.headroom=5
P.update(departure,unknown,{ready=true,time=6},{collective=47,collectiveShortfall=9,saturated=false},63,6)
assert(departure.reserveReason=='COLLECTIVE_UNFULFILLED' and not departure.reserveReady)
unknown.liftReserve={quality='OBSERVED',estimatedAt=6,headroom=5}
P.update(departure,unknown,{ready=true,time=6},{collective=48,saturated=false},63,6)
assert(departure.reserveReason=='DWELL' and departure.reserveAvailable)
local test=H.pose({x=0,z=0,y=133,time=10,heading=0,poseValid=true,hasPoseInterval=true,
 pitchRate=0,rollRate=0,vyWorld=-.8,vxWorld=0,vzWorld=1,speed=1,dt=.1});H.scan(test,70)
local transitGoal={x=0,z=50,y=130.64,heading=0,travel=true,transitDescent=true,speedLimit=2,descentLimit=1.5}
local ctx={generation=1,movementAuthorized=true,activeRoute=true,health={}}
local intent={goal=transitGoal,generation=1,validUntil=11}
local rec=assert(V.liftRecovery(nil,test,intent,ctx,10))
assert(rec.transit and rec.arrestOnly,'mild buffered overspeed is not a climb or global stop')
local arrested=V.liftRecoveryGoal(test,rec,transitGoal)
assert(arrested.travel and not arrested.noTranslate and arrested.y==transitGoal.y and arrested.climbLimit==0 and arrested.descentLimit==0)
test.radar.groups.up.ready=false
local escalated=V.liftRecovery(rec,test,intent,ctx,10)
assert(escalated and not escalated.transit,'missing corridor forces ordinary recovery')
H.refresh(test)
local clear=H.pose({x=0,z=0,y=165,time=12,heading=0,vyWorld=-.84,tilt=.13,rollRate=1.38,pitchRate=0});H.scan(clear,70)
local _,sinkLimit=V.limits(clear,120,false)
assert(sinkLimit>=C.transitSinkMax,'isolated roll-rate spike high above terrain does not force near-ground sink limit')
local _,landingLimit=V.limits(clear,120,true);assert(landingLimit<=C.descentNear,'final landing retains strict rate gate')
local v,a=V.reference(0,0,-.8,.1,true)
assert(v<0 and math.abs(v)<=C.verticalJerk*.01+1e-8)
assert(V.reference(v,a,0,.1,true)==0,'hard descent limit must bypass comfort ramp')
local Z=require('domination_balloons')
local gas={zones={},totalTarget=10000}
for _,k in ipairs(Z.order) do local n=Z.zones[k].capacity/Z.capacity*10000;gas.zones[k]={volume=n,commanded=n,lift=n} end
test.vyWorld=-.1
local diag={controlTime=test.time,goalY=transitGoal.y,verticalMode='OTHER',desiredV=-.2,collective=28}
local _,plan=Z.plan(gas,test,transitGoal,diag,nil,1)
assert(plan.coordinated and gas.totalTarget-plan.total<=C.gasOffloadRate+1e-6,'slow collective offload rather than fast velocity-driven gas')
test.vyWorld=-.5
_,plan=Z.plan(gas,test,transitGoal,diag,plan,1)
assert(plan.total>=gas.totalTarget,'do not vent when sinking faster than shared reference')
-- B11/B12: after losing the transit flag in REALIGN, gas still follows
-- slow collective offload. A stale diagnostic cannot produce a gas step.
local realign={x=test.x,z=test.z,y=test.y,heading=test.heading,brakeOnly=true,verticalCoordinated=true,descentLimit=0,climbLimit=.35}
test.vyWorld=0
local freshDiag={controlTime=test.time,goalY=realign.y,verticalMode='OTHER',desiredV=0,collective=35}
local _,coordinated=Z.plan(gas,test,realign,freshDiag,{offloadEffort=1},1)
assert(coordinated.coordinated and math.abs(coordinated.total-gas.totalTarget)<=math.max(C.gasOffloadRate,C.gasFineRate)+1e-6)
freshDiag.controlTime=test.time-10
local _,stale=Z.plan(gas,test,realign,freshDiag,coordinated,1)
assert(stale.coordinated and stale.total==gas.totalTarget,'stale fast reference must not create new gas demand')
realign.verticalCoordinated=nil
local _,hold=Z.plan(gas,test,realign,freshDiag,stale,1)
assert(not hold.coordinated and not hold.offloadEffort,'operator hold does not inherit cruise offload')
print('PASS: cruise re-entry, concurrent climb, rolling altitude, descent window and signed axis limits')

-- Bounded revision races freeze progress, never grant fresh movement.
local h=H.pose({x=0,z=0,y=185,time=100,heading=0,poseRevision=20,poseValid=true,vyWorld=0,speed=0})
H.scan(h,70);local depart=M.new();assert(M.start(depart,d,h));depart.departY=185
local function step(dt,quality,headroom)
 h.time=h.time+dt;H.refresh(h)
 h.liftReserve={quality=quality,headroom=headroom,estimatedAt=h.time,validUntil=h.time+1}
 return M.step(depart,h,{ready=true,time=h.time},{collective=48,saturated=false},h.time)
end
step(0,'OBSERVED',4.907)
step(3,'OBSERVED',4.907)
step(.1,'RETAINED',2.4535)
assert(not depart.reserveReady and not depart.reserveAvailable and depart.reserveReason=='LIFT_RESERVE_RACE_PAUSED')
local saved=depart.reserveSeconds
step(.8,'RETAINED',2.4535);assert(depart.reserveSeconds==saved)
step(.1,'OBSERVED',4.907)
step(2.1,'OBSERVED',4.907)
assert(depart.reserveReady and depart.phase~='DEPART','parallel settling plus fresh accumulated evidence admits departure')
M.hold(depart,h);assert(not depart.reserveSince and not depart.reservePauseAt)
local motion={x=h.x,z=h.z+100,y=185,heading=0,travel=true,climbTransit=true,speedLimit=2}
h.y=159.58;h.vyWorld=1.75;h.liftReserve={quality='UNKNOWN',estimatedAt=h.time};H.refresh(h)
local limited=V.protect(h,motion)
assert(limited.radarHold and limited.brakeOnly and not limited.emergencyBrake and limited.y==185 and limited.descentLimit==0 and limited.safetyResult.action=='VERTICAL_ONLY')
h.radar.groups.up.ready=false
local danger=V.protect(h,motion);assert(danger.emergencyBrake and danger.radarHold)
print('PASS: departure reserve pause and independent vertical clearance')

-- Long-trip terminal error was almost entirely lateral, not fore/aft.
local F=require('domination_control')
local q=H.pose({x=4999.3003,z=4999.8833,y=130,heading=180,time=50,dt=.1,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vxWorld=0,vzWorld=0})
H.scan(q,70)
local correction={x=5000,z=5000,y=130,heading=180,arrivalX=5000,arrivalZ=5000,arrivalHeading=180,arrivalPrecision=true,arrivalCorrection=true,descentLimit=0,climbLimit=.35}
local qualified=V.protect(q,correction)
assert(qualified.arrivalSideRPM==128 and qualified.speedLimit<=C.arrivalPrecisionSpeed and not qualified.radarHold)
local controller=F.new();local out,diag
for i=1,40 do out,diag=F.step(controller,q,correction,{}) end
assert(math.abs(out.T1)>24 and math.abs(out.T1)<=128,'lateral correction has independent sufficient authority')
q.radar.groups.port.ready=false;assert(not V.protect(q,qualified).arrivalSideRPM,'lost evidence revokes side boost')

-- Return flight: ten terrain-driven altitude increases must not replay DEPART.
local rollingPose=H.pose({x=0,z=0,y=136,time=200,heading=0,poseValid=true,hasPoseInterval=true,
 pitchRate=0,rollRate=0,vyWorld=0,vxWorld=0,vzWorld=7.7,speed=7.7,dt=.1})
H.scan(rollingPose,70)
local route=M.new();assert(M.start(route,{x=0,z=5000,heading=0,clearance=1},rollingPose))
route.phase='ALT_HOLD';route.dynamicCruise=true;route.effectiveCruiseY=115
rollingPose.liftReserve={quality='OBSERVED',estimatedAt=200,headroom=6}
H.scan(rollingPose,100)
local rgoal=M.step(route,rollingPose,{ready=true,time=200},{collective=48,saturated=false},200)
assert(route.phase~='DEPART' and not route.departBraking and route.effectiveCruiseY>115 and rgoal.travel and not rgoal.emergencyBrake,'raised cruise target must not restart departure')
for i=1,5 do
 rollingPose.time=rollingPose.time+.1;rollingPose.vyWorld=.2;H.refresh(rollingPose);rollingPose.liftReserve.estimatedAt=rollingPose.time
 rgoal=M.step(route,rollingPose,{ready=true,time=rollingPose.time},{collective=48,saturated=false},rollingPose.time)
 assert(rgoal.travel and not rgoal.brakeOnly and not route.liftHold,'altitude gap while climbing is not a lift failure')
end
local known=P.approachWindow(rollingPose,40)
rollingPose.brakeUnavailable=true;rollingPose.braking={main=0,side=0,quality='UNAVAILABLE'}
assert(math.abs(P.approachWindow(rollingPose,40)-known)<.0001,'unavailable brake prediction cannot grow approach window to billions of blocks')
print('PASS: rolling altitude raises without departure replay')

-- Overlap is optional: failed qualification is not collision evidence.
local a=H.pose({x=0,z=0,y=165,time=400,heading=0,poseValid=true,hasPoseInterval=true,vyWorld=0,vxWorld=0,vzWorld=.55,speed=.55,dt=.1})
H.scan(a,70);a.motionBounds={speed=.8,fore=.8}
local overlap={x=0,z=.7,y=165,heading=15,alignTurn=true,brakeOnly=true,overlapBrake=true,descentLimit=0}
local result=V.protect(a,overlap)
assert(result.maneuverCoast and result.noTranslate and result.coastHold and not result.emergencyBrake,'missed overlap window coasts instead of emergency braking')
a.brakeUnavailable=true;a.braking={main=0,side=0,quality='UNAVAILABLE'};a.radar.groups.port.ready=false
result=V.protect(a,result);assert(result.maneuverCoast and not result.emergencyBrake and not result.arrivalAligned,'repeated protection cannot promote uncertainty into emergency')
a.brakeUnavailable=nil;a.braking=nil;a.motionBounds=nil;H.scan(a,70)
local reads={};for n,row in pairs(a.radar.readings) do reads[n]={kind=row.kind,raw=row.raw,range=row.range} end
reads.fore_0={kind='terrain',raw=1,range=256};a.radar=require('domination_radar').project(a,reads)
result=V.protect(a,overlap);assert(result.emergencyBrake and result.safetyResult.source=='OBSERVED_CONTACT','actual contact still wins over coast')

-- Live capture 1128.35: selected yaw -.105, half-second window -.115,
-- native-only bound .591; all actual clearance checks must still run.
local capturePose=H.pose({x=999.63666,z=501.48557,y=136.99718,time=1128.35,heading=98.60,poseValid=true,hasPoseInterval=true,tilt=.047,vyWorld=-.165,vxWorld=.132,vzWorld=-.022,speed=.134,yawRate=-.105,dt=.1})
H.scan(capturePose,53);capturePose.poseAngularY=-.105;capturePose.windowAngular={0,-.115,0};capturePose.bodyEvidence={angularAgreement=true};capturePose.motionBounds={speed=.147,yaw=.591,down=.204}
local capGoal={x=1000,z=500,y=137.499,heading=90,localManeuver=true,localTranslation=true,descentLimit=0,climbLimit=.35,speedLimit=.35,precisionDriveLimit=48}
local accepted=V.protect(capturePose,capGoal);assert(accepted.localTranslation and accepted.reverseAuthorized and not accepted.radarHold,'native-only yaw excursion does not interrupt corroborated slow capture')
-- A genuinely fast turn still invalidates the small local maneuver.
capturePose.poseAngularY=.85;capturePose.yawRate=.85;capturePose.windowAngular[2]=.83;capturePose.motionBounds.yaw=.9
assert(V.protect(capturePose,capGoal).radarHold,'confirmed high angular rate remains restricted')
capturePose.poseAngularY=-.105;capturePose.yawRate=-.105;capturePose.windowAngular[2]=-.115;capturePose.motionBounds.yaw=.591
capturePose.radar.groups.fore.distance=1
assert(V.protect(capturePose,capGoal).radarHold,'native outlier qualification does not remove live clearance requirement')
