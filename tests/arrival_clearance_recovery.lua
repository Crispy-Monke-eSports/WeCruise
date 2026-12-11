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
