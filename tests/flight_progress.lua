package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local F=require('domination_flight_manager')
local M=require('domination_mission')
local V=require('domination_vertical')
local L=require('domination_arrival')
local Z=require('domination_balloons')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s=H.pose({x=433.8,y=94,z=63,time=1,heading=0,poseValid=true,hasPoseInterval=true,
 vyWorld=0,vxWorld=0,vzWorld=0,pitchRate=0,rollRate=0})
H.scan(s,70)
local d={x=433,z=63,clearance=1,heading=0}
local a=L.assess(s,d,0,s.time)
assert(a.assessmentStatus=='SAFE')
s.y=a.approvedArrivalY-.45;H.refresh(s)
local m=M.new()
assert(M.start(m,d,s));assert(m.phase=='ALIGN','sub-block route must not climb to cruise')
m.flightId='near-ground';m.phase='ALIGN';m.arrivalCorrectionY=a.approvedArrivalY
local flight=F.new(m)
flight.bootResume=false
local g=flight:step(s,{ready=true,time=s.time},{collective=46},s.time)
assert(g.arrivalRecovery and g.arrivalClearanceRecovery and g.brakeOnly and g.rotationBlocked)
assert(g.y>s.y and g.descentLimit==0 and V.goal(s,g)>0)
local state={totalTarget=6728,zones={}};local volumes={FORE=2530,AFT=2598,MID_A=800,MID_B=800}
for _,key in ipairs(Z.order) do state.zones[key]={volume=volumes[key]+15,commanded=volumes[key]} end
local _,plan=Z.plan(state,s,g,{goalY=g.y,collective=45,controlTime=s.time,verticalMode='OTHER',desiredV=0},nil,.75)
assert(plan.arrivalGasHold and plan.total>state.totalTarget,'approach recovery and gas cannot fight each other')

-- Controlled Draft phases, real Flight Manager: alternating labels do not
-- reset a stalled arrival. Ordinary measurable progress does.
local original=M.step
M.step=function(draft,pose)
 draft.phase=pose.testPhase or (math.floor(pose.time)%2==0 and 'ALIGN' or 'DESCEND')
 draft.arrivalBlocker='POSITION_CORRECTION'
 return {x=d.x,y=128,z=d.z,heading=0,descentLimit=0,climbLimit=.35}
end
local function testFlight(id)
 local draft=M.new()
 assert(M.start(draft,d,s));draft.flightId=id;draft.phase='ALIGN'
 local f=F.new(draft);f.bootResume=false;return f
end
s.x=435;s.y=128;s.time=1
local blocked=testFlight('stuck')
local gen=blocked.generation
for t=1,120.5,.5 do
 s.time=t;local _,stalled=blocked:step(s,nil,nil,s.time);assert(not stalled)
end
s.time=121
local stop,stalled=blocked:step(s,nil,nil,s.time)
assert(stalled and stalled.flightId=='stuck' and stalled.reason=='POSITION_CORRECTION')
assert(not blocked:contract().movementAuthorized and blocked.generation>gen and blocked:view().phase=='FAULT' and blocked.faultLatched and blocked:view().suspended)
assert(stop.brakeOnly and stop.rotationBlocked and stop.descentLimit==0)
s.time=1;s.x=438
local creeping=testFlight('slow-but-moving')
for t=1,300,.5 do
 s.time=t;s.x=438-.008*t
 local _,stalled=creeping:step(s,nil,nil,s.time);assert(not stalled,'measurable progress must reset the deadline')
end
assert(creeping:contract().movementAuthorized)
-- Arrive after a long, legitimate climb without charging it to the old
-- ALIGN clock. The old 30 seconds must still count after resuming ALIGN.
s.x=435
local resumed=testFlight('climb-between-approaches')
local function run(f,phase,first,last)
 s.testPhase=phase
 for t=first,last,.5 do
  s.time=t
  if phase=='DEPART' then s.y=50+t*.5 else s.y=128 end
  local _,failure=f:step(s,nil,nil,s.time);assert(not failure,'inactive time counted toward '..phase)
 end
end
run(resumed,'ALIGN',1,31)
run(resumed,'DEPART',31.5,169.5)
run(resumed,'ALIGN',170,259.5)
s.time=260
local _,resumedStall=resumed:step(s,nil,nil,s.time)
assert(resumedStall and resumedStall.seconds==120,'resuming must preserve active stall time')
local gap=testFlight('recovery-gap')
run(gap,'ALIGN',1,31)
gap:beginRecovery()
run(gap,'ALIGN',400,489.5)
s.time=490
local _,gapStall=gap:step(s,nil,nil,s.time)
assert(gapStall and gapStall.seconds==120,'sensor recovery must pause rather than reset the clock')
local missed=testFlight('missing-observations')
run(missed,'ALIGN',1,31)
run(missed,'ALIGN',400,489.5)
s.time=490
local _,missedStall=missed:step(s,nil,nil,s.time)
assert(missedStall and missedStall.seconds==120,'unobserved gaps must not count')
-- Coarse progress increments cannot be met at a safe settled destination.
s.x=d.x+.02;s.z=d.z;s.y=128;s.heading=0;s.speed=0;s.tilt=0;s.time=1
M.step=function(draft,pose)
 draft.phase='DESCEND';draft.arrivalAssessment={assessmentStatus='SAFE'};draft.arrivalBlocker='ARRIVAL_DWELL'
 return {x=d.x,y=128,z=d.z,heading=0,arrivalAligned=true}
end
local settling=testFlight('settling')
for t=1,151,.5 do
 s.time=t;local _,stalled=settling:step(s,nil,nil,s.time);assert(not stalled)
end
assert(settling:view().arrivalNotSettled and settling:contract().movementAuthorized and settling:view().phase=='DESCEND')
local excessiveSink=testFlight('excessive-sink')
s.vyWorld=-.2
local sinkStall
for t=1,121,.5 do s.time=t;local _,stalled=excessiveSink:step(s,nil,nil,s.time);sinkStall=stalled or sinkStall end
assert(sinkStall and not excessiveSink:contract().movementAuthorized,'vertical instability must not qualify for grace')
s.vyWorld=0
local finalStall
for t=151.5,301,.5 do s.time=t;local _,stalled=settling:step(s,nil,nil,s.time);finalStall=stalled or finalStall end
assert(finalStall and finalStall.reason=='ARRIVAL_NOT_SETTLED' and not settling:contract().movementAuthorized,'safe but unresolved settling is bounded')
M.step=original
print('PASS: low-clearance positioning climbs before translating, stalled arrival pauses, real progress stays authorized')

-- A final maneuver waiting on a missing estimate cannot time out into
-- a latched emergency simply because the estimate remains unavailable.
s.x=d.x+.8;s.y=128;s.time=1;s.brakeUnavailable=true
local uncertain=testFlight('precision-estimate-gap')
M.step=function(draft,pose)
 draft.phase='ALIGN';draft.arrivalBlocker='POSITION_CORRECTION'
 return {x=pose.x,y=pose.y,z=pose.z,heading=pose.heading,maneuverCoast=true,coastHold=true,noTranslate=true,brakeOnly=true,radarHoldReason='BRAKE_UNAVAILABLE',descentLimit=0}
end
for t=1,301,.5 do s.time=t;local _,failure=uncertain:step(s,nil,nil,t);assert(not failure and uncertain:contract().movementAuthorized) end
assert(not uncertain.faultLatched)
M.step=original;s.brakeUnavailable=nil
