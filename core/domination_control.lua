-- Coordinates regulator submodules; sole final seven-motor allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp=A.clamp
local V=require('domination_vertical');local Mix=require('domination_mixer')
local Attitude=require('domination_attitude');local Vertical=require('domination_vertical_regulator')
local Throttle=require('domination_throttle');local Translation=require('domination_translation');local Yaw=require('domination_yaw')
local Test=require('domination_test_flight');local K=require('domination_kinetic')
local Perf=require('domination_performance')
local F={mix=Mix.mix};local rpm=Mix.rpm
function F.new() return {pTrim=0,rTrim=0,yTrim=0,vTrim=0,main=0,side=0,yaw=0,limit=0,stable=0,holdHeading=nil,learnedCap=C.mainMax,stressTime=0,precisionLimit=0} end
local function turnAssist(s,g,health,err,yaw)
 if not g or not g.departureTurn or not g.alignTurn or g.travel or g.avoidance or g.arrivalAligned or g.arrivalPrecision
  or g.rotationBlocked or g.radarHold or g.noTranslate or g.testActuation or g.testTurn
  or health.blockDrive or health.degraded or health.gyroFault or math.abs(err)<12 or yaw*err*C.yawSign<=0
  or s.speed>=C.alignAssistSpeed or s.tilt>=C.maneuverSoftTilt or not Perf.physics(s)
  or not A.finite(s.pressure) or s.pressure<C.pressureMin then return nil end
 if not g.turnSideAuthorized then return nil end
 return C.alignAssistRPM*clamp((math.abs(err)-12)/25,0,1)*clamp(1-s.speed/C.alignAssistSpeed,0,1)
end
function F.step(f,s,g,health)
 g=V.protect(s,g) -- latest pose, even when the navigation worker has an older goal
 local dt=s.dt;health=health or {};f.holdHeading=f.holdHeading or s.heading
 local heading,err,pressure,forward,side,p,r,attitudeDetail=Attitude.step(f,s,g,health,dt)
 local verticalTarget,desiredV,eV,collective,out,use,scale,actual,verticalDetail=Vertical.step(f,s,g,health,dt,p,r)
 local pitchSoft,warning,cruise,severe,hardFault,max,stage,accelScale,emergencyBrake,driveCap=Throttle.step(f,s,g,health,dt,use,scale)
 local m,t,speedGoal,trackingGoal,destinationSpeedLimit,cruiseBiasActive,cruisePowerFraction,emergencyBrakeFraction,hard,translationDetail=Translation.step(f,s,g,health,dt,err,cruise,severe,hardFault,warning,driveCap,emergencyBrake,accelScale)
 local turn,yawMax,rateGoal,yawRateLimited,yawError,d,yawDetail=Yaw.step(f,s,g,dt,heading,err,hard,max,use,translationDetail.strongSide,health)
 local ff=C.feedforward
 -- Intentional reverse requires fresh actuator-level permission. Otherwise
 -- negative forward thrust remains braking only, including below cruise.
 if f.main*C.forwardSign<0 then
  local h=math.rad(s.heading)
  if not (g and g.reverseAuthorized) and s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)<=0.15 then f.main=0 end
 end
 local assist=not hard and turnAssist(s,g,health,err,f.yaw) or nil
 -- Sensor recovery must still arrest measured yaw while slowing the hull.
 local brakeFirst=emergencyBrake and not (g and g.recoveryHold)
 local horizontal,requested,room,mainCap,sideCap=Mix.horizontal(f.main,f.yaw,f.side,driveCap,
  g and g.precisionDriveLimit,translationDetail.strongSide,health.stressCaps,health.availability,assist,brakeFirst)
 local liftCap=health.stressCaps and health.stressCaps.lift
 for _,n in ipairs({'M1','M2','T1'}) do out[n]=horizontal[n] end
 local kinetic=K.limit(out,health.kinetic,nil,false)
 local baseP,baseR=p,r
 local newForward,newSide,partialLift
 local function redistributeLift(drives)
  -- Feedforward is derived from the accepted targets, not from the
  -- unilateral request or a stale previous propeller command.
  newForward=(drives.M1+drives.M2)*.5*C.forwardSign/C.mainMax
  newSide=drives.T1*C.sideSign/C.sideMax
  p=baseP+pressure*(ff.pitchMain*(newForward-forward)+ff.pitchSide*(newSide-side))
  r=baseR+pressure*(ff.rollMain*(newForward-forward)+ff.rollSide*(newSide-side))
  out,use,scale,actual,partialLift=F.mix(p,r,collective,health.availability,liftCap)
  out.M1,out.M2,out.T1=drives.M1,drives.M2,drives.T1
 end
 redistributeLift(out)
 local main=(out.M1+out.M2)/2
 -- Override only the fixed, supervisor-authorized experimental outputs.
 -- Run the ordinary regulator first so diagnostics show the recovery demand.
 local override=g and g.testActuation and not health.blockDrive and not health.gyroFault and Test.motorOverride(g.testActuation)
 if override then
  for n,v in pairs(override) do out[n]=v end
  main=(out.M1+out.M2)/2;f.main=main;f.side=out.T1;f.yaw=(out.M1-out.M2)/2
  f.pTrim,f.rTrim,f.vTrim,f.yTrim=0,0,0,0
 end
 -- Reserve exactly enough room before the two groups are written in parallel.
 local finalDriveLimited=not override and K.limit(out,health.kinetic,nil,false)
 if finalDriveLimited then redistributeLift(out) end
 local liftLimited=K.limit(out,health.kinetic,override,true)
 kinetic=kinetic or finalDriveLimited
 local stressLimited=kinetic or liftLimited or liftCap~=nil or (health.stressCaps and
  (health.stressCaps.main and math.max(math.abs(requested.M1),math.abs(requested.M2))>health.stressCaps.main
   or health.stressCaps.side and math.abs(requested.T1)>health.stressCaps.side))
 main=(out.M1+out.M2)/2
 local actualYaw=(out.M1-out.M2)/2
 if f.yawBrakeObservation then f.yawBrakeObservation.command=actualYaw end
 if not override and (math.abs(actualYaw-f.yaw)>1 or kinetic) then f.yTrim=f.yTrim-yawDetail.trimDelta end
 if assist then
  -- Keep the differential slew state, not the lower compensated RPM:
  -- the next yaw request includes the assist again via the allocator.
  f.main=main;f.side=0
 elseif stressLimited or (health.availability and (health.availability.M1==false or health.availability.M2==false or health.availability.T1==false)) then
  f.main,f.side,f.yaw=main,out.T1,actualYaw
 end
 if liftCap or liftLimited or partialLift then
  actual=0
  for _,n in ipairs({'S1','S2','S3','S4'}) do actual=actual+Mix.force(math.abs(out[n]))/4 end
  if liftLimited then scale=0 end
  if not override then
   f.vTrim=f.vTrim-verticalDetail.trimDelta
   attitudeDetail.trimConstrained=true
  end
 end
 local allocation=Mix.allocation(requested,out,mainCap,sideCap,health.availability,kinetic or liftLimited,partialLift)
 allocation.assistRPM=assist and out.T1 or nil
 allocation.priority=brakeFirst and 'emergency-braking-then-yaw' or allocation.priority
 f.appliedMain=main;f.wasCruise=not not cruise
 verticalDetail.finalAllocatedForce=actual;verticalDetail.finalScale=scale
 attitudeDetail.finalPitchFF=ff.pitchMain*newForward+ff.pitchSide*newSide;attitudeDetail.finalRollFF=ff.rollMain*newForward+ff.rollSide*newSide
 translationDetail.mainAllocated=main;translationDetail.sideAllocated=out.T1;translationDetail.yawRoom=room
 return out,{allocation=allocation,stressCaps=health.stressCaps and next(health.stressCaps) and health.stressCaps or nil,stressLimited=stressLimited or nil,testActuation=g and g.testActuation,testOverride=override or nil,components={attitude=attitudeDetail,vertical=verticalDetail,translation=translationDetail,yaw=yawDetail},speedGoal=speedGoal,trackingSpeedGoal=trackingGoal,destinationSpeedLimit=destinationSpeedLimit,radarSpeedLimit=g and g.radarSpeedLimit,forwardStoppingMargin=g and g.forwardStoppingMargin,emergencyBrake=not not emergencyBrake,emergencyBrakeFraction=emergencyBrakeFraction,cruisePowerFraction=cruisePowerFraction,cruiseBias=f.cruiseBias or 0,cruiseBiasActive=cruiseBiasActive,controlTime=s.time,verticalMode=g and g.arrivalAligned and 'ARRIVAL' or g and g.alignmentHold and 'ALIGN_HOLD' or 'OTHER',arrivalBraking=g and g.arrivalBraking or false,yawRateLimited=yawRateLimited,reverseActive=g and g.reverseAuthorized and main*C.forwardSign<0 or false,radarHold=g and g.radarHold or false,collective=rpm(actual),utilization=use,saturated=scale<1,limit=f.limit,learnedCap=f.learnedCap,headingGoal=heading,desiredV=desiredV,verticalTarget=verticalTarget,pitchSoft=pitchSoft,appliedMain=main,goalY=g and g.y,warning=warning,severe=severe,pTrim=f.pTrim,rTrim=f.rTrim,yTrim=f.yTrim,pressureGain=pressure,pitchDemand=p,rollDemand=r,precisionLimit=f.precisionLimit,cruise=not not cruise,driveCap=driveCap,mainDemand=m,sideDemand=t,yawDemand=d,yawError=yawError,yawRateGoal=rateGoal,yawBudget=yawMax,alignTurn=not not turn,headingError=err,verticalError=eV,vTrim=f.vTrim,stable=f.stable,stressTime=f.stressTime,throttleStage=stage,episodeRPM=f.episode and f.episode.at,learningEvents=f.learningEvents or 0,accelScale=accelScale,mainFF=pressure*ff.pitchMain*newForward}
end
return F
