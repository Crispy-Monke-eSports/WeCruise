-- Heading rate loop and anti-windup; differential yaw is mixed by the coordinator.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local P=require('domination_performance');local M={}
function M.step(f,s,g,dt,heading,err,hard,max,use,strongSide,health)
 local ff=C.feedforward
 -- Heading hold is active even in standby, independent of translation.
 local turn=g and g.alignTurn
 local normalTurn=g and (g.avoidance or g.arrivalPrecision or g.searchMovement)
 local testProfile=g and g.testTurn and g.testTurnProfile
 local yawBudget=turn and (testProfile=='LEGACY' and 80 or testProfile=='STANDARD' and 128 or testProfile=='FAST' and 192 or normalTurn and 80 or C.alignYawMax) or C.yawMax
 if g and (g.testSettle or g.recoveryHold) and g.rotationBlocked and not g.travel then yawBudget=C.alignYawMax end
 if g and g.precisionDriveLimit then yawBudget=math.min(yawBudget,g.precisionDriveLimit) end
 if g and g.localTranslation then
  yawBudget=strongSide and C.localSideYawMax or math.min(yawBudget,24)
 end
 local yawMax=math.min(yawBudget,max)*math.min(clamp(1-s.tilt/C.hardTilt,0.1,1),clamp(1-use*0.8,0.15,1))
 local rateCap=(turn and (testProfile=='LEGACY' and 3 or testProfile=='STANDARD' and 4.5 or testProfile=='FAST' and 5 or normalTurn and 3 or C.alignRate) or 1)*P.turn(s)/(1+0.10*s.speed)
 if g and g.precisionDriveLimit then rateCap=math.min(rateCap,C.arrivalYawRate) end
 -- Decelerate based on remaining angle; heading gain still softens the final degrees.
 local stopRate=math.sqrt(2*C.alignAccel*math.abs(err))
 local brakeAccel,stoppingAngle
 if turn and not testProfile and not normalTurn and not (g and g.travel) then
  local fitted=P.turn(s)
  local cap=health and health.stressCaps and health.stressCaps.main
  local reserve=math.min(1,yawMax/math.max(1,yawBudget),cap and cap/math.max(1,yawBudget) or 1)
  brakeAccel=math.max(.05,C.alignAccel*fitted*fitted*reserve*(f.yawBrakeFactor or 1))
  local reaction=C.alignReaction
  local goalDistance=math.abs(err)
  local directed=s.yawRate*(err<0 and -1 or 1)
  stoppingAngle=math.max(0,directed)*reaction+math.max(0,directed)^2/(2*brakeAccel)
  stopRate=math.max(0,math.sqrt((brakeAccel*reaction)^2+2*brakeAccel*goalDistance)-brakeAccel*reaction)
  -- Only accept repeated measured counter-yaw and only lower the model.
  -- Group caps/pose failures may lower our confidence, never raise it.
  local last=f.yawBrakeObservation
  if last and s.time>last.time and s.time-last.time<=.5 and A.finite(last.command) and last.command*s.yawRate*C.yawSign<0
    and math.abs(last.command)>=32 and directed>.5 and last.rate*s.yawRate>0 then
   local observed=(math.abs(last.rate)-math.abs(s.yawRate))/(s.time-last.time)
   if observed>=0 and observed<brakeAccel then
    f.yawBrakeTime=(f.yawBrakeTime or 0)+s.time-last.time
    if f.yawBrakeTime>=.6 then f.yawBrakeFactor=math.min(f.yawBrakeFactor or 1,clamp(.8*observed/math.max(.05,C.alignAccel*fitted*fitted*reserve),.30,1)) end
   else f.yawBrakeTime=0 end
  else f.yawBrakeTime=0 end
  f.yawBrakeObservation={time=s.time,rate=s.yawRate}
 else f.yawBrakeTime=0;f.yawBrakeObservation=nil end
 local rateBound=math.min(rateCap,stopRate)
 local rateGoal=clamp(C.yawKp*err,-rateBound,rateBound)
 if g and g.curvedApproach and A.finite(g.approachCurvature) then
  -- Moving reference: tangent rate feedforward plus ordinary error feedback.
  -- The stationary heading stopping law would otherwise force stop/turn.
  rateBound=rateCap
  local feed=math.deg(g.approachCurvature*math.min(s.speed,g.speedLimit or C.approachCurveSpeed))
  -- Do not keep turning into an opposite heading error near capture.
  if err*feed<0 then feed=feed*clamp(1-math.abs(err)/8,0,1) end
  local wanted=clamp(C.yawKp*err+feed,-rateBound,rateBound)
  f.approachRate=clamp(slew(f.approachRate or s.yawRate,wanted,C.alignAccel*P.turn(s)^2,dt),-rateBound,rateBound)
  rateGoal=f.approachRate
 else f.approachRate=nil end
 local yawRateLimited=math.abs(C.yawKp*err)>rateBound+1e-6
 -- Integral bias is useful for a steady heading, not for accelerating a
 -- rate-limited turn. Drop the old heading's bias at a command transition.
 if f.yawHeading and math.abs(A.angle(heading,f.yawHeading))>C.yawTrimGoalChange then f.yTrim=0 end
 if yawRateLimited or (f.yTrim*err<0 and math.abs(err)>.1) then
  f.yTrim=slew(f.yTrim,0,C.yawTrimReleaseRate,dt)
 end
 f.yawHeading=heading
 if g and g.rotationBlocked then rateGoal=0;f.yTrim=0 end
 local yawError=rateGoal-s.yawRate
 -- Full-power T1 produces about 1.36 deg/s steady yaw versus roughly
 -- 7 deg/s from full differential mains. This is not a torque
 -- measurement; start with a conservative local-only coefficient.
 local trimCap=strongSide and C.localSideYawTrimMax or C.yawTrimMax
 f.yTrim=clamp(f.yTrim,-trimCap,trimCap)
 local trimUsed=f.yTrim
 local sideFF=g and g.rotationBlocked and 0 or (strongSide and C.localSideYawFF or ff.yawSide)*f.side
 local yawRaw=C.yawKd*yawError+f.yTrim+sideFF
 if g and g.rotationBlocked then yawRaw=C.yawKd*yawError;if math.abs(s.yawRate)<.1 then f.yaw=0 end end
 if not hard and not (g and g.rotationBlocked) and not yawRateLimited
  and (math.abs(yawRaw)<yawMax or yawRaw*err<0) then f.yTrim=clamp(f.yTrim+C.yawKi*err*dt,-trimCap,trimCap) end
 local d=hard and 0 or C.yawSign*clamp(yawRaw,-yawMax,yawMax)
 f.yaw=hard and 0 or clamp(slew(f.yaw,d,(turn or g and g.recoveryHold) and C.alignYawSlew or strongSide and C.localSideYawSlew or C.yawSlew,dt),-yawMax,yawMax)
 return turn,yawMax,rateGoal,yawRateLimited,yawError,d,{headingP=C.yawKp*err,rateCap=rateCap,stopRate=stopRate,rateBound=rateBound,brakeAccel=brakeAccel,stoppingAngle=stoppingAngle,brakeFactor=f.yawBrakeFactor,rateFeedback=C.yawKd*yawError,i=trimUsed,sideFF=sideFF,rawRPM=yawRaw,trimDelta=f.yTrim-trimUsed,allocatedYawRPM=f.yaw}
end
return M
