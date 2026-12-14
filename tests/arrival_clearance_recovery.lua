package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local L=require('domination_arrival')
local V=require('domination_vertical')
local Z=require('domination_balloons')
local Safety=require('domination_safety')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=433,y=95,z=63,time=255.9,heading=0,poseValid=true,hasPoseInterval=true,
 vyWorld=0,pitchRate=0,rollRate=0,vxWorld=0,vzWorld=0,poseRevision=1,sensorRevision=1})
H.scan(s,70)
local target={x=433,z=63,clearance=1}
local a=L.assess(s,target,0,s.time)
assert(a.assessmentStatus=='SAFE')
local y=a.approvedArrivalY+C.arrivalControlMargin
local request={x=433,z=63,y=y,heading=0,arrivalX=433,arrivalZ=63,arrivalHeading=0,
 arrivalAligned=true,arrivalRequestedY=y,arrivalClearance=1,climbLimit=0,descentLimit=.3}
local ctx={generation=1,health={},movementAuthorized=true,activeRoute=true}
local intent={goal=request,generation=1,validUntil=s.time+5}
local preceding=assert(Safety.gasGoal(s,intent,ctx,s.time))
assert(preceding.descentLimit>0)
assert(Safety.gasValid(s,intent,intent,preceding,ctx,s.time,false))
local function move(dy,vy)
 s.y=a.approvedArrivalY+dy;s.vyWorld=vy;s.time=s.time+.1
 s.poseRevision=s.poseRevision+1;s.sensorRevision=s.sensorRevision+1;H.refresh(s)
end
local function gasState()
 local out={totalTarget=6728,zones={}};local volumes={FORE=2530,AFT=2598,MID_A=800,MID_B=800}
 for _,key in ipairs(Z.order) do out.zones[key]={volume=volumes[key]+15,commanded=volumes[key]} end
 return out
end
-- First reproduce the actual conflict: under a one-block target, still
-- sinking slowly, collective below neutral despite positive velocity demand.
move(-.30,-.0676)
local gas=assert(Safety.gasGoal(s,intent,ctx,s.time))
local fast={verticalMode='ARRIVAL',goalY=gas.y,controlTime=s.time,desiredV=.078,collective=46}
local state=gasState()
local targets,plan=Z.plan(state,s,gas,fast,nil,.75)
assert(plan.total>state.totalTarget,'gas must support the requested climb, not continue venting')
assert(gas.arrivalClearanceRecovery and gas.descentLimit==0 and V.goal(s,gas)>0)
assert(plan.restoringClearance and plan.arrivalGasHold and not plan.fineSettling)
for _,n in ipairs(Z.order) do assert(plan.applied[n]>=state.zones[n].commanded and plan.applied[n]<=Z.zones[n].capacity) end
assert(next(targets) and not Safety.gasValid(s,intent,intent,preceding,ctx,s.time,false))
assert(Safety.gasValid(s,intent,intent,gas,ctx,s.time,true))
-- At the buffered target, braking during even a very slow sink may
-- already be needed. It still must not cause gas to move down.
move(C.arrivalControlMargin-.02,-.08)
gas=assert(Safety.gasGoal(s,intent,ctx,s.time))
assert(gas.arrivalBraking and not gas.arrivalClearanceRecovery)
_,plan=Z.plan(state,s,gas,{goalY=gas.y,verticalMode='ARRIVAL',controlTime=s.time,collective=45,desiredV=0},nil,.75)
assert(plan.arrivalGasHold and plan.total>=state.totalTarget)
-- Lost overhead clearance cannot be bypassed by a previously valid fill.
move(-.3,-.0676)
gas=assert(Safety.gasGoal(s,intent,ctx,s.time))
s.radar.groups.up.distance=0
local blocked=Safety.gasGoal(s,intent,ctx,s.time)
assert(not blocked,'unsafe corrected roof clearance revokes the entire arrival gas lease')
local protected=V.protect(s,intent.goal)
assert(protected.radarClimbBlocked and protected.radarDescentBlocked and not protected.arrivalAligned)
assert(not Safety.gasValid(s,intent,intent,gas,ctx,s.time,false))
assert(not Safety.gasValid(s,intent,intent,gas,ctx,s.time,true))
-- Corrected group clearance, not raw row.clearance, must govern SAFE.
H.scan(s,70);s.radar.groups.port.distance=C.arrivalHullClearance+.05
s.radar.x=s.x-.10
assert(L.assess(s,target,0,s.time).assessmentStatus~='SAFE')
ctx.holdPending=true
assert(not Safety.gasGoal(s,intent,ctx,s.time) and not Safety.gasValid(s,intent,intent,gas,ctx,s.time,true))
print('PASS: end-to-end arrival clearance gas interlock, delayed vent revoked, ceiling and HOLD still win')

-- 2026-12-13 parked drift: a target just behind and to the side
-- must not cause a 130-degree REALIGN near the base.
local M=require('domination_mission')
local q=H.pose({x=434.05,z=64.0,y=96.5,heading=0,time=300,poseValid=true,hasPoseInterval=true,
 pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,vxWorld=0,vzWorld=0,vyWorld=0,speed=0,dt=.1})
H.scan(q,70)
local mission=M.new();assert(M.start(mission,{x=433,z=63,heading=0,clearance=1},q))
mission.phase='ARRIVED';mission.arrivedAt=200;mission.savedArrived=true
local goal=M.step(mission,q,{ready=true,time=q.time},{collective=48,saturated=false},q.time)
assert(mission.returning and mission.phase=='ALIGN' and goal.localTranslation and goal.reverseAuthorized and goal.heading==0,
 'near parked displacement uses body-axis translation, not REALIGN')
assert(goal.x==433 and goal.z==63 and not goal.alignTurn and not goal.emergencyBrake)
q.radar.groups.starboard.distance=0
goal=M.step(mission,q,{ready=true,time=q.time},{collective=48,saturated=false},q.time)
assert(not goal.travel and not goal.localTranslation and goal.rotationBlocked,'blocked local correction never switches to a route turn')
q.x=433.05;q.z=63.05;q.time=q.time+.1;H.refresh(q)
goal=M.step(mission,q,{ready=true,time=q.time},{collective=48,saturated=false},q.time)
assert(mission.phase~='REALIGN' and not goal.localTranslation and goal.heading==0,'settled local correction returns to final arrival')
print('PASS: parked displacement correction retains docking heading')

-- At t755.45 the hull had 3.32 blocks on starboard and practically
-- zero lateral velocity. A horizontal travel margin cannot forbid an
-- independently assessed vertical arrival.
local p=H.pose({x=433.0574,z=63.3269,y=95,time=755.45,heading=.0185,poseValid=true,hasPoseInterval=true,vyWorld=-.04,vxWorld=0,vzWorld=.0082,speed=.0082,yawRate=.00034,tilt=.036})
H.scan(p,70);p.radar.groups.starboard.distance=3.32
local a=L.assess(p,target,0,p.time);assert(a.assessmentStatus=='SAFE',a.reason)
local g={x=433,z=63,y=a.approvedArrivalY+C.arrivalControlMargin,heading=0,arrivalX=433,arrivalZ=63,arrivalHeading=0,arrivalAligned=true,arrivalPrecision=true,arrivalRequestedY=a.approvedArrivalY+C.arrivalControlMargin,arrivalClearance=1,climbLimit=0,descentLimit=.18}
local safe=V.protect(p,g)
assert(safe.arrivalVerticalOnly and safe.arrivalAligned and safe.noTranslate and safe.descentLimit>0 and not safe.emergencyBrake,'horizontal stand-off cannot restart verified vertical arrival')
local again=V.protect(p,safe);assert(again.arrivalVerticalOnly and again.descentLimit>0,'fast guard preserves independent descent')
local intent={goal=g,generation=1,validUntil=p.time+2}
local ctx={generation=1,health={capabilityAvailable=false,capabilityReason='SOURCE_OR_TOPOLOGY'},movementAuthorized=true,activeRoute=true}
p.brakeUnavailable=true;p.braking={main=0,side=0,quality='UNAVAILABLE'}
safe,decision=Safety.new():evaluate(p,intent,ctx,p.time)
assert(safe.arrivalAligned and safe.arrivalVerticalOnly and decision.permissions.descend and not decision.permissions.translate and not decision.arrivalLost and not safe.emergencyBrake,'estimate gap does not revoke verified stationary descent')
assert(Safety.gasGoal(p,intent,ctx,p.time).arrivalVerticalOnly)
local prior=safe;p.speed=.15;p.vzWorld=.15
assert(not V.protect(p,prior).arrivalAligned,'vertical-only lease revoked if motion exceeds its bound')
p.speed=.0082;p.vzWorld=.0082
ctx.health.blockDrive=true;assert(not Safety.gasGoal(p,intent,ctx,p.time),'real drive fault still inhibits gas authority');ctx.health.blockDrive=nil
p.radar.groups.up.distance=0
safe=V.protect(p,g);assert(not safe.arrivalAligned and safe.radarClimbBlocked and safe.descentLimit==0,'actual roof conflict still revokes descent')
H.scan(p,70);p.radar.groups.starboard.distance=.5
safe=V.protect(p,g);assert(not safe.arrivalAligned and safe.descentLimit==0,'unsafe hull clearance still revokes descent')
print('PASS: independently assessed vertical arrival survives horizontal stand-off and missing brake estimate')
