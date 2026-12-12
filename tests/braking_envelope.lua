package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local Collision=require('domination_collision')
local Translation=require('domination_translation')
local Safety=require('domination_safety')
local Engine=require('domination_engine')
local est=require('domination_estimator')
local now=1
local s=H.pose({time=now,y=185,vxWorld=0,vzWorld=4,speed=4,poseValid=true,poseRevision=1,radarRevision=1})
H.scan(s,50)
s.radar.time=now
local normal={time=1,motors={M1={target=64},M2={target=64},T1={target=0}}}
Engine.health=normal;Engine.bearingState={time=now,limited=false};s.braking=Engine.brakingEnvelope(now)
local nominal=s.braking;assert(nominal.main==1 and nominal.side==1)
local target={x=0,z=500,y=185,heading=0,travel=true,fullCruise=true}
local c=Collision.protect(s,target);assert(c.radarSpeedLimit and not c.radarHold)
local function translate(goal)
 local _,_,_,_,_,_,_,_,_,detail=Translation.step({main=0,side=0},s,goal,{},.1,0,true,false,false,false,C.mainMax,false,1)
 return detail
end
local full=translate(c)
local baseETA=P.remaining({dest=target,phase='CRUISE',arrivalHeading=0},s,c,185)
local safety=Safety.new()
local intent={goal=target,generation=1,validUntil=1.5}
local ctx={health={},generation=1,activeRoute=true,movementAuthorized=true}
local _,decision=safety:evaluate(s,intent,ctx,1.1)
assert(Safety.valid(decision,s,1,1.1,{}))
-- Drop the drive ceiling without publishing a new pose or radar scan.
Engine.health={time=1,motors=normal.motors,stressCaps={main=96}}
s.braking=Engine.brakingEnvelope(now)
assert(s.braking.main==96/C.mainMax and P.brakeWeaker(nominal,s.braking))
local limited=Collision.protect(s,target)
assert(limited.radarSpeedLimit<c.radarSpeedLimit)
assert(translate(limited).stoppingDistance>full.stoppingDistance)
assert(P.remaining({dest=target,phase='CRUISE',arrivalHeading=0},s,limited,185)>baseETA)
assert(not Safety.valid(decision,s,1,1.1,{}),'a falling envelope must fence the existing lease with unchanged radar')
local projected=est.new(function() return Engine.brakingEnvelope(now) end)
local first=projected:publishPose(s,now,now)
-- Readback is already charged. Only remaining metered room is available.
Engine.health={time=1,kineticMeasuredAt=1,motors=normal.motors,kinetic={drive={room=32,motors={M1={prior=64,cost=1},M2={prior=64,cost=1}}}}}
s.braking=Engine.brakingEnvelope(now)
assert(s.braking.main==80/C.mainMax)
local later=projected:view();assert(later.braking==s.braking and later.poseRevision==first.poseRevision)
assert(later.performanceRevision>first.performanceRevision and first.braking.main==96/C.mainMax)
Engine.health={time=1,availability={M1=false}};assert(P.brakeUnavailable(Engine.brakingEnvelope(now)))
Engine.health=normal;assert(P.brakeUnavailable(Engine.brakingEnvelope(now+C.healthTimeout+1)))
local env=P.brakingEnvelope({stressCaps={side=48}},nil,false,false)
s.braking=env;assert(P.brake(s,false,'side')<.2*P.brake(s))
-- Signed counterthrust and a loss in a non-minimum direction are visible.
local previous=C.motorEffect.M1.positive
C.motorEffect.M1.positive=.8
local signed=P.brakingEnvelope({},nil,false,false)
assert(signed.directions.fore<signed.directions.aft)
s.braking=signed
assert(P.brake(s,false,'fore')<P.brake(s,false,'aft'))
local unchangedMin=signed.main
C.motorEffect.M1.negative=.9
local weaker=P.brakingEnvelope({},nil,false,false)
assert(weaker.main==unchangedMin and P.brakeWeaker(signed,weaker))
C.motorEffect.M1.positive=previous;C.motorEffect.M1.negative=1
-- A published live health snapshot without a current meter cannot
-- advertise the unconstrained nominal model.
Engine.health={time=1,motors=normal.motors,meters={}}
local unknown=Engine.brakingEnvelope(1)
assert(unknown.quality=='UNAVAILABLE' and unknown.main==0 and unknown.side==0 and P.brakeUnavailable(unknown))
print('Canonical braking: signed cap, kinetic headroom, stale health, safety lease, collision, controller and ETA agree')
