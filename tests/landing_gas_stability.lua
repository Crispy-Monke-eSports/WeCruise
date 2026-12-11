package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local V=require('domination_vertical')
local Z=require('domination_balloons')
local Safety=require('domination_safety')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=433,y=103.077,z=63,time=643.6,positionValid=true,dt=.1,hasPoseInterval=true,
 pressure=.84,vyWorld=-.711,vxWorld=0,vzWorld=0,pitchRate=0,rollRate=0})
H.scan(s,69)
local landing={x=433,z=63,y=89,heading=0,arrivalX=433,arrivalZ=63,arrivalHeading=0,
 arrivalAligned=true,arrivalRequestedY=89,arrivalApprovedY=88.8,arrivalClearance=1,climbLimit=0,descentLimit=.463}
local intent={goal=landing,generation=2,validUntil=s.time+10,revision=1}
local ctx={generation=2,health={},movementAuthorized=true,activeRoute=true}
local function chambers(target,measured)
 local state={totalTarget=target,zones={}}
 for _,key in ipairs(Z.order) do
  local share=Z.zones[key].capacity/Z.capacity
  state.zones[key]={volume=measured*share,commanded=target*share}
 end
 return state
end
local function fast(goal,desired,collective,mode)
 return {desiredV=desired,goalY=goal.y,controlTime=s.time,collective=collective,verticalMode=mode}
end
-- Match the observed final-approach lag: measured volume is well above
-- the previous target. The fast loop can continue its descent; gas waits.
s.vyWorld=-.19
local _,plan=Z.plan(chambers(8166,8495),s,landing,fast(landing,-.46,29,'ARRIVAL'),nil,.75)
assert(plan.descentLagLimited and plan.total==8166 and plan.desiredV<0)
_,plan=Z.plan(chambers(8166,8330),s,landing,fast(landing,-.46,29,'ARRIVAL'),nil,.75)
assert(plan.coordinated and plan.total==8166,'do not extend an existing vent lead larger than the coordinated limit')
_,plan=Z.plan(chambers(8166,8200),s,landing,fast(landing,-.46,29,'ARRIVAL'),nil,.75)
assert(plan.coordinated and plan.total<8166 and plan.total>=8200-C.gasOffloadLead-1e-6)
-- Actual oscillation entry: shallow excess sink and plenty of verified
-- room. No climb target and no translation, but the fast loop arrests.
s.vyWorld=-.77
local rec=Safety.liftRecovery(nil,s,intent,ctx,s.time)
assert(rec and rec.arrestOnly and rec.y==s.y)
for _,stage in ipairs({'TRANSIT','BAND','BRAKE','RETURN'}) do
 ctx.testStage=stage
 landing.testStage=nil
 landing.measurementStage=(stage=='BAND' or stage=='BRAKE') and stage or nil
 local testRec=assert(Safety.liftRecovery(nil,s,intent,ctx,s.time),stage..' suppressed sink recovery')
 assert(testRec.arrestOnly and testRec.y==rec.y)
 ctx.liftRecovery=testRec
 local protected,decision=Safety.new():evaluate(s,intent,ctx,s.time)
 assert(protected.recoveryArrestOnly and not decision.permissions.descend)
 ctx.liftRecovery=nil
end
landing.measurementStage=nil
-- The pulse itself must be current, healthy and present on an authorized goal.
ctx.testStage='POWER_CUT_SHORT'
assert(Safety.liftRecovery(nil,s,intent,ctx,s.time),'a mismatched intent is not a pulse')
landing.testStage='POWER_CUT_SHORT'
assert(not Safety.liftRecovery(nil,s,intent,ctx,s.time),'an authorized pulse keeps its existing behavior')
local pulse=Safety.new():evaluate(s,intent,ctx,s.time)
assert(pulse.testActuation=='POWER_CUT_SHORT')
ctx.health.blockDrive=true
assert(Safety.liftRecovery(nil,s,intent,ctx,s.time),'blocked hardware cannot authorize a pulse')
ctx.health.blockDrive=nil
ctx.holdPending=true
assert(not Safety.liftRecovery(nil,s,intent,ctx,s.time),'pending HÅLL must not authorize recovery')
ctx.holdPending=nil
assert(not Safety.liftRecovery(nil,s,intent,ctx,s.time+11),'expired intent must not authorize recovery')
landing.testStage=nil
ctx.testStage=nil
ctx.liftRecovery=rec
local g,d=Safety.new():evaluate(s,intent,ctx,s.time)
assert(g.recoveryArrestOnly and g.climbLimit==0 and V.goal(s,g)==0)
assert(not d.permissions.translate and not d.permissions.descend and d.permissions.stabilize)
local gas=assert(Safety.gasGoal(s,intent,ctx,s.time))
assert(gas.recoveryFillOnly and gas.recoveryArrestOnly)
assert(not Safety.gasValid(s,intent,intent,gas,ctx,s.time,false))
_,plan=Z.plan(chambers(7650,7800),s,gas,fast(gas,.01,43.5,'ALIGN_HOLD'),nil,.9)
assert(plan.arrestFillLimited and math.abs(plan.total-7800)<.01 and plan.verticalBrake)
-- High collective, missing current observation or real dangerous sink
-- keeps the old emergency refill and climb behaviour.
_,plan=Z.plan(chambers(7650,7800),s,gas,fast(gas,.01,56,'ALIGN_HOLD'),nil,.9)
assert(not plan.arrestFillLimited and plan.total>7800 and plan.verticalBrake)
s.vyWorld=-1.85
rec=V.liftRecovery(rec,s,intent,ctx,s.time)
assert(rec and not rec.arrestOnly and rec.y>s.y)
ctx.liftRecovery=rec
g=Safety.new():evaluate(s,intent,ctx,s.time)
assert(g.climbLimit>0 and V.goal(s,g)>0 and not g.recoveryArrestOnly)
s.vyWorld=-.77
local normal=V.liftRecovery(rec,s,intent,ctx,s.time)
assert(normal and not normal.arrestOnly,'an emergency must not downgrade before the existing recovery dwell')
-- Less than the existing clearance cushion also escalates.
s.y=92;s.time=s.time+.1;H.refresh(s)
local low=V.liftRecovery(nil,s,intent,ctx,s.time)
assert(low and not low.arrestOnly)
-- Reproduce the clipped-collective yaw test: requested 56, delivered 47.
s.y=183.5;s.vyWorld=-.14;s.time=s.time+1;H.refresh(s)
local turn={x=s.x,z=s.z,y=185,heading=170,alignTurn=true,brakeOnly=true,testStage='YAW_AB',climbLimit=.6,descentLimit=.3}
local observed=fast(turn,0,47,'OTHER');observed.requestedCollective=56;observed.collectiveShortfall=9
local state=chambers(11385,11475)
local _,protectedPlan=Z.plan(state,s,turn,observed,{offloadEffort=-9},.75)
assert(protectedPlan.liftDeficitProtected and protectedPlan.total>=state.totalTarget,'clipped collective must never cause net deflation')
for _,key in ipairs(Z.order) do assert(protectedPlan.applied[key]>=state.zones[key].commanded-1e-8) end
-- A vent authorized before the shortfall must lose its lease when
-- the live collective demand is clipped, even before another gas plan.
local hold={x=s.x,z=s.z,y=s.y+.05,heading=0,climbLimit=.6,descentLimit=.3}
local live={goal=hold,generation=2,validUntil=s.time+10,revision=2}
local liveCtx={generation=2,health={},movementAuthorized=true,activeRoute=true}
s.vyWorld=-.08
local liveGoal=assert(Safety.gasGoal(s,live,liveCtx,s.time))
assert(Safety.gasValid(s,live,live,liveGoal,liveCtx,s.time,false))
liveCtx.liftDiagnostic=fast(hold,0,47,'OTHER')
liveCtx.liftDiagnostic.generation=2;liveCtx.liftDiagnostic.collectiveShortfall=9
assert(not Safety.gasValid(s,live,live,liveGoal,liveCtx,s.time,false),'new lift deficit must revoke a pending vent')
assert(Safety.gasValid(s,live,live,liveGoal,liveCtx,s.time,true),'lift deficit does not revoke safe fill')
liveCtx.liftDiagnostic.controlTime=s.time-C.gasControlMaxAge-1
assert(Safety.gasValid(s,live,live,liveGoal,liveCtx,s.time,false),'stale diagnostic is not live authority')
print('PASS: landing gas follows observed fill, mild overspeed arrests without climbing, emergency response unchanged')
