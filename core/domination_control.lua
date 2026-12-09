-- Coordinates regulator submodules; sole final seven-motor allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local V=require('domination_vertical');local Mix=require('domination_mixer')
local Attitude=require('domination_attitude');local Vertical=require('domination_vertical_regulator')
local Throttle=require('domination_throttle');local Translation=require('domination_translation');local Yaw=require('domination_yaw')
local Test=require('domination_test_flight')
local F={mix=Mix.mix};local rpm=Mix.rpm
function F.new() return {pTrim=0,rTrim=0,yTrim=0,vTrim=0,main=0,side=0,yaw=0,limit=0,stable=0,holdHeading=nil,learnedCap=C.mainMax,stressTime=0,precisionLimit=0} end
-- Apply learned kinetic ceilings in the same pure controller used by
-- flight replay. Uniform RPM scaling preserves relative group forces.
function F.limitStress(out,override,caps)
 local factors={lift=1,main=1,side=1}
 local groups={lift={'S1','S2','S3','S4'},main={'M1','M2'},side={'T1'}}
 for group,names in pairs(groups) do
  local cap=caps and caps[group]
  if cap then
   local peak=0
   for _,n in ipairs(names) do if not (override and override[n]~=nil) then peak=math.max(peak,math.abs(out[n])) end end
   if peak>cap then
    factors[group]=cap/peak
    for _,n in ipairs(names) do if not (override and override[n]~=nil) then out[n]=round(out[n]*factors[group]) end end
   end
  end
 end
 return factors
end
function F.step(f,s,g,health)
 g=V.protect(s,g) -- latest pose, even when the navigation worker has an older goal
 local dt=s.dt;health=health or {};f.holdHeading=f.holdHeading or s.heading
 local heading,err,pressure,forward,side,p,r,attitudeDetail=Attitude.step(f,s,g,health,dt)
 local verticalTarget,desiredV,eV,collective,out,use,scale,actual,verticalDetail=Vertical.step(f,s,g,health,dt,p,r)
 local pitchSoft,warning,cruise,severe,hardFault,max,stage,accelScale,emergencyBrake,driveCap=Throttle.step(f,s,g,health,dt,use,scale)
 local m,t,speedGoal,trackingGoal,destinationSpeedLimit,cruiseBiasActive,cruisePowerFraction,emergencyBrakeFraction,hard,translationDetail=Translation.step(f,s,g,health,dt,err,cruise,severe,hardFault,warning,driveCap,emergencyBrake,accelScale)
 local turn,yawMax,rateGoal,yawRateLimited,yawError,d,yawDetail=Yaw.step(f,s,g,dt,heading,err,hard,max,use,translationDetail.strongSide)
 local ff=C.feedforward
 -- Intentional reverse requires fresh actuator-level permission. Otherwise
 -- negative forward thrust remains braking only, including below cruise.
 if f.main*C.forwardSign<0 then
  local h=math.rad(s.heading)
  if not (g and g.reverseAuthorized) and s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)<=0.15 then f.main=0 end
 end
 local yaw=round(f.yaw)
 -- A lateral maneuver needs independent differential yaw compensation.
 -- Reserve that differential without stealing its small common forward
 -- command; never increase the common longitudinal budget itself.
 local strongSide=translationDetail.strongSide
 local individualCap=math.min(C.mainMax,strongSide and driveCap+math.abs(yaw) or math.max(driveCap,math.abs(yaw)))
 if g and g.precisionDriveLimit then individualCap=math.min(individualCap,strongSide and g.precisionDriveLimit+math.abs(yaw) or g.precisionDriveLimit) end
 local room=math.max(0,individualCap-math.abs(yaw))
 local main=round(clamp(f.main,-room,room))
 -- Apply feedforward for the new, actually allocated propulsion command in the same tick.
 local newForward=main*C.forwardSign/C.mainMax;local newSide=f.side*C.sideSign/C.sideMax
 p=p+pressure*(ff.pitchMain*(newForward-forward)+ff.pitchSide*(newSide-side))
 r=r+pressure*(ff.rollMain*(newForward-forward)+ff.rollSide*(newSide-side))
 out,use,scale,actual=F.mix(p,r,collective)
 out.M1,out.M2,out.T1=main+yaw,main-yaw,round(f.side)
 -- Override only the fixed, supervisor-authorized experimental outputs.
 -- Run the ordinary regulator first so diagnostics show the recovery demand.
 local override=g and g.testActuation and not health.blockDrive and not health.gyroFault and Test.motorOverride(g.testActuation)
 if override then
  for n,v in pairs(override) do out[n]=v end
  main=(out.M1+out.M2)/2;f.main=main;f.side=out.T1;f.yaw=(out.M1-out.M2)/2
  f.pTrim,f.rTrim,f.vTrim,f.yTrim=0,0,0,0
 end
 local stress=F.limitStress(out,override,health.stressCaps)
 local stressLimited=stress.lift<1 or stress.main<1 or stress.side<1
 if stress.main<1 then
  main=(out.M1+out.M2)/2;f.main=main;f.yaw=(out.M1-out.M2)/2
 end
 if stress.side<1 then f.side=out.T1 end
 if stress.lift<1 then
  actual=0
  for _,n in ipairs({'S1','S2','S3','S4'})do actual=actual+Mix.force(math.abs(out[n]))/4 end
  scale=math.min(scale,stress.lift^C.thrustExponent)
  -- A capped actuator cannot integrate its way out of an overload.
  if not override then
   f.vTrim=f.vTrim-verticalDetail.trimDelta
   f.pTrim=f.pTrim-attitudeDetail.pitchTrimDelta
   f.rTrim=f.rTrim-attitudeDetail.rollTrimDelta
  end
 end
 f.appliedMain=main;f.wasCruise=not not cruise
 verticalDetail.finalAllocatedForce=actual;verticalDetail.finalScale=scale
 attitudeDetail.finalPitchFF=ff.pitchMain*newForward+ff.pitchSide*newSide;attitudeDetail.finalRollFF=ff.rollMain*newForward+ff.rollSide*newSide
 translationDetail.mainAllocated=main;translationDetail.sideAllocated=out.T1;translationDetail.yawRoom=room
 return out,{stressCaps=health.stressCaps and next(health.stressCaps) and health.stressCaps or nil,stressLimited=stressLimited or nil,testActuation=g and g.testActuation,testOverride=override or nil,components={attitude=attitudeDetail,vertical=verticalDetail,translation=translationDetail,yaw=yawDetail},speedGoal=speedGoal,trackingSpeedGoal=trackingGoal,destinationSpeedLimit=destinationSpeedLimit,radarSpeedLimit=g and g.radarSpeedLimit,forwardStoppingMargin=g and g.forwardStoppingMargin,emergencyBrake=not not emergencyBrake,emergencyBrakeFraction=emergencyBrakeFraction,cruisePowerFraction=cruisePowerFraction,cruiseBias=f.cruiseBias or 0,cruiseBiasActive=cruiseBiasActive,controlTime=s.time,verticalMode=g and g.arrivalAligned and 'ARRIVAL' or g and g.alignmentHold and 'ALIGN_HOLD' or 'OTHER',arrivalBraking=g and g.arrivalBraking or false,yawRateLimited=yawRateLimited,reverseActive=g and g.reverseAuthorized and main*C.forwardSign<0 or false,radarHold=g and g.radarHold or false,collective=rpm(actual),utilization=use,saturated=scale<1,limit=f.limit,learnedCap=f.learnedCap,headingGoal=heading,desiredV=desiredV,verticalTarget=verticalTarget,pitchSoft=pitchSoft,appliedMain=main,goalY=g and g.y,warning=warning,severe=severe,pTrim=f.pTrim,rTrim=f.rTrim,yTrim=f.yTrim,pressureGain=pressure,pitchDemand=p,rollDemand=r,precisionLimit=f.precisionLimit,cruise=not not cruise,driveCap=driveCap,mainDemand=m,sideDemand=t,yawDemand=d,yawError=yawError,yawRateGoal=rateGoal,yawBudget=yawMax,alignTurn=not not turn,headingError=err,verticalError=eV,vTrim=f.vTrim,stable=f.stable,stressTime=f.stressTime,throttleStage=stage,episodeRPM=f.episode and f.episode.at,learningEvents=f.learningEvents or 0,accelScale=accelScale,mainFF=pressure*ff.pitchMain*newForward}
end
return F
