-- Conservative load-dependent envelope; no changes to the calibrated attitude PID.
local A=require('domination_math');local C=require('domination_config');local P={}
function P.physics(s,now)
 local p=s.physics;local observed=now or s.observedAt or s.time
 if p and A.finite(p.time) and observed>=p.time and observed-p.time<=C.physicsMaxAge and A.finite(p.mass) and p.mass>0 then return p end
end
function P.factor(s)
 if not C.fixedRadarLayout then return 1 end
 local p=P.physics(s);local pressure=A.finite(s.pressure) and A.clamp(s.pressure/C.pressureReference,.1,1) or .5
 return math.min(1,p and C.referenceMass/p.mass or .5)*pressure
end
function P.brake(s)
 return C.brakeAccel*P.factor(s)*(C.fixedRadarLayout and (s.brakeFactor or 1) or 1)
end
function P.turn(s)
 if not C.fixedRadarLayout then return 1 end
 local p=P.physics(s);local ratio=p and p.inertia and C.referenceYawInertia/p.inertia[2][2] or .5
 return math.sqrt(math.min(P.factor(s),ratio,1))
end
-- Never increase the braking model on the basis of a short favorable observation.
function P.observeBrake(state,s,diag)
 if not C.fixedRadarLayout then return end
 local prev=state.previous;state.previous=s
 local forward=diag and diag.appliedMain and diag.appliedMain*C.forwardSign
 local aligned=math.abs(s.yawRate or 0)<.5 and s.tilt<2
 -- Reverse propulsion is not a forward braking experiment.
 local function forwardMoving(p)
  if not p or not A.finite(p.heading) or not A.finite(p.vxWorld) or not A.finite(p.vzWorld) then return true end
  local h=math.rad(p.heading);return p.vxWorld*math.sin(h)+p.vzWorld*math.cos(h)>0
 end
 aligned=aligned and not (diag and diag.reverseActive) and forwardMoving(s) and forwardMoving(prev)
 if prev and s.time>prev.time and s.time-prev.time<=1 and forward and forward<=-32 and aligned and s.speed>1 and prev.speed>1 then
  local dt=s.time-prev.time
  state.brakeTime=(state.brakeTime or 0)+dt
  state.brakeChange=(state.brakeChange or 0)+prev.speed-s.speed
  if state.brakeTime>=3 then
   local actual=state.brakeChange/state.brakeTime
   if actual<=.01 then state.brakeUnavailable=true end
   state.brakeFactor=math.min(state.brakeFactor or 1,A.clamp(.75*actual/(C.brakeAccel*P.factor(s)),.1,1))
   state.brakeTime,state.brakeChange=0,0
  end
 else state.brakeTime,state.brakeChange=0,0 end
 return state.brakeFactor
end
function P.cruise(m)return m.effectiveCruiseY or C.cruiseY end
function P.departTolerance() return C.fixedRadarLayout and C.departAltitudeTolerance or 1 end
function P.update(m,s,gas,diag,floor,now)
 if not C.fixedRadarLayout or not m.dest then return end
 -- Compare independently sampled telemetry against the evaluation clock, not the earlier pose timestamp.
 local observed=now or s.observedAt or s.time
 local p=P.physics(s,observed);local target=m.arrivalRepositionY or P.cruise(m)
 local flight=m.phase=='DEPART' or m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN'
 if not flight then m.performance='NORMAL';m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reserveReady=nil;m.reserveReason=nil;m.reserveSeconds=nil;return end
 local gasFresh=gas and (gas.time==nil or (A.finite(gas.time) and observed>=gas.time and observed-gas.time<=4))
 local reason
 if not gasFresh then reason='GAS_STALE'
 elseif not gas.ready then reason='GAS_NOT_READY'
 elseif not p then reason='PHYSICS_STALE'
 elseif not A.finite(s.pressure) or s.pressure<C.pressureMin then reason='PRESSURE'
 elseif not diag or not A.finite(diag.collective) then reason='NO_COLLECTIVE'
 elseif diag.saturated then reason='GYRO_SATURATED'
 elseif diag.collective>=C.liftReserveCollective then reason='COLLECTIVE_HIGH'
 elseif math.abs(s.vyWorld)>.25 then reason='VERTICAL_SPEED'
 elseif s.tilt>=2 then reason='TILT' end
 if not reason then m.reserveSince=m.reserveSince or s.time else m.reserveSince=nil end
 m.reserveSeconds=m.reserveSince and math.max(0,s.time-m.reserveSince) or 0
 m.reserveReady=m.reserveSeconds>=C.liftReserveDwell
 m.reserveReason=reason or (m.reserveReady and 'READY' or 'DWELL')
 local plateau=gasFresh and gas.full and diag and A.finite(diag.collective) and (diag.saturated or diag.collective>=C.liftReserveCollective) and math.abs(s.vyWorld)<=.08 and s.tilt<2 and s.speed<=.3
 if plateau then m.plateauSince=m.plateauSince or s.time else m.plateauSince=nil end
 if m.plateauSince and s.time-m.plateauSince>=C.liftPlateauDwell then
  local r=s.radar
  local minimum=math.max(floor+C.takeoffClearance,r and r.kind=='terrain' and r.surfaceRefY+C.takeoffClearance or floor+C.takeoffClearance)
  local candidate=math.min(target,s.y-C.liftAltitudeReserve)
  if not m.arrivalReposition and r and r.ready and candidate>=minimum and candidate<target-1 then
   m.effectiveCruiseY=candidate;m.departY=candidate;m.departSettled=nil;m.phase='DEPART'
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.liftHold=true;m.reserveReady=false;m.reserveSince=nil;m.reserveSeconds=0;m.reserveReason='ADAPTIVE_SETTLE';m.plateauSince=nil
   m.performance='ADAPTIVE_CRUISE';return
  end
  m.liftHold=true;m.performance='INSUFFICIENT_LIFT';return
 end
 if not p or not A.finite(s.pressure) then m.liftHold=true;m.performance='PHYSICS_UNAVAILABLE';return end
 if s.vyWorld<-.35 or (m.phase~='DEPART' and s.y<target-3) or plateau then m.liftHold=true end
 if m.liftHold and m.reserveReady and math.abs(s.y-(m.phase=='DEPART' and m.departY or target))<=P.departTolerance() then m.liftHold=nil end
 m.performance=m.liftHold and 'LIFT_LIMITED' or (target<C.cruiseY and 'ADAPTIVE_CRUISE' or 'NORMAL')
end
return P
