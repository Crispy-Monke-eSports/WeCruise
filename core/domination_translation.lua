-- Horizontal demand, stopping-distance speed profile, cruise bias and emergency counter-thrust.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local P=require('domination_performance');local M={}
function M.step(f,s,g,health,dt,err,cruise,severe,hardFault,warning,driveCap,emergencyBrake,accelScale)
 local detail={};local m,t=0,0;local speedGoal,trackingGoal,destinationSpeedLimit;local cruiseBiasActive=false;local cruisePowerFraction=0;local emergencyBrakeFraction=0
 local appliedSideCap=0;local strongSide=false;local hardSpeed;local coastTravel,coastOnly,physicalBrakeGoal
 if g and not g.noTranslate and not health.blockDrive and not health.gyroFault and not severe then
  local ex,ez=g.x-s.x,g.z-s.z;local distance=A.norm(ex,ez)
  local model=health.flightModel
  local aBrake=P.brake(s)
  detail.distance=distance;detail.brakeAccel=aBrake;detail.brakeDelay=C.brakeDelay;detail.brakeFactor=s.brakeFactor;detail.brakeUnavailable=s.brakeUnavailable
  detail.stoppingDistance=P.stopDistance(s.speed,aBrake,C.brakeDelay)
  local fullPowerCruise=cruise and not g.avoidance and not g.radarHold and A.finite(g.speedLimit)
  -- In normal cruise solve v*delay+v^2/(2*a)<=distance directly.
  local pathDistance=distance
  if g.curvedApproach and A.finite(g.approachRemaining) then
   local moved=A.norm(s.x-g.approachSampleX,s.z-g.approachSampleZ)
   pathDistance=math.max(0,g.approachRemaining-moved)
   if pathDistance<C.approachCurveLookahead then pathDistance=math.min(pathDistance,A.norm(g.approachEndX-s.x,g.approachEndZ-s.z)) end
  end
  destinationSpeedLimit=P.stopSpeed(pathDistance,aBrake,C.brakeDelay)
  local nominal=fullPowerCruise and math.huge or (g.travel and (g.fullCruise and math.max(C.referenceSpeed,s.speed+2) or C.referenceSpeed) or .35)
  speedGoal=math.min(nominal,0.32*pathDistance,destinationSpeedLimit)
  speedGoal=math.min(speedGoal,g.speedLimit or C.referenceSpeed*math.sqrt(P.factor(s)))
  hardSpeed=speedGoal
  -- A normal forward voyage uses drag/zero thrust for speed reductions.
  -- Never replace the independently qualified stopping envelope with an
  -- assumed passive deceleration. Explicit tests and precision modes keep
  -- their original response. A conservative comfort target gives coasting
  -- room before the hard destination/radar envelope is reached.
  coastTravel=g.travel and not g.brakeOnly and not g.radarHold and not g.avoidance
   and not g.testStage and not g.testActuation and not g.testBrakeMethod and not g.testAccelMethod
   and not g.reverseAuthorized and not g.reverseCorrection and not g.localTranslation
   and not g.overlapTurn and not g.overlapBrake and not g.arrivalAligned and not g.arrivalPrecision
   and not g.searchMovement and not g.precisionDriveLimit and not g.recovery and not g.seaRecovery
   and not emergencyBrake and not hardFault and not health.degraded and not s.brakeUnavailable
  if coastTravel then
   physicalBrakeGoal=math.min(destinationSpeedLimit,g.radarSpeedLimit or math.huge,g.axisLimits and g.axisLimits.fore or math.huge)
   hardSpeed=math.min(hardSpeed,physicalBrakeGoal);speedGoal=math.min(speedGoal,hardSpeed)
   if not g.curvedApproach then
    speedGoal=math.min(speedGoal,P.stopSpeed(pathDistance,math.min(aBrake,C.approachComfortDecel),C.brakeDelay))
   end
   detail.physicalBrakeSpeedLimit=physicalBrakeGoal
  end
  if g.curvedApproach then
   local desired=math.min(hardSpeed,g.approachSpeedTarget or hardSpeed)
   local old=f.approachSpeedRef or s.speed
   local rate=desired<old and C.approachComfortDecel or C.approachComfortAccel
   f.approachSpeedRef=math.min(hardSpeed,slew(old,desired,rate,dt))
   speedGoal=f.approachSpeedRef;detail.approachSpeedTarget=desired;detail.approachHardSpeed=hardSpeed
  else f.approachSpeedRef=nil end
  if g.brakeOnly then speedGoal=0 end
  if g.travel and not f.precision then speedGoal=speedGoal*clamp((math.cos(math.rad(err))-0.5)/0.5,0,1) end
  -- Seek the maximum currently permitted RPM whenever there is sufficient
  local safeLongCruise=fullPowerCruise
   and not health.degraded and not warning and not hardFault and math.abs(err)<3
   and speedGoal>C.cruiseSpeedMargin and distance>C.approachHeadingLockDistance
  trackingGoal=safeLongCruise and math.max(0,speedGoal-C.cruiseSpeedMargin) or speedGoal
  if not safeLongCruise then f.cruiseBias=0
  elseif f.lastCruiseGoal and trackingGoal<f.lastCruiseGoal-.05 then
   -- Retain learned drag compensation during small target changes; release
   f.cruiseBias=slew(f.cruiseBias or 0,0,C.cruiseBiasRelease,dt)
  end
  f.lastCruiseGoal=safeLongCruise and trackingGoal or nil
  cruiseBiasActive=not not safeLongCruise
  local factor=trackingGoal/math.max(distance,0.001)
  local forwardPosition,sidePosition=P.body(s,ex,ez)
  local along,sideVelocity=P.body(s,s.vxWorld,s.vzWorld)
  local forwardTarget,sideTarget=forwardPosition*factor,sidePosition*factor
  if g.curvedApproach then
   -- Follow the forward tangent, not a lateral shortcut to the lookahead.
   forwardTarget=trackingGoal*math.max(0,math.cos(math.rad(err)));sideTarget=0
  end
  if g.localTranslation then
   local forwardLimit=g.forwardManeuverSpeed or math.huge
   local sideLimit=g.sideManeuverSpeed or math.huge
   forwardTarget=clamp(forwardTarget,-forwardLimit,forwardLimit)
   sideTarget=clamp(sideTarget,-sideLimit,sideLimit)
  end
  local axes=g.axisLimits
  if axes then
   forwardTarget=clamp(forwardTarget,-axes.aft,axes.fore)
   sideTarget=clamp(sideTarget,-axes.starboard,axes.port)
  end
  if g.overlapTurn then
   -- Translation during alignment uses the strict warning thresholds and
   if warning or health.degraded or hardFault then forwardTarget=0 else forwardTarget=math.max(0,forwardTarget) end
   sideTarget=0
  end
  local sideError=sideTarget-sideVelocity
  local forwardError=forwardTarget-along
  local turnScale=clamp(1-math.abs(err)/65,0.15,1)
  local cap=math.min(driveCap,(g.travel or g.brakeOnly or g.localTranslation) and C.mainMax or 24)*turnScale
  local localSide=g.localTranslation and g.reverseAuthorized and not g.travel and not g.brakeOnly and not g.arrivalAligned and not g.arrivalPrecision and not g.searchMovement and not g.radarHold
  -- T1 has its own budget: the longitudinal precision ramp must not cap
  strongSide=localSide and not warning and not health.degraded and not hardFault and driveCap>0
  local sideCap=strongSide and C.localSideRPM or math.min(C.sideMax,(g.travel or g.brakeOnly) and 64 or 24,driveCap)
  appliedSideCap=sideCap
  local sideGain=strongSide and C.localSideKp or (g.travel and 180 or 110)
  local precisionGain=g.arrivalPrecision and (g.precisionDriveLimit or 0)>C.arrivalPrecisionRPM and 120 or 45
  local demand=(g.travel and 120 or precisionGain)*forwardError
  if g.curvedApproach and not emergencyBrake then
   -- Ordinary drag compensation preserves speed without demanding a large
   local gain=model and model.mainForward
   gain=A.finite(gain) and math.min(gain,C.approachForwardRPMPerSpeed) or C.approachForwardRPMPerSpeed
   demand=demand+clamp(gain*forwardTarget,0,cap)
  end
  detail.forwardError=forwardError;detail.sideError=sideError;detail.forwardP=demand;detail.sideP=sideGain*sideError;detail.strongSide=not not strongSide;detail.turnScale=turnScale;detail.forwardCap=cap;detail.sideCap=sideCap;detail.nominalSpeed=A.finite(nominal) and nominal or nil;detail.distanceSpeed=.32*distance;detail.protectedSpeed=g.speedLimit;detail.radarSpeed=g.radarSpeedLimit;detail.stoppingMargin=g.forwardStoppingMargin;detail.physicsFactor=P.factor(s)
  if cruiseBiasActive then
   local bias=f.cruiseBias or 0
   -- PI drag compensation: preserve the steady-state RPM across the target
   local dragGain=model and model.mainForward
   if A.finite(dragGain) and not g.testStage and not g.reverseAuthorized and not g.brakeOnly and not emergencyBrake then
    -- Replace, do not add to, the fallback PI bias when the calibrated
    local factor=math.sqrt(clamp(C.localSideReferenceFactor/P.factor(s),.5,2))
    local headroom=clamp((speedGoal-s.speed)/C.cruiseSpeedMargin,0,1)
    local actual=math.max(0,(f.appliedMain or 0)*C.forwardSign)
    local saturated=(f.previousForwardDemand and f.previousForwardDemand>actual+4)
      or (health.stressCaps and health.stressCaps.main and health.stressCaps.main<cap)
    local target=clamp(dragGain*trackingGoal*factor,0,math.min(cap,C.cruiseSpeedBiasMax))*headroom
    if saturated then target=math.min(target,actual) end
    bias=slew(bias,target,C.cruiseBiasRelease,dt)
    detail.learnedMainFeedforward=bias
   elseif forwardError<0 or demand+bias<cap then
    bias=clamp(bias+C.cruiseSpeedIntegral*forwardError*dt,0,C.cruiseSpeedBiasMax)
   end
   f.cruiseBias=bias
   demand=demand+bias
   if forwardError>0 then
    -- Full allowed thrust outside the transition band, smoothly reduced
    cruisePowerFraction=clamp((speedGoal-s.speed-C.cruiseSpeedMargin)/C.cruiseSpeedMargin,0,1)
    demand=math.max(demand,cap*cruisePowerFraction)
   end
  end
  -- Only the explicit experimental acceleration goal requests a step to
  if safeLongCruise and g.testStage=='ACCEL' and g.testAccelMethod=='STEP' and s.speed<speedGoal-.15 and forwardError>0 then
   demand=cap;detail.testFullPower=true
  end
  detail.forwardDemandBeforeLimit=demand;f.previousForwardDemand=demand
  m=clamp(C.forwardSign*demand,-cap,cap)
  -- A live speed limit is not merely a tuning target. Remove forward
  if g.travel and s.speed>=(g.curvedApproach and hardSpeed or speedGoal) then m=C.forwardSign*math.min(0,m*C.forwardSign) end
  -- Normal speed changes use reduced forward power, then zero thrust.
  -- Only use active service counter-thrust if the live physical stopping
  -- envelope is being approached/exceeded, rather than a comfort target.
  local brakeGoal=coastTravel and physicalBrakeGoal or (g.curvedApproach and hardSpeed or speedGoal)
  local needsBrake=g.travel and along>0.3 and s.speed>brakeGoal+.15 and forwardError<0
  coastOnly=coastTravel and not needsBrake and along>=0
  if coastOnly then
   m=C.forwardSign*math.max(0,m*C.forwardSign)
   if s.speed>=speedGoal then m=0 end
   detail.longitudinalMode=m==0 and 'COAST' or 'FORWARD_THRUST'
  elseif needsBrake then
   m=-C.forwardSign*math.min(cap,math.max(math.abs(m),cap*clamp((s.speed-brakeGoal)/1.2,0,1)))
   detail.longitudinalMode='SERVICE_BRAKE'
  end
  local sideFF=0
  if strongSide and math.abs(sideTarget)>.001 then
   -- Isolated tests show asymmetric lateral drag. Use only a fraction of
   local gain=sideTarget>0 and C.localSideFFPositive or C.localSideFFNegative
   local dragGain=model and (sideTarget>0 and model.sidePositive or sideTarget<0 and model.sideNegative)
   if A.finite(dragGain) and not g.testStage and not emergencyBrake then
    gain=math.min(gain,dragGain);detail.learnedSideFeedforward=true
   end
   local correction=math.sqrt(clamp(C.localSideReferenceFactor/P.factor(s),.5,2))
   local alongSide=sideVelocity*(sideTarget>0 and 1 or -1)
   local fade=clamp((math.abs(sideTarget)-alongSide)/C.localSideFFBand,0,1)
   sideFF=clamp(sideTarget*gain*correction,-sideCap,sideCap)*fade
  end
  detail.forwardTarget=forwardTarget;detail.forwardVelocity=along;detail.sideTarget=sideTarget;detail.sideVelocity=sideVelocity;detail.sideFeedforward=sideFF
  t=clamp(C.sideSign*(sideGain*sideError+sideFF),-sideCap,sideCap)
  if strongSide and math.abs(sideVelocity)>=math.abs(sideTarget) and t*C.sideSign*sideVelocity>0 then t=0 end
  if g.testBrakeMethod=='COAST' and g.brakeOnly then m=0;t=0 end
  if g.testBrakeMethod=='SERVICE' and g.brakeOnly and not emergencyBrake then
   m=-C.forwardSign*clamp(along*40,0,cap);t=clamp(C.sideSign*110*sideError,-sideCap,sideCap)
  end
  -- Use the same signed stopping demand for local/approach motion on each
  if (g.localTranslation or g.reverseCorrection or g.overlapBrake) and not emergencyBrake then
   local function counter(velocity,target,output,maxRPM)
    local magnitude=math.abs(velocity)
    local sign=velocity<0 and -1 or 1
    local overspeed=magnitude-math.max(0,target*sign)
    if magnitude>.02 and overspeed>.03 then
     local required=maxRPM*clamp(overspeed/C.emergencyBrakeFullSpeed,0,1)
     return -sign*math.max(required,-sign*output)
    end
    return output
   end
   m=C.forwardSign*counter(along,forwardTarget,m*C.forwardSign,cap)
   t=C.sideSign*counter(sideVelocity,sideTarget,t*C.sideSign,sideCap)
  end
  if emergencyBrake and not hardFault then
   -- Active counter-thrust, not merely cutting the motors. Oppose the
   detail.longitudinalMode='EMERGENCY_BRAKE'
   emergencyBrakeFraction=clamp((math.abs(along)-C.emergencyBrakeReleaseSpeed)/(C.emergencyBrakeFullSpeed-C.emergencyBrakeReleaseSpeed),0,1)
   m=-C.forwardSign*(along<0 and -1 or 1)*driveCap*emergencyBrakeFraction
  end
 end
 if not cruiseBiasActive then f.cruiseBias=0;f.lastCruiseGoal=nil;f.previousForwardDemand=nil end
 if coastOnly and f.main*C.forwardSign<0 then f.main=0 end
 -- Soft speed targets reduce RPM at the existing fall rate. Actual hard
 -- limits still cut forward thrust immediately; no slew through safety.
 if g and g.travel and speedGoal and s.speed>=(coastTravel and hardSpeed or g.curvedApproach and hardSpeed or speedGoal) and f.main*C.forwardSign>0 then f.main=0 end
 if not g or not g.curvedApproach then f.approachSpeedRef=nil end
 if g and g.overlapTurn and (warning or health.degraded or hardFault) and f.main*C.forwardSign>0 then f.main=0 end
 if g and g.axisLimits and not emergencyBrake then
  local a=g.axisLimits;local along=detail.forwardVelocity or 0;local side=detail.sideVelocity or 0
  -- Do not slew through an already exhausted directional speed envelope.
  if (f.main*C.forwardSign>0 and along>=a.fore) or (f.main*C.forwardSign<0 and along<=-a.aft) then f.main=0 end
  if (m*C.forwardSign>0 and along>=a.fore) or (m*C.forwardSign<0 and along<=-a.aft) then m=0 end
  if (f.side*C.sideSign>0 and side>=a.port) or (f.side*C.sideSign<0 and side<=-a.starboard) then f.side=0 end
  if (t*C.sideSign>0 and side>=a.port) or (t*C.sideSign<0 and side<=-a.starboard) then t=0 end
 end
 if g and g.brakeOnly then
  if m*f.main<=0 then f.main=0 end;if t*f.side<=0 then f.side=0 end
 end
 local hard=hardFault or severe
 if hard then f.main,f.side=0,0 else
  if emergencyBrake then
   -- Do not spend ~11 seconds slewing from zero to maximum counter-thrust.
   f.main=m
  else
   f.main=slew(f.main,m,math.abs(m)<math.abs(f.main) and C.mainFall or C.mainSlew*accelScale,dt)
  end
  -- Never keep driving an already overspeed lateral axis while slewing
  if strongSide and t*f.side<=0 and math.abs(f.side)>0 and
   math.abs(detail.sideVelocity or 0)>=math.abs(detail.sideTarget or 0) and
   f.side*C.sideSign*(detail.sideVelocity or 0)>0 then f.side=0 end
  f.side=slew(f.side,t,strongSide and C.localSideSlew or C.sideSlew,dt)
  f.main=clamp(f.main,-driveCap,driveCap)
  -- Revoke high lateral authority in the same tick when entering a lower
  f.side=clamp(f.side,-appliedSideCap,appliedSideCap)
 end
 detail.mainAfterSlew=f.main;detail.sideAfterSlew=f.side
 return m,t,speedGoal,trackingGoal,destinationSpeedLimit,cruiseBiasActive,cruisePowerFraction,emergencyBrakeFraction,hard,detail
end
return M
