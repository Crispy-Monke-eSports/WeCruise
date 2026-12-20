
local C=require('domination_config')
local A=require('domination_math')
local V=require('domination_vertical')
local P=require('domination_performance')
local R=require('domination_radar')
local State=require('domination_state')
local Estimator=require('domination_estimator')
local Test=require('domination_test_flight');local Mix=require('domination_mixer')
local S={};S.__index=S
local function experimentalMode(g,ctx,h,now,intent)
 if g and ctx.movementAuthorized and not ctx.faultLatched and not ctx.bootResume
  and not ctx.holdPending and not ctx.recovery and not h.blockDrive and not h.gyroFault
  and intent and intent.generation==ctx.generation and A.finite(intent.validUntil)
  and now<=intent.validUntil and ctx.testStage==g.testStage then
  return Test.actuation(ctx.testStage)
 end
end
local function experimental(g,ctx,h,now,intent)
 if not g then return nil end
 g.testActuation=experimentalMode(g,ctx,h,now,intent)
 return g.testActuation
end
function S.liftRecovery(previous,pose,intent,ctx,now)
 if experimentalMode(intent and intent.goal,ctx,ctx.health or {},now,intent) then return nil end
 return V.liftRecovery(previous,pose,intent,ctx,now)
end
function S.new() return setmetatable({revision=0},S) end
local function stopGoal(p)
 return {x=p.x,y=p.y,z=p.z,heading=p.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=0}
end
local function capabilityRestricted(safe,ctx)
 return ctx.movementAuthorized and safe and ctx.health and ctx.health.capabilityAvailable==false
  and not P.advisoryCapability(safe,ctx.health) and not (safe.arrivalVerticalOnly and not ctx.health.blockDrive and not ctx.health.gyroFault and not ctx.health.transientOverstress) and not safe.testActuation and not safe.recovery and not safe.seaRecovery and not safe.recoveryHold
  and (not safe.rotationBlocked or safe.travel or safe.alignTurn or safe.localTranslation or safe.reverseCorrection or safe.searchMovement or safe.arrivalPrecision or safe.arrivalAligned or (safe.descentLimit or 0)>0)
end
local function capabilityHold(pose,safe,h)
 if safe.arrivalAligned and not (h.blockDrive or h.gyroFault or h.transientOverstress) then
  local vertical=State.copy(safe);vertical.arrivalVerticalOnly=true;vertical=V.protect(pose,vertical)
  if vertical.arrivalVerticalOnly then return vertical end
 end
 local hold=stopGoal(pose);hold.y=math.max(pose.y,safe.y or pose.y);hold.climbLimit=math.min(.35,safe.climbLimit or .35)
 if safe.measurementStage then hold.measurementStage=safe.measurementStage;hold.measurementRetry=true end
 if safe.balloonFill or safe.maneuverCoast or safe.arrivalPrecision or safe.arrivalAligned or safe.localTranslation or safe.overlapTurn or safe.overlapBrake then hold.maneuverCoast=true end
 hold.motionConstraint='CAPABILITY_INTERVAL';hold.emergencyBrake=safe.emergencyBrake
 return V.protect(pose,hold)
end
local function recoveryGoal(p,ctx)
 local y=ctx.recovery and ctx.recovery.y or ctx.resumeAltitude or p.y
 if ctx.activeRoute and not ctx.faultLatched and not ctx.holdPending and p.hasPoseInterval~=false then
  return V.recoveryGoal(p,y)
 end
 return {x=p.x,y=math.max(y,p.y),z=p.z,heading=p.heading,climbLimit=0,descentLimit=0,noTranslate=true,recovery=true}
end
local function faultRecoveryGoal(p,ctx)
 if ctx.faultContact then
  local g=V.protect(p,{x=p.x,y=p.y,z=p.z,heading=p.heading,travel=true,radarAdvisory=true,climbLimit=0,descentLimit=0})
  if g.emergencyBrake then g.inhibitLift=true;g.collisionLift=nil;return g end
 end
 local y=A.finite(ctx.faultHoldY) and ctx.faultHoldY or p.y
 if not p.hasPoseInterval then
  local g=stopGoal(p);g.noTranslate=true;return g
 end
 return V.recoveryGoal(p,y,true)
end
function S:evaluate(pose,intent,ctx,now)
 self.revision=self.revision+1
 local reasons={}
 local function reason(name) reasons[#reasons+1]=name end
 local d={revision=self.revision,generation=ctx.generation,producedAt=now,validUntil=now,
  sensorRevision=pose and pose.sensorRevision,poseRevision=pose and pose.poseRevision,
  radarRevision=pose and pose.radarRevision,braking=pose and pose.braking,intentRevision=intent and intent.revision,
  permissions={stabilize=false,brake=false,translate=false,rotate=false,climb=false,descend=false},
  limits={maxHorizontalSpeed=0,maxClimbSpeed=0,maxDescentSpeed=0},
  reasons=reasons,mode='RESTRICTED'}
 if not Estimator.fresh(pose,now) then
  reason('POSE_INVALID_OR_STALE');d.mode=ctx.faultLatched and 'FAULT_LATCHED' or 'RECOVERY'
  d.stopDrive=true;self.last=d;return nil,d
 end
 local h=ctx.health or {}
 if intent and (intent.generation~=ctx.generation or not A.finite(intent.validUntil) or now>intent.validUntil) then reason('NAVIGATION_INTENT_EXPIRED');intent=nil end
 local g=intent and State.copy(intent.goal)
 local usingIntent=g~=nil
 if ctx.holdPending then
  reason('CAPTAIN_HOLD_PENDING');g=stopGoal(pose);usingIntent=false
 elseif ctx.faultLatched then
  reason('FAULT_LATCHED');g=faultRecoveryGoal(pose,ctx);usingIntent=false
 elseif ctx.movementAuthorized and ctx.liftRecovery and ctx.liftRecovery.generation==ctx.generation then
  reason(ctx.liftRecovery.transit and 'TRANSIT_VERTICAL_ARREST' or 'VERTICAL_RECOVERY')
  g=V.liftRecoveryGoal(pose,ctx.liftRecovery,intent and intent.goal);usingIntent=not not (g.transitArrest and intent)
 elseif ctx.recovery then
  reason('SENSOR_RECOVERY');g=recoveryGoal(pose,ctx);usingIntent=false
 elseif ctx.bootResume then
  reason('RESTART_OR_REVALIDATION_HOLD');g=recoveryGoal(pose,ctx);usingIntent=false
 elseif ctx.activeRoute and not g then
  reason('NAVIGATION_INTENT_UNAVAILABLE')
  g=stopGoal(pose)
 end
 if ctx.faultLatched and ctx.holdPending then reason('FAULT_LATCHED');g.noTranslate=true end
 if not ctx.movementAuthorized then reason('NO_ROUTE_AUTHORITY') end
 if h.gyroFault then reason('GYRO_UNAVAILABLE') end
 if h.blockDrive then reason('PROPULSION_UNAVAILABLE') end
 if h.degraded then reason('HARDWARE_DEGRADED') end
 d.requestedGoal=State.copy(g)
 local lost=g and g.arrivalAligned and not V.arrivalSafe(pose,g)
 local safe=V.protect(pose,g)

 local manual=usingIntent and ctx.movementAuthorized and not ctx.holdPending and not ctx.faultLatched and not ctx.recovery and not ctx.bootResume
  and not h.blockDrive and not h.gyroFault and h.capabilityAvailable~=false and safe and not safe.seaRecovery and not safe.recovery
  and g.manualOverride==ctx.manualOverride and (ctx.manualOverride=='forward' or ctx.manualOverride=='reverse')
 if g and g.manualOverride and not manual and safe and not safe.seaRecovery and not safe.recovery then
  safe=V.protect(pose,stopGoal(pose));reason('MANUAL_OVERRIDE_INHIBITED')
 end
 if safe and (not ctx.movementAuthorized or ctx.holdPending or ctx.faultLatched or ctx.bootResume or ctx.recovery) then safe.inhibitLift=true;safe.collisionLift=nil end
 if safe then
  safe.manualOverride=manual and ctx.manualOverride or nil
  if manual then reason('MANUAL_OVERRIDE');safe.noTranslate=nil end
 end
 local mode=experimental(safe,ctx,h,now,usingIntent and intent or nil)
 if mode then reason('DESTRUCTIVE_TEST_'..mode) end
 if usingIntent and capabilityRestricted(safe,ctx) then
  reason('CAPABILITY_INTERVAL_UNAVAILABLE');safe=capabilityHold(pose,safe,ctx.health)
 end
 if g and g.arrivalAligned and safe and not safe.arrivalAligned then lost=true end
 if lost then
  d.arrivalLost=true;reason('ARRIVAL_PERMISSION_LOST')
  safe=State.copy(safe or g);safe.arrivalAligned=false
  if not safe.emergencyBrake then safe.maneuverCoast=true end
  safe.y=math.min(C.guardY,math.max(pose.y,pose.y+math.max(0,-pose.vyWorld)*2))
  safe.climbLimit=.35;safe.descentLimit=0;safe.vlimit=.35
  safe=V.protect(pose,safe)
 end
 local radar=pose.radar
 if not radar or not A.finite(radar.time) or now<radar.time or now-radar.time>1 then reason('RADAR_STALE') end
 if safe and safe.radarHold then reason('RADAR_HOLD');d.radarHoldReason=safe.radarHoldReason or 'UNSPECIFIED' end
 if safe and safe.safetyResult then d.safetyResult=State.copy(safe.safetyResult) end
 if safe and safe.radarClimbBlocked then reason('CLIMB_BLOCKED') end
 if safe and safe.radarDescentBlocked then reason('DESCENT_BLOCKED') end
 if safe and safe.arrivalClearanceRecovery then reason('ARRIVAL_CLEARANCE_RECOVERY') end
 if safe and safe.seaRecovery then reason('SEA_FLOOR_RECOVERY') end
 if pose.brakeUnavailable then reason('BRAKE_UNAVAILABLE') end
 local p=d.permissions
 p.stabilize=not h.gyroFault
 local drive=p.stabilize and not h.blockDrive and not (safe and (safe.recovery or safe.seaRecovery))
 p.brake=not not (drive and not (safe and safe.noTranslate))
 p.positionHold=not not (drive and safe and not safe.noTranslate and not safe.brakeOnly and not ctx.movementAuthorized)
 p.translate=not not (drive and ctx.movementAuthorized and safe and (manual or not safe.noTranslate and not safe.brakeOnly and not safe.radarHold))
 p.rotate=not not (drive and ctx.movementAuthorized and safe and not safe.noTranslate and not safe.rotationBlocked)
 if p.translate then
  d.limits.maxHorizontalSpeed=not manual and safe.speedLimit or nil;d.limits.axisLimits=not manual and State.copy(safe.axisLimits) or nil
 end
 if p.stabilize and safe and safe.y then
  d.limits.maxClimbSpeed=safe.climbLimit or safe.vlimit or C.climbSpeed
  d.limits.maxDescentSpeed=math.min(safe.descentLimit or safe.vlimit or C.descentNear,V.seaSinkLimit(pose))
  p.climb=d.limits.maxClimbSpeed>0 and not safe.radarClimbBlocked
  p.descend=d.limits.maxDescentSpeed>0 and not safe.radarDescentBlocked and not safe.recovery and not safe.seaRecovery
 end
 d.mode=manual and 'MANUAL_OVERRIDE' or ctx.faultLatched and 'FAULT_LATCHED' or (ctx.recovery or ctx.bootResume or ctx.liftRecovery) and 'RECOVERY' or #reasons>0 and 'RESTRICTED' or 'NORMAL'
 d.validUntil=math.min(pose.time+C.sensorTimeout,now+C.goalTimeout,usingIntent and intent.validUntil or math.huge)
 if safe and pose.liftReserve and ((safe.curvedApproach or safe.climbTransit) and pose.liftReserve.quality=='RETAINED' or (p.translate or p.rotate or p.climb) and pose.liftReserve.source=='COMMAND_KINETIC_INTERVAL') then
  d.validUntil=math.min(d.validUntil,pose.liftReserve.validUntil or now)
 end
 d.goal=State.copy(safe);d.healthDriveAllowed=not h.blockDrive;d.healthGyroAllowed=not h.gyroFault
 self.last=d
 return safe,d
end
function S:view() return self.last end
function S.valid(d,pose,generation,now,health,out)
 if not d or d.generation~=generation then return false,'GENERATION' end
 if not Estimator.fresh(pose,now) then return false,'POSE_INVALID_OR_STALE' end
 if now<d.producedAt or now>d.validUntil then return false,'LEASE_EXPIRED' end
 if pose.poseRevision~=d.poseRevision then return false,'POSE_REVISION' end
 if health and ((d.healthDriveAllowed and health.blockDrive) or (d.healthGyroAllowed and health.gyroFault)) then return false,'HARDWARE_AUTHORITY' end
 if health and health.capabilityAvailable==false and d.permissions and (d.permissions.translate or d.permissions.rotate or d.permissions.descend and d.goal and d.goal.arrivalAligned) and not (d.goal and (d.goal.testActuation or d.goal.arrivalVerticalOnly and not health.blockDrive and not health.gyroFault and not health.transientOverstress)) and not P.advisoryCapability(d.goal,health) then return false,'CAPABILITY_INTERVAL_UNAVAILABLE' end
 if d.goal and d.goal.testActuation then return true end
 if d.goal and d.goal.manualOverride then

  if pose.radarRevision==d.radarRevision and not P.brakeWeaker(d.braking,pose.braking) then return true end
  local safe=V.protect(pose,d.goal)
  if not safe or safe.seaRecovery then return false,'SEA_FLOOR_RECOVERY' end
  if not d.goal.radarClimbBlocked and safe.radarClimbBlocked then return false,'CLIMB_BLOCKED' end
  if not d.goal.radarDescentBlocked and safe.radarDescentBlocked then return false,'DESCENT_BLOCKED' end
  return true
 end
 if (pose.radarRevision~=d.radarRevision or P.brakeWeaker(d.braking,pose.braking)) and d.goal then
  local safe=V.protect(pose,d.goal)
  if safe and safe.axisLimits then
   for n,limit in pairs(safe.axisLimits) do
    local old=d.goal.axisLimits and d.goal.axisLimits[n]
    if limit<(old or math.huge)-.01 then
     local w=out and Mix.wrench(out)
     local demand=w and ({fore=w.forward,aft=-w.forward,port=w.side,starboard=-w.side})[n]
     local forward,side=P.body(pose,pose.vxWorld or 0,pose.vzWorld or 0)
     local velocity=({fore=forward,aft=-forward,port=side,starboard=-side})[n]
     if not demand or demand>1e-8 and math.max(0,velocity)+C.leaseSpeedReserve>=limit then return false,'AXIS_LIMIT_'..n end
    end
   end
  end
  if not safe then return false,'NO_SAFE_GOAL' end
  if d.goal.collisionLift~=safe.collisionLift then return false,'COLLISION_LIFT' end
  if d.goal.arrivalVerticalOnly and not safe.arrivalVerticalOnly then return false,'ARRIVAL_VERTICAL_LEASE' end
  if not d.goal.radarHold and safe.radarHold then return false,'RADAR_HOLD' end
  if not d.goal.rotationBlocked and safe.rotationBlocked then return false,'ROTATION_BLOCKED' end
  if d.goal.turnSideAuthorized and not safe.turnSideAuthorized then return false,'TURN_ASSIST_REVOKED' end
  if not d.goal.radarClimbBlocked and safe.radarClimbBlocked then return false,'CLIMB_BLOCKED' end
  if not d.goal.radarDescentBlocked and safe.radarDescentBlocked then return false,'DESCENT_BLOCKED' end
  if d.goal.arrivalAligned and (not safe.arrivalAligned or not V.arrivalSafe(pose,d.goal)) then return false,'ARRIVAL_PERMISSION_LOST' end
  if not d.goal.seaRecovery and safe.seaRecovery then return false,'SEA_FLOOR_RECOVERY' end
  if d.goal.reverseAuthorized and not safe.reverseAuthorized then return false,'REVERSE_REVOKED' end
  if d.goal.arrivalAligned and A.finite(safe.arrivalApprovedY) and A.finite(d.goal.y) and safe.arrivalApprovedY>d.goal.y then return false,'ARRIVAL_FLOOR_RAISED' end
  if d.goal.arrivalAligned and not d.goal.arrivalBraking and safe.arrivalBraking then return false,'ARRIVAL_BRAKING' end
  if A.finite(safe.precisionDriveLimit) and safe.precisionDriveLimit<(d.goal.precisionDriveLimit or math.huge) then return false,'PRECISION_CAP' end
  if d.goal.arrivalSideRPM and (safe.arrivalSideRPM or 0)<d.goal.arrivalSideRPM and (not out or math.abs(out.T1 or 0)>(safe.precisionDriveLimit or 0)) then return false,'ARRIVAL_SIDE_CAP' end
  if A.finite(safe.speedLimit) and safe.speedLimit<(d.goal.speedLimit or math.huge)-.01 then
   local w=out and Mix.wrench(out);local forward,side=P.body(pose,pose.vxWorld or 0,pose.vzWorld or 0)
   local function opposing(force,velocity) return math.abs(force)<1e-8 or math.abs(velocity)>.05 and force*velocity<0 end
   local counter=w and opposing(w.forward,forward) and opposing(w.side,side) and (pose.speed or 0)>.05
   if not w or not counter and math.max(pose.speed or 0,pose.motionBounds and pose.motionBounds.speed or 0)+C.leaseSpeedReserve>=safe.speedLimit then return false,'HORIZONTAL_SPEED_CAP' end
  end
  if A.finite(safe.forwardManeuverSpeed) and safe.forwardManeuverSpeed<(d.goal.forwardManeuverSpeed or math.huge)-.01 then return false,'FORWARD_MANEUVER_CAP' end
  if A.finite(safe.sideManeuverSpeed) and safe.sideManeuverSpeed<(d.goal.sideManeuverSpeed or math.huge)-.01 then return false,'SIDE_MANEUVER_CAP' end
 end
 return true
end
function S.gasGoal(pose,intent,ctx,now)
 if not Estimator.fresh(pose,now) or ctx.holdPending then return nil end
 if ctx.faultLatched or (ctx.movementAuthorized and ctx.liftRecovery and ctx.liftRecovery.generation==ctx.generation) then
  if not pose.hasPoseInterval or pose.tilt>=4 then return nil end
  local g=ctx.faultLatched and faultRecoveryGoal(pose,ctx) or V.liftRecoveryGoal(pose,ctx.liftRecovery,intent and intent.generation==ctx.generation and now<=intent.validUntil and intent.goal or nil)
  local safe=V.protect(pose,g)
  if not safe or safe.radarClimbBlocked then return nil end
  local radar=pose.radar;local gaps=R.clearances(pose)
  if not radar or not A.finite(radar.time) or now<radar.time or now-radar.time>1 or not gaps.ready or not A.finite(gaps.up) or gaps.up<=C.ceilingBrake then return nil end
  return safe
 end
 if ctx.health.gyroFault or ctx.health.blockDrive then return nil end
 if ctx.recovery or ctx.bootResume then
  if ctx.faultLatched then return nil end
  local g=recoveryGoal(pose,ctx)
  if not g.recoveryHold then return nil end
  return V.protect(pose,g)
 end
 if not intent or intent.generation~=ctx.generation or now>intent.validUntil then return nil end
 local g=State.copy(intent.goal)
 if g.arrivalAligned and not V.arrivalSafe(pose,g) then return nil end
 local safe=V.protect(pose,g)
 experimental(safe,ctx,ctx.health,now,intent)
 if capabilityRestricted(safe,ctx) then
  safe=capabilityHold(pose,safe,ctx.health)
 end
 if g.arrivalAligned and (not safe or not safe.arrivalAligned) then return nil end
 return safe
end
function S.gasValid(pose,original,latest,g,ctx,now,increasing,correcting)
 if correcting then
  local safe=S.gasGoal(pose,latest,ctx,now)
  if not safe or not increasing or safe.radarClimbBlocked or safe.testActuation
   or (not ctx.movementAuthorized and not safe.recoveryFillOnly) then return false end
  local radar=pose.radar;local gaps=R.clearances(pose)
  if not radar or not A.finite(radar.time) or now<radar.time or now-radar.time>1
   or not gaps.ready or not A.finite(gaps.up) or gaps.up<=C.ceilingBrake then return false end
 end
 if g and g.recoveryFillOnly then
  local safe=S.gasGoal(pose,g.transitArrest and latest or nil,ctx,now)
  return not not (increasing~=false and safe and safe.recoveryFillOnly)
 end
 if g and g.recoveryHold and (ctx.recovery or ctx.bootResume) then
  local safe=S.gasGoal(pose,nil,ctx,now)
  if not safe or not safe.recoveryHold then return false end
  if increasing==false and (pose.vyWorld<-.12 or safe.y>g.y+.1) then return false end
  if increasing==true and safe.radarClimbBlocked then return false end
  return true
 end
 if not original or not latest or original.generation~=ctx.generation
  or not A.finite(original.validUntil) then return false end
 if now>original.validUntil and (latest==original or not ctx.movementAuthorized
  or now>original.validUntil+C.gasInterval or not A.finite(latest.validUntil)
  or latest.validUntil<=original.validUntil or now>latest.validUntil
  or not g or g.testActuation) then return false end
 local safe=S.gasGoal(pose,latest,ctx,now)
 if not safe or not g then return false end
 if safe.collisionLift or g.collisionLift then return safe.collisionLift and g.collisionLift and increasing~=false end
 if safe.testActuation~=g.testActuation then return false end
 if g.testActuation then return true end
 if increasing==false and safe.motionConstraint=='CAPABILITY_INTERVAL' then return false end
 if increasing==false and V.liftDeficit(pose,safe,V.controlDiag(ctx.liftDiagnostic,pose,safe,ctx.generation,now)) then return false end
 if increasing==false and (V.arrivalGasHold(pose,safe) or V.arrivalGasHold(pose,g)) then return false end
 if increasing==true and g.balloonFill and not g.balloonFillBlocked and (not safe.balloonFill or safe.balloonFillBlocked) then return false end
 if increasing==false and safe.balloonFill and not safe.balloonFillBlocked then return false end
 if increasing==true and safe.radarClimbBlocked then return false end
 if increasing==false and (safe.seaRecovery or safe.recoveryFillOnly
  or safe.radarDescentBlocked and not (safe.radarClimbBlocked and pose.vyWorld>.12)) then return false end
 if now>original.validUntil then
  if not A.finite(g.y) or not A.finite(safe.y) or math.abs(g.y-safe.y)>C.gasGoalMatchTolerance
   or not not g.arrivalAligned~=not not safe.arrivalAligned
   or not not g.alignmentHold~=not not safe.alignmentHold or not not g.verticalCoordinated~=not not safe.verticalCoordinated then return false end
 end
 if increasing==true and pose.vyWorld<-.12 and not safe.radarClimbBlocked then
  local permitted=math.max(0,-V.goal(pose,safe))
  if safe.arrivalBraking or safe.radarDescentBlocked or safe.seaRecovery or safe.recoveryFillOnly
   or -pose.vyWorld>math.max(.5,permitted+.15) then return true end
 end
 if g.arrivalAligned and (not safe.arrivalAligned or not V.arrivalSafe(pose,g)) then return false end
 if increasing==false and g.transitDescent then
  local old=V.protect(pose,g)
  if not old or old.radarDescentBlocked or not old.transitDescent then return false end
 end
 if increasing==true and A.finite(g.y) and A.finite(safe.y)
  and g.y-safe.y>C.gasGoalMatchTolerance and safe.y<pose.y then return false end
 if increasing==false and A.finite(g.y) and A.finite(safe.y)
  and safe.y-g.y>C.gasGoalMatchTolerance and safe.y>pose.y then return false end
 if increasing~=nil and not not g.recoveryFillOnly~=not not safe.recoveryFillOnly then return false end
 if g.y and g.y<pose.y then
  local bound=g.arrivalAligned and safe.arrivalApprovedY or safe.y
  if not A.finite(bound) or (g.arrivalAligned and bound>g.y) or (not g.arrivalAligned and bound>g.y+C.gasGoalMatchTolerance)
   or (safe.descentLimit==0 and g.descentLimit~=0)
   or (safe.arrivalBraking and not g.arrivalBraking) then return false end
 end
 return true
end
return S

