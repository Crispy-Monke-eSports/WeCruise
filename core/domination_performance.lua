-- Conservative load-dependent envelope; no changes to the calibrated attitude PID.
local A=require('domination_math');local C=require('domination_config');local P={}
function P.physics(s)
 local p=s.physics
 if p and A.finite(p.time) and s.time>=p.time and s.time-p.time<=C.physicsMaxAge and A.finite(p.mass) and p.mass>0 then return p end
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
function P.update(m,s,gas,diag,floor)
 if not C.fixedRadarLayout or not m.dest then return end
 local p=P.physics(s);local target=P.cruise(m)
 local flight=m.phase=='DEPART' or m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN'
 if not flight then m.performance='NORMAL';m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;return end
 local gasFresh=gas and (not gas.time or (s.time>=gas.time and s.time-gas.time<=4))
 local stable=gasFresh and gas.ready and p and A.finite(s.pressure) and s.pressure>=C.pressureMin and diag and A.finite(diag.collective) and not diag.saturated and diag.collective<C.liftReserveCollective and math.abs(s.vyWorld)<=.25 and s.tilt<2
 if stable then m.reserveSince=m.reserveSince or s.time else m.reserveSince=nil end
 m.reserveReady=m.reserveSince~=nil and s.time-m.reserveSince>=C.liftReserveDwell
 local plateau=gasFresh and gas.full and diag and A.finite(diag.collective) and (diag.saturated or diag.collective>=C.liftReserveCollective) and math.abs(s.vyWorld)<=.08 and s.tilt<2 and s.speed<=.3
 if plateau then m.plateauSince=m.plateauSince or s.time else m.plateauSince=nil end
 if m.plateauSince and s.time-m.plateauSince>=C.liftPlateauDwell then
  local r=s.radar
  local minimum=math.max(floor+C.takeoffClearance,r and r.kind=='terrain' and r.surfaceRefY+C.takeoffClearance or floor+C.takeoffClearance)
  local candidate=math.min(target,s.y-C.liftAltitudeReserve)
  if r and r.ready and candidate>=minimum and candidate<target-1 then
   m.effectiveCruiseY=candidate;m.departY=candidate;m.departSettled=nil;m.phase='DEPART'
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.liftHold=true;m.reserveReady=false;m.reserveSince=nil;m.plateauSince=nil
   m.performance='ADAPTIVE_CRUISE';return
  end
  m.liftHold=true;m.performance='INSUFFICIENT_LIFT';return
 end
 if not p or not A.finite(s.pressure) then m.liftHold=true;m.performance='PHYSICS_UNAVAILABLE';return end
 if s.vyWorld<-.35 or (m.phase~='DEPART' and s.y<target-3) or plateau then m.liftHold=true end
 if m.liftHold and m.reserveReady and math.abs(s.y-(m.phase=='DEPART' and m.departY or target))<=1 then m.liftHold=nil end
 m.performance=m.liftHold and 'LIFT_LIMITED' or (target<C.cruiseY and 'ADAPTIVE_CRUISE' or 'NORMAL')
end
return P
