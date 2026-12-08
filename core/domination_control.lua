-- One allocator owns all seven motors. No peripheral calls in this module.
local A=require('domination_math');local C=require('domination_config')
local F={};local clamp,round,slew=A.clamp,A.round,A.slew
local V=require('domination_vertical');local P=require('domination_performance')
local function force(r) return C.liftMax*(r/C.liftMax)^C.thrustExponent end
local function rpm(f) return C.liftMax*(math.max(0,f)/C.liftMax)^(1/C.thrustExponent) end
local lo,hi=force(C.liftMin),force(C.liftMax)
function F.new() return {pTrim=0,rTrim=0,yTrim=0,vTrim=0,main=0,side=0,yaw=0,limit=0,stable=0,holdHeading=nil,learnedCap=C.mainMax,stressTime=0,precisionLimit=0} end
-- Allocate attitude first. Shift collective before sacrificing pitch/roll authority.
function F.mix(p,r,collective)
 local demand=math.abs(p)+math.abs(r)
 local maxDemand=(hi-lo)/2
 local scale=demand>maxDemand and maxDemand/demand or 1
 p,r=p*scale,r*scale;local span=math.abs(p)+math.abs(r)
 local c=clamp(collective,lo+span,hi-span)
 local vals={S1=c-p+r,S2=c-p-r,S3=c+p+r,S4=c+p-r}
 local out={};for name,v in pairs(vals) do out[name]=C.liftSign[name]*clamp(round(rpm(v)),C.liftMin,C.liftMax) end
 return out,span/maxDemand,scale,c
end
local function headingTo(s,g,f)
 if not g then return f.holdHeading end
 local dx,dz=g.x-s.x,g.z-s.z
 local d=A.norm(dx,dz)
 if d<10 then f.precision=true elseif d>18 then f.precision=false end
 return g.travel and not g.avoidance and not f.precision and d>0.1 and math.deg(math.atan2(dx,dz)) or g.heading
end
local function trim(old,error,rate,output,capacity,k,dt)
 -- Retain learned bias at zero error. Integrate only toward available authority.
 if math.abs(error)<0.04 and math.abs(rate)<0.08 then return old end
 if math.abs(output)<capacity or output*error>0 then return clamp(old-k*error*dt,-C.trimMax,C.trimMax) end
 return old
end
function F.step(f,s,g,health)
 g=V.protect(s,g) -- latest pose, even when the navigation worker has an older goal
 local dt=s.dt;health=health or {};f.holdHeading=f.holdHeading or s.heading
 local heading=headingTo(s,g,f) or s.heading
 -- q^-1 * desired level heading: local shortest-path quaternion error.
 local h=math.rad(heading)/2
 local qGoal={w=math.cos(h),x=0,y=math.sin(h),z=0}
 -- Tilt error independent of heading: align body up to world up. Avoid coupling yaw error into pitch/roll.
 local ux,uy,uz=A.rot(A.conj(s.q),0,1,0)
 local n=A.norm(ux,uz);local tilt=math.deg(math.atan2(n,uy))
 local pe,re=0,0
 if n>1e-8 then pe=-uz/n*tilt;re=ux/n*tilt elseif uy<0 then pe=180 end
 local _,ye,_=A.rotation(A.mul(A.conj(s.q),qGoal))
 -- Near level ye is signed desired yaw; at large tilt use heading error and limit yaw.
 local err=s.tilt<15 and ye or A.angle(heading,s.heading)
 -- At the ambiguous +/-180 boundary keep the chosen turn direction rather than chatter.
 if g and g.alignTurn and math.abs(err)>170 then
  f.turnDirection=f.turnDirection or (err<0 and -1 or 1)
  if err*f.turnDirection<0 then err=f.turnDirection*(360-math.abs(err)) end
 else f.turnDirection=nil end
 local pressure=s.pressure and clamp(C.pressureReference/math.max(s.pressure,C.pressureMin),0.7,2) or 1
 local kp,kd=C.pitch.kp,C.pitch.kd
 local rp,rd=C.roll.kp,C.roll.kd
 local forward=(f.appliedMain or f.main)*C.forwardSign/C.mainMax;local side=f.side*C.sideSign/C.sideMax
 local ff=C.feedforward
 local p=(-kp*pe-kd*s.pitchRate+f.pTrim+ff.pitchMain*forward+ff.pitchSide*side)*pressure
 local r=(-rp*re-rd*s.rollRate+f.rTrim+ff.rollMain*forward+ff.rollSide*side)*pressure
 local capacity=(hi-lo)/2
 local spare=math.max(0,capacity-math.abs(r));local spareR=math.max(0,capacity-math.abs(p))
 if not health.gyroFault then
  f.pTrim=trim(f.pTrim,pe,s.pitchRate,p,spare,C.pitch.ki,dt)
  f.rTrim=trim(f.rTrim,re,s.rollRate,r,spareR,C.roll.ki,dt)
 end
 local verticalTarget=V.goal(s,g)
 local desiredV=V.ramp(f.desiredV or 0,verticalTarget,dt);f.desiredV=desiredV
 local eV=desiredV-s.vyWorld
 local collective=force(C.liftNeutral)
 if g and g.y then
  collective=clamp(collective+C.verticalKp*eV+f.vTrim,force(C.liftLow),force(C.liftHigh))
 else f.vTrim=0 end
 local out,use,scale,actual=F.mix(p,r,collective)
 if g and g.y and not health.gyroFault then
  -- Integrate only if the allocator delivered the requested collective and the integrator can help.
  local raw=force(C.liftNeutral)+C.verticalKp*eV+f.vTrim
  if math.abs(eV)>0.03 and (math.abs(actual-raw)<0.1 or (raw-actual)*eV<0) then
   f.vTrim=clamp(f.vTrim+C.verticalKi*eV*dt,-C.verticalTrimMax,C.verticalTrimMax)
  end
 end
 -- Cruise envelope: one learning update per incident, not per recovery tick.
 local tiltRate=A.norm(s.pitchRate,s.rollRate)
 local pitchSoft=C.softTilt
 if g and g.fullCruise and not health.degraded and not health.gyroFault and use<C.pitchReserveUse and scale>=1 and tiltRate<1 and math.abs(s.roll)<C.softTilt then
  pitchSoft=C.softTilt+(C.pitchSoftMax-C.softTilt)*clamp(1-use/C.pitchReserveUse,0,1)
 end
 local attitudeWarning=math.abs(s.pitch)>pitchSoft or math.abs(s.roll)>C.softTilt or s.tilt>math.max(pitchSoft,C.softTilt)+0.3 or tiltRate>C.softRate or math.abs(s.yawRate)>(g and g.alignTurn and C.alignRate+1 or C.softRate) or use>0.73
 local warning=attitudeWarning or math.abs(s.vyWorld)>2
 local cruise=g and g.travel and g.fullCruise and not f.precision and not g.brakeOnly
 local actualMain=math.abs(f.appliedMain or f.main)
 local severe=s.tilt>C.hardTilt or s.rate>C.hardRate or scale<0.8 or (s.pressure and s.pressure<C.pressureMin)
 local hardFault=health.blockDrive or health.gyroFault or (g and (g.recovery or g.seaRecovery))
 local max=health.degraded and math.min(C.degradedMax,C.mainMax) or C.mainMax
 local escalate=s.tilt>=C.throttleEscalateTilt or tiltRate>=C.throttleEscalateRate or use>=C.throttleEscalateUse
 local stage='READY'
 if not cruise then
  f.episode=nil;f.stressTime=0
 elseif (warning or severe) and not hardFault then
  if not f.episode then f.episode={at=actualMain,learned=false,attitudeTime=0,eligible=f.wasCruise and not health.degraded} end
  local ep=f.episode
  f.stressTime=f.stressTime+dt
  if attitudeWarning then ep.attitudeTime=ep.attitudeTime+dt else ep.attitudeTime=0 end
  f.stable=0
  -- Immediately stop increasing thrust, even if the envelope was well ahead of actual RPM.
  f.limit=math.min(f.limit,ep.at)
  local reducing=severe or escalate or f.stressTime>=C.throttleHoldDwell
  if reducing then
   stage='REDUCE'
   -- Capture the loaded command at the start; never learn from the decelerating command.
   if not ep.learned and ep.eligible and not health.degraded and ep.at>48 and attitudeWarning and (escalate or severe or ep.attitudeTime>=C.throttleHoldDwell) then
    f.learnedCap=math.min(f.learnedCap,math.max(32,ep.at-math.max(C.throttleLearnMin,ep.at*C.throttleLearnFraction)))
    ep.learned=true;f.learningEvents=(f.learningEvents or 0)+1
   end
   local floor=0
   if not severe and not escalate and f.stressTime<C.throttleFloorDwell and use<C.pitchReserveUse and tiltRate<1 then
    floor=math.min(f.limit,f.learnedCap,math.max(C.throttleFloorMin,ep.at*C.throttleFloorFraction))
   end
   f.limit=math.max(floor,math.min(f.limit,f.learnedCap)-C.throttleReduceRate*dt)
  else stage='PAUSE' end
 else
  f.stressTime=0
 end
 if hardFault or severe then
  f.limit=0;f.stable=0;stage='STOP'
 elseif warning then
  if not cruise then f.limit=math.max(0,f.limit-C.limitFall*dt);f.stable=0 end
 else
  f.stable=f.stable+dt
  if f.stable>=C.stableDwell then
   f.episode=nil;f.limit=math.min(max,f.learnedCap,f.limit+C.recoveryRamp*dt)
  elseif f.episode then stage='RECOVER' end
  if cruise and f.stable>=C.reprobeDwell then f.learnedCap=math.min(C.mainMax,f.learnedCap+C.reprobeRamp*dt) end
 end
 f.limit=math.min(max,f.limit)
 local accelScale=clamp(1-0.65*math.max(math.abs(s.pitch)/pitchSoft,math.abs(s.roll)/C.softTilt,tiltRate/C.softRate),C.throttleMinSlewFraction,1)
 -- Precision and braking do not inherit cruise learning. Hard faults still win.
 if hardFault or severe then f.precisionLimit=0
 elseif warning then f.precisionLimit=math.max(4,f.precisionLimit-C.precisionFall*dt)
 else f.precisionLimit=math.min(C.precisionMax,f.precisionLimit+C.precisionRise*dt) end
 local emergencyBrake=C.fixedRadarLayout and g and g.brakeOnly and g.emergencyBrake and not g.noTranslate
 local driveCap=cruise and f.limit or (g and g.brakeOnly and (emergencyBrake and max or math.min(max,64)) or math.min(max,f.precisionLimit))
 if g and g.precisionDriveLimit then driveCap=math.min(driveCap,g.precisionDriveLimit) end
 if hardFault or severe then driveCap=0 end
 local m,t=0,0;local speedGoal,trackingGoal,destinationSpeedLimit;local cruiseBiasActive=false;local cruisePowerFraction=0;local emergencyBrakeFraction=0
 if g and not g.noTranslate and not health.blockDrive and not health.gyroFault and not severe then
  local ex,ez=g.x-s.x,g.z-s.z;local distance=A.norm(ex,ez)
  local aBrake=P.brake(s)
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
 -- Heading hold is active even in standby, independent of translation.
 local turn=g and g.alignTurn
 local yawBudget=turn and C.alignYawMax or C.yawMax
 if g and g.precisionDriveLimit then yawBudget=math.min(yawBudget,g.precisionDriveLimit) end
 local yawMax=math.min(yawBudget,max)*math.min(clamp(1-s.tilt/C.hardTilt,0.1,1),clamp(1-use*0.8,0.15,1))
 local rateCap=(turn and C.alignRate or 1)*P.turn(s)/(1+0.10*s.speed)
 if g and g.precisionDriveLimit then rateCap=math.min(rateCap,C.arrivalYawRate) end
 -- Decelerate based on remaining angle; heading gain still softens the final degrees.
 local stopRate=math.sqrt(2*C.alignAccel*math.abs(err))
 local rateBound=math.min(rateCap,stopRate)
 local rateGoal=clamp(C.yawKp*err,-rateBound,rateBound)
 local yawRateLimited=math.abs(C.yawKp*err)>rateBound+1e-6
 if C.fixedRadarLayout then
  -- Integral bias is useful for a steady heading, not for accelerating a
  -- rate-limited turn. Drop the old heading's bias at a command transition.
  if f.yawHeading and math.abs(A.angle(heading,f.yawHeading))>C.yawTrimGoalChange then f.yTrim=0 end
  if yawRateLimited or (f.yTrim*err<0 and math.abs(err)>.1) then
   f.yTrim=slew(f.yTrim,0,C.yawTrimReleaseRate,dt)
  end
  f.yawHeading=heading
 end
 if g and g.rotationBlocked then rateGoal=0;f.yTrim=0 end
 local yawError=rateGoal-s.yawRate
 local yawRaw=C.yawKd*yawError+f.yTrim+ff.yawSide*f.side
 if g and g.rotationBlocked then yawRaw=C.yawKd*yawError;if math.abs(s.yawRate)<.1 then f.yaw=0 end end
 if not hard and not (g and g.rotationBlocked) and (not C.fixedRadarLayout or not yawRateLimited)
  and (math.abs(yawRaw)<yawMax or yawRaw*err<0) then f.yTrim=clamp(f.yTrim+C.yawKi*err*dt,-C.yawTrimMax,C.yawTrimMax) end
 local d=hard and 0 or C.yawSign*clamp(yawRaw,-yawMax,yawMax)
 f.yaw=hard and 0 or clamp(slew(f.yaw,d,turn and C.alignYawSlew or C.yawSlew,dt),-yawMax,yawMax)
 -- Intentional reverse requires fresh actuator-level permission. Otherwise
 -- negative forward thrust remains braking only, including below cruise.
 if C.fixedRadarLayout and f.main*C.forwardSign<0 then
  local h=math.rad(s.heading)
  if not (g and g.reverseAuthorized) and s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)<=0.15 then f.main=0 end
 end
 local yaw=round(f.yaw)
 local individualCap=math.min(C.mainMax,math.max(driveCap,math.abs(yaw)))
 if g and g.precisionDriveLimit then individualCap=math.min(individualCap,g.precisionDriveLimit) end
 local room=math.max(0,individualCap-math.abs(yaw))
 local main=round(clamp(f.main,-room,room))
 -- Apply feedforward for the new, actually allocated propulsion command in the same tick.
 local newForward=main*C.forwardSign/C.mainMax;local newSide=f.side*C.sideSign/C.sideMax
 p=p+pressure*(ff.pitchMain*(newForward-forward)+ff.pitchSide*(newSide-side))
 r=r+pressure*(ff.rollMain*(newForward-forward)+ff.rollSide*(newSide-side))
 out,use,scale,actual=F.mix(p,r,collective)
 out.M1,out.M2,out.T1=main+yaw,main-yaw,round(f.side)
 f.appliedMain=main;f.wasCruise=not not cruise
 return out,{speedGoal=speedGoal,trackingSpeedGoal=trackingGoal,destinationSpeedLimit=destinationSpeedLimit,radarSpeedLimit=g and g.radarSpeedLimit,forwardStoppingMargin=g and g.forwardStoppingMargin,emergencyBrake=not not emergencyBrake,emergencyBrakeFraction=emergencyBrakeFraction,cruisePowerFraction=cruisePowerFraction,cruiseBias=f.cruiseBias or 0,cruiseBiasActive=cruiseBiasActive,controlTime=s.time,verticalMode=g and g.arrivalAligned and 'ARRIVAL' or g and g.alignmentHold and 'ALIGN_HOLD' or 'OTHER',arrivalBraking=g and g.arrivalBraking or false,yawRateLimited=yawRateLimited,reverseActive=g and g.reverseAuthorized and main*C.forwardSign<0 or false,radarHold=g and g.radarHold or false,collective=rpm(actual),utilization=use,saturated=scale<1,limit=f.limit,learnedCap=f.learnedCap,headingGoal=heading,desiredV=desiredV,verticalTarget=verticalTarget,pitchSoft=pitchSoft,appliedMain=main,goalY=g and g.y,warning=warning,severe=severe,pTrim=f.pTrim,rTrim=f.rTrim,yTrim=f.yTrim,pressureGain=pressure,pitchDemand=p,rollDemand=r,precisionLimit=f.precisionLimit,cruise=not not cruise,driveCap=driveCap,mainDemand=m,sideDemand=t,yawDemand=d,yawError=yawError,yawRateGoal=rateGoal,yawBudget=yawMax,alignTurn=not not turn,headingError=err,verticalError=eV,vTrim=f.vTrim,stable=f.stable,stressTime=f.stressTime,throttleStage=stage,episodeRPM=f.episode and f.episode.at,learningEvents=f.learningEvents or 0,accelScale=accelScale,mainFF=pressure*ff.pitchMain*newForward}
end
return F
