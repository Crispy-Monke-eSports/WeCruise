-- Horizontal demand, stopping-distance speed profile, cruise bias and emergency counter-thrust.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local P=require('domination_performance');local M={}
function M.step(f,s,g,health,dt,err,cruise,severe,hardFault,warning,driveCap,emergencyBrake,accelScale)
 local detail={};local m,t=0,0;local speedGoal,trackingGoal,destinationSpeedLimit;local cruiseBiasActive=false;local cruisePowerFraction=0;local emergencyBrakeFraction=0
 if g and not g.noTranslate and not health.blockDrive and not health.gyroFault and not severe then
  local ex,ez=g.x-s.x,g.z-s.z;local distance=A.norm(ex,ez)
  local aBrake=P.brake(s)
  detail.distance=distance;detail.brakeAccel=aBrake;detail.brakeDelay=C.brakeDelay;detail.brakeFactor=s.brakeFactor;detail.brakeUnavailable=s.brakeUnavailable
  detail.stoppingDistance=s.speed*C.brakeDelay+s.speed*s.speed/(2*aBrake)
  local brake=math.sqrt(2*aBrake*math.max(0,distance-C.brakeDelay*s.speed))
  local fullPowerCruise=C.fixedRadarLayout and cruise and not g.avoidance and not g.radarHold and A.finite(g.speedLimit)
  -- In normal cruise solve v*delay+v^2/(2*a)<=distance directly.
  -- No arbitrary referenceSpeed or currentSpeed+2 ceiling on this route.
  destinationSpeedLimit=fullPowerCruise and math.max(0,math.sqrt((aBrake*C.brakeDelay)^2+2*aBrake*distance)-aBrake*C.brakeDelay) or brake
  local nominal=fullPowerCruise and math.huge or (g.travel and (g.fullCruise and math.max(C.referenceSpeed,s.speed+2) or C.referenceSpeed) or .35)
  speedGoal=math.min(nominal,0.32*distance,destinationSpeedLimit)
  if C.fixedRadarLayout then speedGoal=math.min(speedGoal,g.speedLimit or C.referenceSpeed*math.sqrt(P.factor(s))) end
  if g.brakeOnly then speedGoal=0 end
  if g.travel and not f.precision then speedGoal=speedGoal*clamp((math.cos(math.rad(err))-0.5)/0.5,0,1) end
  -- Seek the maximum currently permitted RPM whenever there is sufficient
  -- speed headroom. Taper into the smaller of the radar and destination
  -- stopping envelopes; feedback compensates drag only near that boundary.
  local safeLongCruise=fullPowerCruise
   and not health.degraded and not warning and not hardFault and math.abs(err)<3
   and speedGoal>C.cruiseSpeedMargin and distance>C.approachHeadingLockDistance
  trackingGoal=safeLongCruise and math.max(0,speedGoal-C.cruiseSpeedMargin) or speedGoal
  if not safeLongCruise or s.speed>=speedGoal then f.cruiseBias=0
  elseif f.lastCruiseGoal and trackingGoal<f.lastCruiseGoal-.05 then f.cruiseBias=0 end
  f.lastCruiseGoal=safeLongCruise and trackingGoal or nil
  cruiseBiasActive=not not safeLongCruise
  local factor=trackingGoal/math.max(distance,0.001)
  local a=math.rad(s.heading);local dx,dz=ex*factor-s.vxWorld,ez*factor-s.vzWorld
  local sideError=math.cos(a)*dx-math.sin(a)*dz
  local forwardError=math.sin(a)*dx+math.cos(a)*dz
  local turnScale=clamp(1-math.abs(err)/65,0.15,1)
  local cap=math.min(driveCap,(g.travel or g.brakeOnly) and C.mainMax or 24)*turnScale
  local sideCap=math.min(C.sideMax,(g.travel or g.brakeOnly) and 64 or 24,driveCap)
  local demand=(g.travel and 120 or 45)*forwardError
  detail.forwardError=forwardError;detail.sideError=sideError;detail.forwardP=demand;detail.sideP=(g.travel and 180 or 110)*sideError;detail.turnScale=turnScale;detail.forwardCap=cap;detail.sideCap=sideCap;detail.nominalSpeed=A.finite(nominal) and nominal or nil;detail.distanceSpeed=.32*distance;detail.protectedSpeed=g.speedLimit;detail.radarSpeed=g.radarSpeedLimit;detail.stoppingMargin=g.forwardStoppingMargin;detail.physicsFactor=P.factor(s)
  if cruiseBiasActive and s.speed<speedGoal then
   local bias=f.cruiseBias or 0
   if forwardError<0 then bias=slew(bias,0,C.cruiseBiasRelease,dt)
   elseif demand+bias<cap then bias=clamp(bias+C.cruiseSpeedIntegral*forwardError*dt,0,C.cruiseSpeedBiasMax) end
   f.cruiseBias=bias
   demand=demand+bias
   if forwardError>0 then
    -- Full allowed thrust outside the transition band, smoothly reduced
    -- inside it. The learned attitude cap, differential yaw allocation
    -- and motor slew limits continue to apply downstream.
    cruisePowerFraction=clamp((speedGoal-s.speed-C.cruiseSpeedMargin)/C.cruiseSpeedMargin,0,1)
    demand=math.max(demand,cap*cruisePowerFraction)
   end
  end
  -- Only the explicit experimental acceleration goal requests a step to
  -- full available power. Latest protected speed, stability and allocation
  -- still apply; the normal cruise feedback and gains remain unchanged.
  if safeLongCruise and g.testStage=='ACCEL' and s.speed<speedGoal-.15 and forwardError>0 then
   demand=cap;detail.testFullPower=true
  end
  detail.forwardDemandBeforeLimit=demand
  m=clamp(C.forwardSign*demand,-cap,cap)
  -- A live speed limit is not merely a tuning target. Remove forward
  -- demand immediately if already at/above the available envelope.
  if C.fixedRadarLayout and g.travel and s.speed>=speedGoal then m=C.forwardSign*math.min(0,m*C.forwardSign) end
  t=clamp(C.sideSign*(g.travel and 180 or 110)*sideError,-sideCap,sideCap)
  if emergencyBrake and not hardFault then
   -- Active counter-thrust, not merely cutting the motors. Oppose the
   -- measured body-axis velocity, taper near zero, never initiate reverse
   -- travel. The degraded/hard-fault caps and final yaw mixer still apply.
   local along=s.vxWorld*math.sin(a)+s.vzWorld*math.cos(a)
   emergencyBrakeFraction=clamp((math.abs(along)-C.emergencyBrakeReleaseSpeed)/(C.emergencyBrakeFullSpeed-C.emergencyBrakeReleaseSpeed),0,1)
   m=-C.forwardSign*(along<0 and -1 or 1)*driveCap*emergencyBrakeFraction
  end
  -- Aim at full thrust only with measured braking room and alignment.
  if not C.fixedRadarLayout and g.travel and g.fullCruise and not g.avoidance and not f.precision and brake>s.speed+2 and math.abs(err)<5 and forwardError>0 then m=C.forwardSign*cap end
 end
 if not cruiseBiasActive then f.cruiseBias=0;f.lastCruiseGoal=nil end
 if C.fixedRadarLayout and g and g.travel and speedGoal and s.speed>=speedGoal and f.main*C.forwardSign>0 then f.main=0 end
 if C.fixedRadarLayout and g and g.brakeOnly then
  if m*f.main<=0 then f.main=0 end;if t*f.side<=0 then f.side=0 end
 end
 local hard=hardFault or severe
 if hard then f.main,f.side=0,0 else
  if emergencyBrake then
   -- Do not spend ~11 seconds slewing from zero to maximum counter-thrust.
   -- Exit braking immediately at low speed; normal slew resumes afterwards.
   f.main=m
  else
   f.main=slew(f.main,m,math.abs(m)<math.abs(f.main) and C.mainFall or C.mainSlew*accelScale,dt)
  end
  f.side=slew(f.side,t,C.sideSlew,dt)
  f.main=clamp(f.main,-driveCap,driveCap);f.side=clamp(f.side,-driveCap,driveCap)
 end
 detail.mainAfterSlew=f.main;detail.sideAfterSlew=f.side
 return m,t,speedGoal,trackingGoal,destinationSpeedLimit,cruiseBiasActive,cruisePowerFraction,emergencyBrakeFraction,hard,detail
end
return M
