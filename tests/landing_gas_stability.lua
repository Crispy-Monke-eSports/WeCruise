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
assert(plan.descentLagLimited and plan.total>=8330-C.gasFall*C.gasInterval-1e-6 and plan.total<8166)
-- Actual oscillation entry: shallow excess sink and plenty of verified
-- room. No climb target and no translation, but the fast loop arrests.
s.vyWorld=-.77
local rec=V.liftRecovery(nil,s,intent,ctx,s.time)
assert(rec and rec.arrestOnly and rec.y==s.y)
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
print('PASS: landing gas follows observed fill, mild overspeed arrests without climbing, emergency response unchanged')
