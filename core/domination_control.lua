-- Coordinates regulator submodules; sole final seven-motor allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp=A.clamp
local V=require('domination_vertical');local Mix=require('domination_mixer')
local Attitude=require('domination_attitude');local Vertical=require('domination_vertical_regulator')
local Throttle=require('domination_throttle');local Translation=require('domination_translation');local Yaw=require('domination_yaw')
local Test=require('domination_test_flight')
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
 if f.main*C.forwardSign<0 then
  local h=math.rad(s.heading)
  if not (g and g.reverseAuthorized) and s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)<=0.15 then f.main=0 end
 end
 local assist=not hard and turnAssist(s,g,health,err,f.yaw) or nil
 local manual=g and (g.manualOverride=='forward' or g.manualOverride=='reverse')
 local brakeFirst=emergencyBrake and not (g and g.recoveryHold)
 local override=g and g.testActuation and not health.blockDrive and not health.gyroFault and Test.motorOverride(g.testActuation)
 local baseP,baseR=p,r
 local newForward,newSide
 local caps=health.stressCaps or {}
 local wantYaw=math.abs(A.round(f.yaw))
 local strongSide=translationDetail.strongSide
 if manual then
  driveCap=(not hardFault and not severe and health.capabilityAvailable~=false) and max or 0
  f.main=driveCap*C.forwardSign*(g.manualOverride=='forward' and 1 or -1)
  f.side,f.yaw=0,0;wantYaw=0;assist=nil;brakeFirst=true
 end
 local room=(strongSide or g and g.curvedApproach) and driveCap+wantYaw or math.max(driveCap,wantYaw)
 if not manual and g and g.precisionDriveLimit then
  room=math.min(room,g.precisionDriveLimit+(strongSide and wantYaw or 0))
 end
 local mainCap=math.max(0,math.floor(math.min(C.mainMax,caps.main or C.mainMax,room)))
 local sideCap=math.max(0,math.floor(math.min(C.sideMax,caps.side or C.sideMax)))
 local mode=translationDetail.longitudinalMode
 local forwardOnly=(mode=='COAST' or mode=='FORWARD_THRUST') and f.main*C.forwardSign>=0
  and g and g.travel and not g.radarHold and not g.rotationBlocked and not hard and (Perf.advisoryTransit(g) or not health.degraded and math.abs(err)<=20 and s.tilt<2)
 if not manual and g and g.coastHold and not emergencyBrake then f.main,f.side,f.yaw=0,0,0 end
 local request=Mix.demand(f.main,forwardOnly and clamp(f.yaw,-math.abs(f.main),math.abs(f.main)) or f.yaw,f.side,p,r,collective)
 if manual then
  local w=Mix.wrench({M1=f.main,M2=f.main,T1=0})
  request.forward,request.yaw=w.forward,w.yaw
 end
 local initialYaw=request.yaw
 if assist then
  local unslewed=Mix.demand(f.main,d,f.side,p,r,collective).yaw
  if unslewed*initialYaw>=0 and math.abs(unslewed)>math.abs(initialYaw) then request.yaw=unslewed end
 end
 local curveDrive=g and g.curvedApproach and not g.radarHold and not g.rotationBlocked and not g.brakeOnly
  and not emergencyBrake and not hard and not severe and not health.degraded and not health.blockDrive
  and math.abs(err)<=20 and s.tilt<2 and f.main*C.forwardSign>0
 local allocation
 local boost=g and g.collisionLift and not health.gyroFault and not health.blockDrive and not override or nil
 if boost then request.collective=Mix.force(C.collisionLiftRPM);f.vTrim=f.vTrim-verticalDetail.trimDelta;verticalDetail.trimDelta=0 end
 out,allocation=Mix.allocate(request,{liftFloor=boost and C.collisionLiftRPM,mainCap=mainCap,sideCap=sideCap,liftCap=caps.lift,available=health.availability,
  kinetic=health.kinetic,driveDisabled=health.blockDrive or health.gyroFault,bearing=health.bearing,now=health.now,rotorJournal=health.rotorJournal,rotorRevisions=health.rotorRevisions,rotorState=health.rotorState,
  predictive=not boost and curveDrive and g and A.finite(g.speedLimit) and s.speed+C.leaseSpeedReserve<g.speedLimit and A.finite(g.y) and math.abs(g.y-s.y)<1
   and math.abs(s.vyWorld)<.25 and s.tilt<1 and not g.climbTransit and not g.transitDescent and not g.curveClimb and not g.arrivalAligned,
  assistRPM=assist,initialYaw=initialYaw,brakeFirst=brakeFirst,curveDrive=curveDrive,forwardOnly=forwardOnly,override=override,pose=s,observedPhysical=health.propulsion,
  liftFeedforward=function(drives)
   newForward=(drives.M1+drives.M2)*.5*C.forwardSign/C.mainMax
   newSide=drives.T1*C.sideSign/C.sideMax
   p=baseP+pressure*(ff.pitchMain*(newForward-forward)+ff.pitchSide*(newSide-side))
   r=baseR+pressure*(ff.rollMain*(newForward-forward)+ff.rollSide*(newSide-side))
   return p,r
  end})
 local main=(out.M1+out.M2)/2
 local actualYaw=(out.M1-out.M2)/2
 actual,use,scale=allocation.achieved.collective,allocation.utilization,allocation.liftScale
 if f.yawBrakeObservation then f.yawBrakeObservation.command=actualYaw end
 local stressLimited=allocation.limits.kinetic or (caps.lift and allocation.lift.infeasible)
  or (caps.main and math.abs(allocation.residual.yaw)+math.abs(allocation.residual.forward)>.01)
  or (caps.side and math.abs(allocation.residual.side)>.01)
 if override then
  f.main,f.side,f.yaw=main,out.T1,actualYaw
  f.pTrim,f.rTrim,f.vTrim,f.yTrim=0,0,0,0
 else
  local residual=allocation.residual
  if residual.pitch*attitudeDetail.pitchTrimDelta>0 and math.abs(residual.pitch)>.65 then
   f.pTrim=f.pTrim-attitudeDetail.pitchTrimDelta;attitudeDetail.pitchTrimConstrained=true
  end
  if residual.roll*attitudeDetail.rollTrimDelta>0 and math.abs(residual.roll)>.65 then
   f.rTrim=f.rTrim-attitudeDetail.rollTrimDelta;attitudeDetail.rollTrimConstrained=true
  end
  if residual.collective*verticalDetail.trimDelta>0 and math.abs(residual.collective)>.65 then
   f.vTrim=f.vTrim-verticalDetail.trimDelta;verticalDetail.trimConstrained=true
  end
  if residual.yaw*yawDetail.trimDelta>0 and math.abs(residual.yaw)>.01 then
   f.yTrim=f.yTrim-yawDetail.trimDelta;yawDetail.trimConstrained=true
  end
  local missing=health.availability
  if stressLimited or missing and (missing.M1==false or missing.M2==false or missing.T1==false) then
   f.main,f.side,f.yaw=main,out.T1,actualYaw
  end
  if allocation.assistRPM then f.side=0 end
 end
 if manual then f.main,f.side,f.yaw=main,out.T1,actualYaw;f.yTrim=0 end
 attitudeDetail.trimConstrained=attitudeDetail.pitchTrimConstrained or attitudeDetail.rollTrimConstrained
 f.appliedMain=main;f.wasCruise=not not cruise
 verticalDetail.finalAllocatedForce=actual;verticalDetail.finalScale=scale
 attitudeDetail.finalPitchFF=ff.pitchMain*newForward+ff.pitchSide*newSide;attitudeDetail.finalRollFF=ff.rollMain*newForward+ff.rollSide*newSide
 translationDetail.mainAllocated=main;translationDetail.sideAllocated=out.T1;translationDetail.yawRoom=math.max(0,mainCap-math.abs(actualYaw))
 return out,{collisionLift=boost,allocation=allocation,stressCaps=health.stressCaps and next(health.stressCaps) and health.stressCaps or nil,stressLimited=stressLimited or nil,testActuation=g and g.testActuation,testOverride=override or nil,manualOverride=manual and g.manualOverride or nil,components={attitude=attitudeDetail,vertical=verticalDetail,translation=translationDetail,yaw=yawDetail},speedGoal=speedGoal,trackingSpeedGoal=trackingGoal,destinationSpeedLimit=destinationSpeedLimit,radarSpeedLimit=g and g.radarSpeedLimit,forwardStoppingMargin=g and g.forwardStoppingMargin,emergencyBrake=not not emergencyBrake,emergencyBrakeFraction=emergencyBrakeFraction,cruisePowerFraction=cruisePowerFraction,cruiseBias=f.cruiseBias or 0,cruiseBiasActive=cruiseBiasActive,controlTime=s.time,verticalMode=g and g.arrivalAligned and 'ARRIVAL' or g and g.alignmentHold and 'ALIGN_HOLD' or 'OTHER',arrivalBraking=g and g.arrivalBraking or false,yawRateLimited=yawRateLimited,reverseActive=g and (g.reverseAuthorized or manual and g.manualOverride=='reverse') and main*C.forwardSign<0 or false,radarHold=g and g.radarHold or false,collective=rpm(math.max(0,actual)),requestedCollective=rpm(math.max(0,allocation.requested.collective)),collectiveShortfall=math.max(0,rpm(allocation.requested.collective)-rpm(actual)),utilization=use,saturated=scale<1,limit=f.limit,learnedCap=f.learnedCap,headingGoal=heading,desiredV=desiredV,verticalTarget=verticalTarget,pitchSoft=pitchSoft,appliedMain=main,goalY=g and g.y,warning=warning,severe=severe,pTrim=f.pTrim,rTrim=f.rTrim,yTrim=f.yTrim,pressureGain=pressure,pitchDemand=p,rollDemand=r,precisionLimit=f.precisionLimit,cruise=not not cruise,driveCap=driveCap,mainDemand=m,sideDemand=t,yawDemand=d,yawError=yawError,yawRateGoal=rateGoal,yawBudget=yawMax,alignTurn=not not turn,headingError=err,verticalError=eV,vTrim=f.vTrim,stable=f.stable,stressTime=f.stressTime,throttleStage=stage,episodeRPM=f.episode and f.episode.at,learningEvents=f.learningEvents or 0,accelScale=accelScale,mainFF=pressure*ff.pitchMain*newForward}
end
return F

