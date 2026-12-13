-- Captain's Minecraft transport policy: only observed contact can
-- demand collision counterthrust. Missing evidence is advisory.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local V=require('domination_vertical');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua');local F=require('domination_control')
local s=H.pose({x=0,z=0,y=185,heading=0,time=10,speed=7.5,vzWorld=7.5,vxWorld=0,vyWorld=0,pitch=0,roll=0,pitchRate=0,rollRate=0,rate=0,dt=.1,poseValid=true,hasPoseInterval=true})
H.scan(s,70)
local g={x=0,z=5000,y=185,heading=0,travel=true,fullCruise=true,radarAdvisory=true}
local function clear(goal)
 local checked=V.protect(s,goal)
 assert(checked.travel and not checked.radarHold and not checked.emergencyBrake)
 return checked
end
clear(g)
s.motionBounds={speed=29.85,fore=29.85,aft=0,port=0,starboard=0,up=0,down=0};clear(g)
s.radar.groups.port.ready=false;s.radar.groups.up.ready=false;clear(g)
s.radar=nil;s.brakeUnavailable=true;s.braking={main=0,side=0,quality='UNAVAILABLE'};local checked=clear(g)
local ctl=F.new();ctl.limit=C.mainMax;ctl.stable=20;ctl.main=C.forwardSign*C.mainMax
local out,diag=F.step(ctl,s,checked,{})
assert(not diag.emergencyBrake and out.M1*C.forwardSign>0 and out.M2*C.forwardSign>0,'uncertain radar/braking estimate continues cruise')
assert(P.advisoryCapability(checked,{capabilityReason='JOURNAL_GAP'}))
assert(P.advisoryCapability(checked,{capabilityReason='SOURCE_OR_TOPOLOGY'}),'prediction loss is not a confirmed drive failure')
assert(not P.advisoryCapability(checked,{capabilityReason='SOURCE_OR_TOPOLOGY',blockDrive=true}))
assert(not P.advisoryCapability(checked,{capabilityReason='SOURCE_OR_TOPOLOGY',gyroFault=true}))
s.liftReserve={quality='ESTIMATED',estimatedAt=s.time,headroom=0}
local curved={x=0,z=5000,y=185,heading=0,travel=true,curvedApproach=true,radarAdvisory=true}
assert(clear(curved).travel and P.motionPolicy.reserve(s,true).mode=='TRACK','stable estimated zero is not a measured lift failure')
s.vyWorld=-.5;assert(V.protect(s,curved).radarHold,'sinking with zero predicted reserve remains restricted');s.vyWorld=0;s.liftReserve=nil
s.brakeUnavailable=nil;s.braking=nil;s.motionBounds=nil;H.scan(s,70)
local readings={}
for n,row in pairs(s.radar.readings) do readings[n]={kind=row.kind,raw=row.raw,range=row.range} end
readings.fore_0={kind='terrain',raw=30,range=256}
s.radar=require('domination_radar').project(s,readings)
local danger=V.protect(s,g);assert(danger.radarHold and danger.emergencyBrake and danger.safetyResult.source=='OBSERVED_CONTACT','real obstacle in stopping corridor')
local Safety=require('domination_safety');local supervisor=Safety.new()
local ctx={generation=1,faultLatched=true,faultContact=true,health={}}
local latched,decision=supervisor:evaluate(s,nil,ctx,s.time)
assert(latched.emergencyBrake and decision.permissions.brake and not decision.permissions.translate,'contact braking continues while emergency stop is latched')
s.speed=0;s.vzWorld=0;readings.fore_0={kind='ship',raw=15,range=256};s.radar=require('domination_radar').project(s,readings)
local close=V.protect(s,g);assert(close.radarHold and not close.emergencyBrake,'close stationary contact inhibits thrust without braking')
s.speed=7.5;s.vzWorld=7.5;H.scan(s,70);clear(g)
latched,decision=supervisor:evaluate(s,nil,ctx,s.time)
assert(latched.noTranslate and not decision.permissions.translate,'cleared contact does not restore movement authority')
-- Destination regulation coasts rather than requesting reverse motors.
g.z=20;out,diag=F.step(ctl,s,V.protect(s,g),{})
assert(out.M1*C.forwardSign>=0 and out.M2*C.forwardSign>=0 and not diag.emergencyBrake)
print('PASS: advisory cruise, uncertainty, confirmed contact and no terminal service reversal')
