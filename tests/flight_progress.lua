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
assert(M.start(m,d,s));m.flightId='near-ground';m.phase='ALIGN';m.arrivalCorrectionY=a.approvedArrivalY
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
 draft.phase=math.floor(pose.time)%2==0 and 'ALIGN' or 'DESCEND'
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
for t=1,120 do
 s.time=t;local _,stalled=blocked:step(s,nil,nil,s.time);assert(not stalled)
end
s.time=121
local stop,stalled=blocked:step(s,nil,nil,s.time)
assert(stalled and stalled.flightId=='stuck' and stalled.reason=='POSITION_CORRECTION')
assert(not blocked:contract().movementAuthorized and blocked.generation>gen and blocked:view().phase=='HOLD')
assert(stop.brakeOnly and stop.rotationBlocked and stop.descentLimit==0)
s.time=1;s.x=438
local creeping=testFlight('slow-but-moving')
for t=1,300 do
 s.time=t;s.x=438-.008*t
 local _,stalled=creeping:step(s,nil,nil,s.time);assert(not stalled,'measurable progress must reset the deadline')
end
assert(creeping:contract().movementAuthorized)
M.step=original
print('PASS: low-clearance positioning climbs before translating, stalled arrival pauses, real progress stays authorized')
