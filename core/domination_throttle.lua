-- Stability and available thrust envelope; independent of horizontal target tracking.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local P=require('domination_performance')
local M={}
local function stability(f,g)
 if not g or g.recovery or g.seaRecovery or g.recoveryHold then return 'recovery' end
 if g.arrivalAligned or g.arrivalPrecision or g.searchMovement or f.precision then return 'precision' end
 if g.travel and g.fullCruise and not g.brakeOnly then return 'cruise' end
 if g.alignTurn and not g.travel and not g.rotationBlocked and not g.avoidance and not g.overlapTurn then return 'alignment' end
 return 'ordinary'
end
function M.step(f,s,g,health,dt,use,scale)
 local policy=stability(f,g)
 -- Cruise envelope: one learning update per incident, not per recovery tick.
 local tiltRate=A.norm(s.pitchRate,s.rollRate)
 local pitchSoft=C.softTilt
 if g and g.fullCruise and not health.degraded and not health.gyroFault and use<C.pitchReserveUse and scale>=1 and tiltRate<1 and math.abs(s.roll)<C.softTilt then
  pitchSoft=C.softTilt+(C.pitchSoftMax-C.softTilt)*clamp(1-use/C.pitchReserveUse,0,1)
 end
 -- Only a protected alignment maneuver receives relaxed transient attitude
 -- thresholds. Cruise and precision/arrival hold retain their existing limits.
 local maneuver=policy=='alignment'
 local rollSoft=maneuver and C.maneuverSoftTilt or C.softTilt
 local rateSoft=maneuver and C.maneuverSoftRate or C.softRate
 if maneuver then pitchSoft=C.maneuverSoftTilt end
 local attitudeWarning=math.abs(s.pitch)>pitchSoft or math.abs(s.roll)>rollSoft or s.tilt>math.max(pitchSoft,rollSoft)+0.3 or tiltRate>rateSoft or math.abs(s.yawRate)>(maneuver and C.alignRate+1 or g and g.alignTurn and 4 or C.softRate) or use>0.73
 local warning=attitudeWarning or math.abs(s.vyWorld)>2
 local cruise=policy=='cruise'
 local climbTransit=g and g.climbTransit and g.travel and not g.brakeOnly and not g.radarHold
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
  local lift=cruise and P.lift(s)
  local qualified=lift and lift.headroom>=P.reserveRequired(s,false)+2 and not health.degraded
   and not g.climbTransit and not g.radarHold and not g.testStage and s.tilt<1 and tiltRate<1
   and math.abs(s.vyWorld)<.25 and use<C.pitchReserveUse and scale>=1
  if f.stable>=C.stableDwell then
   f.episode=nil;f.limit=math.min(max,f.learnedCap,f.limit+C.recoveryRamp*(qualified and 2 or 1)*dt)
  elseif f.episode then stage='RECOVER' end
  if cruise and f.stable>=(qualified and 8 or C.reprobeDwell) then
   f.learnedCap=math.min(C.mainMax,f.learnedCap+C.reprobeRamp*(qualified and 3 or 1)*dt)
  end
 end
 f.limit=math.min(max,f.limit)
 local accelScale=clamp(1-0.65*math.max(math.abs(s.pitch)/pitchSoft,math.abs(s.roll)/rollSoft,tiltRate/rateSoft),C.throttleMinSlewFraction,1)
 -- Precision and braking do not inherit cruise learning. Hard faults still win.
 if hardFault or severe then f.precisionLimit=0
 elseif warning then f.precisionLimit=math.max(4,f.precisionLimit-C.precisionFall*dt)
 else f.precisionLimit=math.min(C.precisionMax,f.precisionLimit+C.precisionRise*dt) end
 local emergencyBrake=g and g.brakeOnly and g.emergencyBrake and not g.noTranslate
 local driveCap=(cruise or climbTransit or g and g.curvedApproach) and f.limit or (g and g.brakeOnly and (emergencyBrake and max or math.min(max,64)) or math.min(max,f.precisionLimit))
 if g and g.curvedApproach then driveCap=math.min(driveCap,C.approachCurveDriveMax) end
 if g and g.precisionDriveLimit then driveCap=math.min(driveCap,g.precisionDriveLimit) end
 if hardFault or severe then driveCap=0 end
 return pitchSoft,warning,cruise,severe,hardFault,max,stage,accelScale,emergencyBrake,driveCap
end
return M
