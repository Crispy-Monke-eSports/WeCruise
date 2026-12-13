package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math');local Path=require('domination_approach_path')
local M=require('domination_mission');local V=require('domination_vertical');local H=dofile('tests/fixtures/fixed_flight.lua')
for _,heading in ipairs({-142,-90,-45,45,90,142,180}) do
 local plan=assert(Path.plan({x=0,z=0,heading=0},{x=0,z=150,heading=heading},32))
 local e=Path.sample(plan,plan.length)
 assert(A.norm(e.x,e.z-150)<1e-5 and math.abs(A.angle(e.heading,heading))<1e-5)
 assert(plan.length>=150 and plan.length<390)
 local prior=0
 for i=0,math.floor(plan.length) do
  local q=Path.sample(plan,i)
  local track=Path.track(plan,{x=q.x,z=q.z,speed=1.5})
  assert(plan.progress>=prior and track.crossTrack<.51)
  assert(math.abs(track.curvature)<=1/32+1e-8)
  prior=plan.progress
 end
 assert(plan.progress>=plan.length-1.5)
end
local s=H.pose({x=0,z=0,y=165,time=1,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=0,vxWorld=0,vzWorld=1,speed=1,dt=.1})
H.scan(s,95);s.liftReserve={quality='OBSERVED',estimatedAt=1,headroom=5}
local m=M.new();assert(M.start(m,{x=0,z=300,heading=-142,clearance=10},s));m.phase='ALT_HOLD';m.effectiveCruiseY=185;m.approachTransitY=require('domination_guidance').approachHeight(s,V.floorY(s),true)
local g=M.step(m,s,{ready=true,time=1},{collective=48,saturated=false},1)
assert(g.curvedApproach and g.travel and g.alignTurn and not g.arrivalAligned and g.transitDescent and m.approachCurve, tostring(m.approachCurveAbortReason)..' '..tostring(m.message))
assert(m.approachCurve.finalStraight>=C.approachFinalStraight and m.approachCurve.radius>=32)
local endpoint=Path.sample(m.approachCurve,m.approachCurve.length)
assert(A.norm(endpoint.x,endpoint.z-300)<.001 and math.abs(A.angle(endpoint.heading,-142))<.001 and endpoint.curvature==0)
assert(g.y>=V.floorY(s)+C.dynamicCruiseBuffer)
-- Terrain rises four blocks while the ship is still tracking the curve.
local original=m.approachCurve;local routeId=m.routeV2.id;local legRevision=m.routeV2.legRevision;s.y=g.y-.7;s.time=1.1;H.scan(s,99);s.physics.time=s.time;s.liftReserve.estimatedAt=s.time
local raised=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(raised.curvedApproach and raised.curveClimb and raised.y>g.y+2 and raised.descentLimit==0 and m.approachCurve==original and not m.approachCurveFailed,'terrain correction preserves horizontal plan')
g=raised
s.radar.groups.port.ready=false
local safe=V.protect(s,g)
assert(not safe.radarHold and safe.curvedApproach and safe.travel,'missing side data is advisory on an active route')
local paused=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(paused.travel and paused.curvedApproach and m.approachCurve==original and not m.approachCurveFailed)
assert(m.approachCurveCommitted and (m.approachCurveAttempts or 0)==0,'missing radar is not a failed geometric plan')
s.y=165;s.speed=0;s.vzWorld=0;s.yawRate=0;s.time=2;H.refresh(s);s.liftReserve.estimatedAt=s.time
M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
s.time=2+C.approachCurveRetryDelay+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
-- A lower speed can shrink the planning window behind the current ship.
-- An already committed mission must not requalify against that entry gate.
local originalWindow=C.approachPlanningMax;C.approachPlanningMax=250
local retry=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
C.approachPlanningMax=originalWindow
assert(retry.curvedApproach and m.approachCurve and m.approachCurve==original,'resume existing geometry from a newly verified pose')
for i=1,3 do
 s.time=s.time+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time;s.radar.groups.port.ready=false
 local p=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
 assert(p.travel and p.curvedApproach and m.approachCurve==original and not m.approachCurveFailed and (m.approachCurveAttempts or 0)==0,'temporary qualification gap does not stop '..i)
 s.time=s.time+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
 M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
 s.time=s.time+C.approachCurveRetryDelay+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
 local resumed=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
 assert(resumed.curvedApproach and m.approachCurve==original and m.approachCurveCommitted and m.routeV2.id==routeId and m.routeV2.legRevision==legRevision,'reacquire committed approach without changing route '..i)
end
-- A revision-qualified retained reserve is allowed only on this already
-- active curve; do not lower altitude or request a new acceleration.
local activeBefore=m.approachCurve
s.speed=1;s.vzWorld=1;s.time=s.time+.1;H.refresh(s)
s.liftReserve={quality='RETAINED',estimatedAt=s.time-.5,validUntil=s.time+.75,headroom=2.1}
local retained=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(retained.curvedApproach and m.approachCurve==activeBefore and not retained.transitDescent and retained.descentLimit==0
 and retained.approachSpeedTarget<=s.speed,'temporary race preserves active curve without additional authority')
local fresh=M.new();assert(M.start(fresh,{x=0,z=300,heading=-142,clearance=10},s));fresh.phase='ALT_HOLD';fresh.effectiveCruiseY=185
assert(not require('domination_guidance').navigate(M,fresh,s,{ready=true}).curvedApproach,'retained reserve cannot start new curve')
s.speed=0;s.vzWorld=0;s.time=s.time+.1;H.refresh(s);s.liftReserve={quality='OBSERVED',estimatedAt=s.time,headroom=5}
local resumed=M.step(m,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(resumed.curvedApproach and m.approachCurve==activeBefore,'normal evidence resumes without replan')
local oldHeight=m.approachTransitY
assert(oldHeight<165,'temporary pause altitude is not a permanent transit goal')
local faster=Path.arcSpeed(40,math.rad(5),C.approachCurveMaxSpeed)
local slower=Path.arcSpeed(40,math.rad(2),C.approachCurveMaxSpeed)
assert(faster>slower and faster<=C.approachCurveMaxSpeed)
assert(Path.speedAt(m.approachCurve,m.approachCurve.length,C.approachCurveMaxSpeed,.05,.4,3)==0)
H.refresh(s);s.time=1;s.liftReserve.estimatedAt=1;s.y=165;s.speed=4;s.vzWorld=4;H.refresh(s)
local level=M.new();assert(M.start(level,{x=0,z=360,heading=-142,clearance=10},s));level.phase='ALT_HOLD';level.effectiveCruiseY=165
local entry=M.step(level,s,{ready=true,time=1},{collective=48,saturated=false},1)
assert(entry.travel and entry.curvedApproach and level.approachCurve,'plan turn at cruise speed rather than repeatedly triggering braking')
assert(entry.approachSpeedTarget>C.approachDescentSpeed,'broad early path retains useful entry speed')
assert(level.approachCurve.blends and #level.approachCurve.blends>0 and level.approachCurve.geometryRadius>32)
for _,v in ipairs(level.approachCurve.blends) do
 for _,x in ipairs({v.first,v.last}) do
  local a,b=Path.sample(level.approachCurve,x-.00001),Path.sample(level.approachCurve,x+.00001)
  assert(A.norm(a.x-b.x,a.z-b.z)<.001 and math.abs(A.angle(a.heading,b.heading))<.001 and math.abs(a.curvature-b.curvature)<.001,'geometric transitions match tangent and curvature')
 end
end
-- B04: the ship is moving almost entirely forward, not toward the port
-- contact. A clear static side corridor must not inherit the full forward
-- stopping distance. A real lateral or missing-contact hazard still stops.
local sample=H.pose({x=0,z=0,y=165,time=20,heading=0,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=0,vxWorld=.068,vzWorld=3.17,speed=3.17,dt=.1})
H.scan(sample,70);sample.liftReserve={quality='OBSERVED',estimatedAt=20,headroom=7}
local proposal={x=0,z=300,y=165,heading=0,travel=true,alignTurn=true,curvedApproach=true,
 approachRemaining=300,approachCurvature=1/128,approachRadius=128,approachEndX=0,approachEndZ=300,approachSampleX=0,approachSampleZ=0,approachSpeedTarget=3}
sample.radar.groups.port.distance=96.30+sample.speed*.5
local sideSafe=V.protect(sample,proposal)
assert(not sideSafe.radarHold and sideSafe.sweepMargins.port.required<96.30,'signed stopping preserves safe forward curve')
sample.vxWorld=2;sample.vzWorld=2.46
assert(V.protect(sample,proposal).radarHold,'real sideways momentum still requires stopping margin')
sample.vxWorld=.068;sample.vzWorld=3.17;sample.radar.groups.port.ready=false
assert(V.protect(sample,proposal).radarHold,'unknown side is not permission')
-- A tracking displacement in open air is a soft planning error.
local originalLevel=level.approachCurve;s.x=s.x+12;s.time=1.2;H.refresh(s);s.liftReserve.estimatedAt=s.time
local rolling=M.step(level,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
assert(not rolling.emergencyBrake and (rolling.curvedApproach and level.approachCurve~=originalLevel or rolling.brakeOnly),'clear tracking mismatch must not request emergency braking')
-- Reproduce the actual failed terminal pose from cea91f5. Do not turn
-- 77 degrees toward the target and then back to the required heading.
local near=H.pose({x=431.17,z=62.27,y=161.06,time=10,heading=14.03,speed=.19,vxWorld=.05,vzWorld=.18,vyWorld=0,yawRate=.2,dt=.1,poseValid=true,hasPoseInterval=true})
H.scan(near,70);near.liftReserve={quality='OBSERVED',estimatedAt=10,headroom=5}
local terminal=M.new();assert(M.start(terminal,{x=433,z=63,heading=0,clearance=1},near))
terminal.phase='ALIGN';terminal.approachCapture=true;terminal.approachCaptureSince=10;terminal.approachCaptureY=near.y
local capture=M.step(terminal,near,{ready=true,time=10},{collective=48,saturated=false},10)
assert(capture.localTranslation and capture.heading==0 and terminal.phase=='ALIGN' and not capture.radarHold and not capture.arrivalAligned,'terminal capture preserves the final heading')
print('PASS: forward-only terminal path, tangent heading, bounded curvature and live corridor revocation')

-- Open corridor: proactively cap a curve's reference before the live
-- stopping envelope is exhausted. A real missing beam still revokes motion.
local motion=H.pose({x=0,z=0,y=165,time=30,heading=0,poseValid=true,hasPoseInterval=true,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=0,vxWorld=0,vzWorld=3,speed=3,dt=.1})
H.scan(motion,70);motion.liftReserve={quality='OBSERVED',estimatedAt=30,headroom=7}
local route={x=0,z=300,y=165,heading=0,travel=true,alignTurn=true,curvedApproach=true,approachRemaining=300,approachCurvature=0,approachRadius=128,approachEndX=0,approachEndZ=300,approachSampleX=0,approachSampleZ=0,approachSpeedTarget=8}
motion.radar.groups.fore.distance=100
local predicted=V.protect(motion,route)
assert(not predicted.radarHold and predicted.sweepSpeedLimit and predicted.approachSpeedTarget<8 and predicted.approachSpeedTarget>0,'planned speed must respect future sweep before an emergency')
motion.radar.groups.fore.ready=false
assert(V.protect(motion,route).radarHold,'missing evidence must still stop motion')
print('PASS: predictive curve speed and unchanged missing-evidence protection')

-- A lateral drift toward the outside of a curve is corrected before it
-- reaches the cross-track limit, without requiring a new route.
local driftPlan=assert(Path.plan({x=0,z=0,heading=0},{x=0,z=200,heading=0},32))
local at=Path.sample(driftPlan,20);driftPlan.progress=20
local stableTrack=Path.track(driftPlan,{x=at.x+1,z=at.z,speed=3,vxWorld=0,vzWorld=3})
local driftTrack=Path.track(driftPlan,{x=at.x+1,z=at.z,speed=3,vxWorld=1,vzWorld=3})
assert(A.angle(driftTrack.heading,stableTrack.heading)<0,'outward lateral momentum receives earlier corrective yaw')
-- Replanning budget measures repeated failures in the same part of a path,
-- not a fixed lifetime count for a route that continues to make progress.
local p=level.approachCurve
if p and p.length>80 then
 local q=Path.sample(p,50);p.progress=50;s.x,s.z,s.heading=q.x,q.z,q.heading;s.speed=2;s.time=s.time+.1;H.refresh(s);s.liftReserve.estimatedAt=s.time
 level.approachCurveAttempts=C.approachCurveRetries-1
 local progress=M.step(level,s,{ready=true,time=s.time},{collective=48,saturated=false},s.time)
 assert(progress.travel and not progress.emergencyBrake and level.approachCurveAttempts==0,'successful tracking renews replan budget')
end

-- Missing interval estimate must not set the curve's planned velocity to zero.
local P=require('domination_performance')
local gapPose=H.pose({x=0,z=0,y=170,time=500,heading=0,poseValid=true,hasPoseInterval=true})
local priorRPM,priorYaw=P.approachMainRPM(gapPose),P.approachYawRate(gapPose)
gapPose.brakeUnavailable=true;gapPose.braking={main=0,side=0,quality='UNAVAILABLE'}
assert(P.approachMainRPM(gapPose)==priorRPM and P.approachYawRate(gapPose)==priorYaw and priorYaw>0,'unavailable prediction does not erase nominal curve authority')
gapPose.brakeUnavailable=false;gapPose.braking={main=.25,side=1,quality='INTERVAL_ESTIMATED'}
assert(P.approachMainRPM(gapPose)<priorRPM and P.approachYawRate(gapPose)<priorYaw,'observed reduced capacity still limits path reference')
