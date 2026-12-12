-- Resource evidence, route lifetime, service-stop and independent safety.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local M=require('domination_mission');local V=require('domination_vertical')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=0,z=0,y=165,heading=0,time=1,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vyWorld=.01,vxWorld=0,vzWorld=1.55,speed=1.55,dt=.1})
H.scan(s,95)
local m=M.new();assert(M.start(m,{x=0,z=300,heading=-142,clearance=10},s));m.phase='ALT_HOLD';m.effectiveCruiseY=185;m.approachTransitY=require('domination_guidance').approachHeight(s,V.floorY(s),true)
local function step(dt,quality,headroom,reason)
 s.time=s.time+dt;H.refresh(s)
 s.liftReserve={quality=quality,headroom=headroom,estimatedAt=s.time,validUntil=s.time+1,reason=reason}
 return M.step(m,s,{ready=true,time=s.time},{collective=46,saturated=false},s.time)
end
local g=step(0,'OBSERVED',6.248);assert(g.curvedApproach and m.approachCurve,tostring(m.approachCurveAbortReason)..' '..tostring(m.message))
local original=m.approachCurve
-- Actual first failure in be64014: all four read fences conflict and
-- headroom becomes zero while the vessel is moving 1.67 b/s.
s.speed=1.67;s.vzWorld=1.67
local paused=step(.35,'RETAINED',0)
assert(paused.brakeOnly and not paused.emergencyBrake and paused.safetyResult.level=='LIMITED')
assert(m.approachCurve==original and m.approachExecution.mode=='BRAKE')
local race=step(.15,'RETAINED',3.124)
assert(race.brakeOnly and not race.travel and m.approachCurve==original)
local resumed=step(.4,'OBSERVED',6)
assert(resumed.curvedApproach and m.approachCurve==original,'fresh evidence resumes existing path, not four-second replan')
local guard=V.protect(s,g);assert(not guard.radarHold)
s.liftReserve={quality='RETAINED',headroom=0,estimatedAt=s.time,validUntil=s.time+1}
guard=V.protect(s,g)
assert(guard.radarHold and not guard.emergencyBrake and guard.safetyResult.action=='SERVICE_STOP_RESOURCE')
s.radar.groups.port.ready=false;guard=V.protect(s,g)
assert(not guard.emergencyBrake and guard.radarHold,'known zero reserve restricts motion without treating missing radar as danger')
s.speed=0;s.vzWorld=0
-- Repeated known acquisition gaps inhibit motion but do not use up the
-- three physical-failure attempts. Preserve the same curve.
for i=1,5 do
 local paused=step(.15,'UNKNOWN',nil,'JOURNAL_GAP')
 assert(paused.travel and paused.curvedApproach and m.approachCurve==original,'journal gap preserves motion')
 local resumed=step(.15,'OBSERVED',6)
 assert(resumed.curvedApproach and m.approachCurve==original)
end
step(.2,'UNKNOWN',nil);step(.2,'OBSERVED',6)
step(.2,'UNKNOWN',nil)
local fallback=step(.2,'OBSERVED',6)
assert(fallback.curvedApproach and m.approachCurve==original and not m.approachCurveFailed,'unknown evidence cannot consume physical-failure budget')
for i=1,20 do
 local next=step(.1,'OBSERVED',6)
 assert(next.curvedApproach,'normal evidence preserves the same terminal curve')
end
M.hold(m,s);assert(not m.approachExecution and not m.approachCurveFailed)
local motion=require('domination_performance').motionPolicy
local pose={time=1,y=185,speed=0,yawRate=0}
local gap={mode='BRAKE',reason='JOURNAL_GAP',evidenceGap=true}
local failure={mode='BRAKE',reason='LIFT_RESERVE_UNKNOWN'}
local fresh={mode='TRACK',fresh=true,lift={headroom=6}}
local state=motion.advance(nil,pose,gap,false);assert(state.interruptions==0)
pose.time=1.2;state=motion.advance(state,pose,failure,false);assert(state.interruptions==1 and not state.evidenceGap)
pose.time=1.4;state=motion.advance(state,pose,fresh,true);assert(state.totalPaused>.3 and state.budgetPaused>.3)
for i=1,110 do pose.time=pose.time+.1;state=motion.advance(state,pose,fresh,true) end
assert(state.interruptions==0 and state.budgetPaused==0 and state.totalPaused>.3)
pose.time=pose.time+.1;state=motion.advance(state,pose,gap,false)
for i=1,81 do pose.time=pose.time+.1;state=motion.advance(state,pose,gap,false) end
pose.time=pose.time+.1;state=motion.advance(state,pose,fresh,true)
assert(state.mode=='FALLBACK','persistent evidence loss still has a bounded fallback')
print('PASS: persistent curve resource pause, fresh resumption, independent emergency, one-way fallback')
