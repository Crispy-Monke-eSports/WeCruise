-- Conservative load-dependent envelope; no changes to the calibrated attitude PID.
local A=require('domination_math');local C=require('domination_config');local Mix=require('domination_mixer');local P={}
function P.physics(s,now)
 local p=s.physics;local observed=now or s.observedAt or s.time
 if p and A.finite(p.time) and observed>=p.time and observed-p.time<=C.physicsMaxAge and A.finite(p.mass) and p.mass>0 then return p end
end
-- Surveyed S rotors act along body Y. Project that axis into world Y;
-- a horizontal or inverted lift bank has no positive vertical authority.
function P.upProjection(s)
 local q=s.q
 if not q or not A.finite(q.w) or not A.finite(q.x) or not A.finite(q.y) or not A.finite(q.z) then return nil end
 local _,up=A.rot(q,0,1,0)
 return A.clamp(up,-1,1)
end
-- Estimate only spare propeller command authority, not total buoyancy or
-- measured thrust. Gas/pressure/mass qualify it; observed acceleration is
-- independently derived from consecutive fresh kinematic samples.
function P.observeLift(state,s,gas,health,diag,now)
 local last=state.last
 local dt=last and s.time-last.time
 local acceleration
 if s.hasPoseInterval and A.finite(s.vyWorld) and dt and dt>=.02 and dt<=C.sensorTimeout and last.source==s.linearSource then
  local a=(s.vyWorld-last.vy)/dt
  if A.finite(a) and math.abs(a)<=10 then
   acceleration=(state.acceleration or a)+(a-(state.acceleration or a))*dt/(.5+dt)
  end
 end
 state.acceleration=acceleration
 state.last=s.hasPoseInterval and A.finite(s.vyWorld) and {time=s.time,vy=s.vyWorld,source=s.linearSource} or nil
 local result={quality='UNKNOWN',estimatedAt=now,observedAcceleration=acceleration}
 if diag and diag.testActuation then state.last=nil;state.acceleration=nil;result.observedAcceleration=nil;return result end
 local p=P.physics(s,now)
 local up=P.upProjection(s)
 if not gas or not gas.ready or not A.finite(gas.time) or gas.time>now or now-gas.time>4 or not A.finite(gas.volume) then return result end
 result.gasVolume=gas.volume
 if not p or not A.finite(s.pressure) or s.pressure<C.pressureMin or not up or not health or health.gyroFault
  or not A.finite(health.time) or health.time>now or now-health.time>C.healthTimeout then return result end
 local cap=health.stressCaps and health.stressCaps.lift
 cap=A.finite(cap) and A.clamp(cap,0,C.liftHigh) or C.liftHigh
 local headroom=0
 for _,name in ipairs({'S1','S2','S3','S4'}) do
  local motor=health.motors and health.motors[name]
  if not motor or motor.error or motor.hasSource~=true or motor.overstress~=false
   or not A.finite(motor.target) or motor.target*C.liftSign[name]<0 or math.abs(motor.target)>C.liftMax then return result end
  headroom=headroom+math.max(0,Mix.force(cap)-Mix.force(math.abs(motor.target)))/4
 end
 result.rpmCap=cap;result.projection=up
 result.headroom=headroom*math.max(0,up)*A.clamp(s.pressure/C.pressureReference,0,1)*math.min(1,C.referenceMass/p.mass)
 result.quality=acceleration and 'OBSERVED' or 'ESTIMATED'
 return result
end
function P.lift(s)
 local r=s.liftReserve
 local now=s.observedAt or s.time
 if r and r.quality~='UNKNOWN' and A.finite(r.estimatedAt) and A.finite(now) and math.abs(now-r.estimatedAt)<=C.sensorTimeout
  and A.finite(r.headroom) then return r end
end
function P.factor(s)
 local p=P.physics(s);local pressure=A.finite(s.pressure) and A.clamp(s.pressure/C.pressureReference,.1,1) or .5
 return math.min(1,p and C.referenceMass/p.mass or .5)*pressure
end
function P.brake(s,emergency,flightModel)
 local baseline=(emergency and C.emergencyBrakeAccel or C.brakeAccel)*P.factor(s)*(s.brakeFactor or 1)
 local learned=flightModel and flightModel.brake
 if A.finite(learned) and learned>0 then return math.max(.01,math.min(baseline,learned*P.factor(s))) end
 return baseline
end
function P.turn(s)
 local p=P.physics(s);local row=p and p.inertia and p.inertia[2];local inertia=type(row)=='table' and row[2]
 local ratio=A.finite(inertia) and inertia>0 and C.referenceYawInertia/inertia or .5
 return math.sqrt(math.min(P.factor(s),ratio,1))
end
-- Never increase the braking model on the basis of a short favorable observation.
function P.observeBrake(state,s,diag)
 local prev=state.previous;state.previous=s
 local forward=diag and diag.appliedMain and diag.appliedMain*C.forwardSign
 local aligned=math.abs(s.yawRate or 0)<.5 and s.tilt<2
 -- Reverse propulsion is not a forward braking experiment.
 local function forwardMoving(p)
  if not p or not A.finite(p.heading) or not A.finite(p.vxWorld) or not A.finite(p.vzWorld) then return true end
  local longitudinal=P.body(p,p.vxWorld,p.vzWorld);return longitudinal>0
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
-- Shared route accounting. Estimates rank local choices, not permissions.
-- Use calibrated upper bounds conservatively; no altitude speed bonus until
-- comparable, held-out Minecraft runs establish one.
function P.stopDistance(speed,accel,delay)
 return speed*delay+speed*speed/(2*accel)
end
function P.stopSpeed(distance,accel,delay)
 local response=accel*delay
 return math.max(0,math.sqrt(response*response+2*accel*math.max(0,distance))-response)
end
function P.body(s,dx,dz)
 local h=math.rad(s.heading);local sh,ch=math.sin(h),math.cos(h)
 return dx*sh+dz*ch,dx*ch-dz*sh
end
local function legSeconds(distance,speed,cap,accel,brake)
 if distance<=.02 then return math.abs(speed)/brake end
 local adjustment=0
 if speed<0 then
  adjustment=-speed/brake;distance=distance+speed*speed/(2*brake);speed=0
 elseif speed*speed/(2*brake)>=distance then return speed/brake
 elseif speed>cap then
  adjustment=(speed-cap)/brake;distance=distance-(speed*speed-cap*cap)/(2*brake);speed=cap
 end
 local peak=math.min(cap,math.sqrt((2*distance+speed^2/accel)/(1/accel+1/brake)))
 local ramp=(peak*peak-speed*speed)/(2*accel)+peak*peak/(2*brake)
 return adjustment+(peak-speed)/accel+peak/brake+math.max(0,distance-ramp)/math.max(.02,peak)
end
local function turnSeconds(s,from,to)
 local angle=math.abs(A.angle(to,from))
 if angle<.1 then return 0 end
 local rate=math.max(.25,C.alignRate*P.turn(s))
 return legSeconds(angle,0,rate,C.alignAccel*P.factor(s),C.alignAccel*P.factor(s))+C.alignSettle
end
function P.routeSeconds(s,d,arrivalHeading,mode)
 local dx,dz=d.x-s.x,d.z-s.z
 local dist=A.norm(dx,dz);local forward,side=P.body(s,dx,dz)
 local vh,vs=P.body(s,s.vxWorld or 0,s.vzWorld or 0)
 local a=P.brake(s)
 local course=dist>.1 and math.deg(math.atan2(dx,dz)) or s.heading
 local transit,departTurn,finalHeading
 if mode=='reverse' then
  transit=legSeconds(dist,-vh,C.reverseCorrectionSpeed,a,a)+C.brakeDelay
  finalHeading=s.heading
 elseif mode=='local' then
  local sideRate=C.localManeuverSpeed*.6 -- not an isolated T1 peak
  local sideAccel=a*.2
  transit=math.max(
   legSeconds(math.abs(forward),forward<0 and -vh or vh,C.localManeuverSpeed,a,a),
   legSeconds(math.abs(side),side<0 and -vs or vs,sideRate,sideAccel,sideAccel))+C.brakeDelay
  finalHeading=s.heading
 else
  local along=dist>.1 and (dx*(s.vxWorld or 0)+dz*(s.vzWorld or 0))/dist or 0
  local cap=C.referenceSpeed*math.sqrt(P.factor(s))
  departTurn=turnSeconds(s,s.heading,course)
  transit=legSeconds(dist,departTurn>0 and 0 or along,cap,a,a)+C.brakeDelay
  finalHeading=course
 end
 local arrivalTurn=turnSeconds(s,finalHeading,arrivalHeading or finalHeading)
 return (departTurn or 0)+transit+arrivalTurn
end
function P.cruiseChoice(s,d,arrivalHeading,minimum,maximum,landingY)
 -- Evaluating the normal altitude and a safe lower one is sufficient:
 -- without a measured speed-vs-height slope, intermediates cannot beat
 -- the lower safe candidate on climb/descent plus identical transit.
 if maximum<=minimum then return maximum end
 local function cost(y)
  local factor=math.sqrt(P.factor(s))
  local rise=math.max(0,y-s.y)/math.max(.05,C.climbSpeed*factor)
  local fall=math.max(0,y-landingY)/math.max(.05,C.descentNear*factor)
  return rise+P.routeSeconds(s,d,arrivalHeading,'forward')+fall
 end
 return cost(minimum)<cost(maximum) and minimum or maximum
end
function P.remaining(m,s,g,target)
 if not m.dest or not g or g.radarHold or g.radarClimbBlocked or g.radarDescentBlocked or m.testFlight or m.avoid or m.avoidBlocked
  or m.siteSearch or m.liftHold or s.brakeUnavailable or not P.physics(s)
  or not s.radar or not s.radar.ready or not A.finite(s.radar.time) or s.radar.time>s.time or s.time-s.radar.time>1 then return nil end
 local phase=m.phase
 if phase~='DEPART' and phase~='REALIGN' and phase~='CRUISE' and phase~='ALT_HOLD' and phase~='ALIGN' and phase~='DESCEND' then return nil end
 local d=m.dest
 if not A.finite(target) then return nil end
 local climb=phase=='DEPART' and math.max(0,(m.departY or s.y)-s.y) or 0
 local travelY=(phase=='ALIGN' or phase=='DESCEND') and s.y or math.max(s.y,g.y or s.y)
 local delay=phase=='DEPART' and 2 or 0
 local route
 if phase=='ALIGN' or phase=='DESCEND' then
  route=(m.arrivalAligned and 0 or turnSeconds(s,s.heading,m.arrivalHeading or s.heading))
 else
  route=P.routeSeconds(s,d,m.arrivalHeading,g.reverseAuthorized and g.reverseCorrection and 'reverse' or m.localManeuver and 'local' or 'forward')
 end
 local fall=math.max(0,travelY-target)
 local slow=math.min(fall,2)
 local near=math.min(math.max(0,fall-slow),C.descentCushion-slow)
 local open=math.max(0,fall-slow-near)
 local factor=math.sqrt(P.factor(s))
 return climb/math.max(.05,g.climbLimit or C.climbSpeed)+route+open/(C.descentMax*factor)+near/C.descentNear+slow/C.descentFinal+delay+C.arrivalAlignDwell+C.arrivalVerifiedDwell
end
function P.cruise(m)return m.effectiveCruiseY or C.cruiseY end
function P.departTolerance() return C.departAltitudeTolerance end
function P.update(m,s,gas,diag,floor,now)
 if not m.dest then return end
 -- Compare independently sampled telemetry against the evaluation clock, not the earlier pose timestamp.
 local observed=now or s.observedAt or s.time
 local p=P.physics(s,observed);local target=m.arrivalRepositionY or m.approachTransitY or P.cruise(m)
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
 elseif P.lift(s) and P.lift(s).headroom<=0 then reason='NO_PROPULSION_RESERVE'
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
 if (not m.approachTransitY and (s.vyWorld<-.35 or (m.phase~='DEPART' and s.y<target-3))) or plateau then m.liftHold=true end
 if m.liftHold and m.reserveReady and math.abs(s.y-(m.phase=='DEPART' and m.departY or target))<=P.departTolerance() then m.liftHold=nil end
 m.performance=m.liftHold and 'LIFT_LIMITED' or (target<C.cruiseY and 'ADAPTIVE_CRUISE' or 'NORMAL')
end

-- Bounded observations of one Domination, not an extra control authority.
-- Readback is an RPM setpoint, not measured thrust. Rates come from pose;
-- learn only if there are no signs of stalled/overloaded drive or saturation.
local adaptable={'accel','brake','yaw','vertical','mainForward','mainReverse','sidePositive','sideNegative'}
local motors={'M1','M2','S1','S2','S3','S4','T1'}
local coefficients={accel=4,brake=5,yaw=45,vertical=4,mainForward=256,mainReverse=256,sidePositive=1000,sideNegative=1000}
local function whenFresh(timestamp,now,window)
 return A.finite(timestamp) and timestamp<=now and now-timestamp<=window
end
local function modelRow(s,g,d,h,gas,cmd,now,generation)
 if not (s and g and d and h and gas and cmd and s.poseValid~=false and s.hasPoseInterval~=false
   and whenFresh(s.time,now,C.sensorTimeout) and whenFresh(d.controlTime,now,.25)
   and whenFresh(h.time,now,math.min(C.healthTimeout,1.25)) and whenFresh(gas.time,now,4)
   and gas.ready and not gas.fault and not gas.degraded and A.finite(gas.volume)
   and s.radar and s.radar.ready and whenFresh(s.radar.time,now,1)
   and not (h.degraded or h.blockDrive or h.gyroFault or h.transientOverstress or
    d.warning or d.saturated or d.stressLimited or d.testOverride or d.testActuation or
    g.testStage or g.testActuation or g.recovery or g.recoveryHold or g.avoidance or g.searchMovement or
    g.radarHold or g.radarClimbBlocked or g.radarDescentBlocked or g.seaRecovery)
   and A.finite(s.pressure) and s.pressure>=C.pressureMin and A.finite(s.tilt) and s.tilt<2
   and A.finite(s.heading) and A.finite(s.yawRate) and A.finite(s.vxWorld) and A.finite(s.vzWorld)
   and A.finite(s.vyWorld) and A.finite(d.collective)) then return end
 local physics=P.physics(s,now)
 if not physics then return end
 local rows=h.motors or {}
 for _,n in ipairs(motors) do
  local m=rows[n]
  if not (m and not m.error and m.overstress==false and A.finite(m.target) and A.finite(cmd[n])
    and math.abs(cmd[n]-m.target)<=C.motorTolerance and
    (math.abs(m.target)<=5 or m.hasSource==true and A.finite(m.speed) and math.abs(m.speed)>=.1)) then return end
 end
 local heading=math.rad(s.heading)
 return {time=s.time,mass=physics.mass,pressure=s.pressure,gas=gas.volume,factor=P.factor(s),
  forward=s.vxWorld*math.sin(heading)+s.vzWorld*math.cos(heading),
  side=s.vxWorld*math.cos(heading)-s.vzWorld*math.sin(heading),
  vertical=s.vyWorld,yaw=s.yawRate,heading=s.heading,
  main=(rows.M1.target+rows.M2.target)*C.forwardSign/2,
  differential=(rows.M1.target-rows.M2.target)/2,sideRPM=rows.T1.target*C.sideSign,
  collective=d.collective,cruise=d.cruise and g.travel and not g.brakeOnly and not g.arrivalBraking,
  sideTravel=g.localTranslation and not g.travel and not g.brakeOnly and not g.arrivalAligned,
  verticalTarget=d.desiredV,braking=d.emergencyBrake or g.brakeOnly or g.arrivalBraking,
  noTranslate=g.noTranslate,generation=generation}
end
local function measure(state,key,value,now)
 if not A.finite(value) or value<=0 or value>coefficients[key] then return end
 local entry=state[key]
 if not entry or now-entry.at>45 then
  entry={n=1,mean=value,error=0,at=now};state[key]=entry
 else
  entry.n=math.min(24,entry.n+1)
  local delta=value-entry.mean
  entry.mean=entry.mean+delta/math.min(8,entry.n)
  entry.error=entry.error+(math.abs(delta)-entry.error)/math.min(8,entry.n)
  entry.at=now
 end
 if key=='brake' and entry.n>=6 and entry.error<.35*entry.mean then
  entry.safe=math.min(entry.safe or math.huge,math.max(.02,.75*(entry.mean-entry.error)))
 end
 state.dirty=true
end
local function same(a,b)
 return a and a.generation==b.generation and a.cruise==b.cruise and a.sideTravel==b.sideTravel and a.braking==b.braking
  and a.noTranslate==b.noTranslate and math.abs(a.mass-b.mass)<=.02*b.mass and math.abs(a.pressure-b.pressure)<=.03*b.pressure
  and math.abs(a.gas-b.gas)<=math.max(2,.02*b.gas)
  and math.abs(a.main-b.main)<=12 and math.abs(a.differential-b.differential)<=12
  and math.abs(a.sideRPM-b.sideRPM)<=12 and math.abs(a.collective-b.collective)<=8
end
function P.observeFlightModel(state,s,g,diag,health,gas,cmd,now,generation)
 if not A.finite(now) or state.checked and now<=state.checked then return state.output end
 if state.checked and now-state.checked<.45 then return state.output end
 state.checked=now
 local nextRow=modelRow(s,g,diag,health,gas,cmd,now,generation)
 local prev=state.prev;state.prev=nextRow
 if nextRow and same(prev,nextRow) then
  local q=nextRow;local dt=q.time-prev.time
  if dt>=.2 and dt<=1.2 then
   local df=(q.forward-prev.forward)/dt;local ds=(q.side-prev.side)/dt;local dv=(q.vertical-prev.vertical)/dt
   local dq=(math.abs(prev.yaw)-math.abs(q.yaw))/dt
   local straight=math.abs(q.yaw)<.5 and math.abs(prev.yaw)<.5 and
    math.abs((q.heading-prev.heading+180)%360-180)<1 and math.abs(q.differential)<=24 and math.abs(q.vertical)<.25
   local factor=math.max(.1,q.factor)
   if straight and math.abs(q.sideRPM)<=16 and math.abs(q.side)<.25 then
    if q.main>=48 and q.cruise and q.forward>.5 and df>.02 and q.main<C.mainMax-8 then
     measure(state,'accel',df/(factor*q.main/C.mainMax),now)
    elseif q.braking and q.main<=-48 and q.forward>1 and prev.forward>1 and df<-.02 then
     measure(state,'brake',-df/factor,now)
    elseif q.cruise and q.main*q.forward>0 and math.abs(q.forward)>=1 and math.abs(df)<.10
      and math.abs(q.main)>=24 and math.abs(q.main)<C.mainMax-8 then
     measure(state,q.forward>0 and 'mainForward' or 'mainReverse',
      math.abs(q.main/q.forward)*math.sqrt(factor/C.localSideReferenceFactor),now)
    end
   end
   if q.sideTravel and straight and math.abs(q.main)<16 and math.abs(q.forward)<.25 and q.side*q.sideRPM>0
     and math.abs(q.side)>.08 and math.abs(ds)<.06 and math.abs(q.sideRPM)>=16 and math.abs(q.sideRPM)<C.sideMax-8 then
    measure(state,q.side>0 and 'sidePositive' or 'sideNegative',
     math.abs(q.sideRPM/q.side)*math.sqrt(factor/C.localSideReferenceFactor),now)
   end
   if not q.braking and q.noTranslate and q.yaw*prev.yaw>0 and math.abs(q.yaw)>.5 and
     math.abs(q.main)<=16 and math.abs(q.sideRPM)<=16 and math.abs(q.differential)>=24 and q.differential*C.yawSign*q.yaw<0 and dq>0 then
    measure(state,'yaw',dq,now)
   end
   if q.noTranslate and not q.braking and A.finite(q.verticalTarget) and math.abs(q.verticalTarget)>.2
     and dq<.5 and math.abs(q.yaw)<.5 and math.abs(q.main)<=16 and math.abs(q.sideRPM)<=16 and dv*q.verticalTarget>0 then
    measure(state,'vertical',math.abs(dv),now)
   end
  end
 end
 local qualified,expired=false,false
 for _,k in ipairs(adaptable) do
  local t=state[k]
  if t and now-t.at>45 then state[k]=nil;expired=true end
  if state[k] and state[k].n>=6 and state[k].error<.35*state[k].mean then qualified=true end
 end
 if not qualified then state.output=nil;state.control=nil;return end
 if not state.output or state.dirty or expired then
  local output={version=1,quality={}}
  for _,k in ipairs(adaptable) do
   local t=state[k]
   if t and t.n>=6 and t.error<.35*t.mean then
    output[k]=k=='brake' and t.safe or t.mean
    output.quality[k]={count=t.n,residual=t.error,lastObservation=t.at}
   end
  end
  state.output=output;state.dirty=nil
  if output.brake or output.mainForward or output.sidePositive or output.sideNegative then
   state.control={version=1,brake=output.brake,mainForward=output.mainForward,
    sidePositive=output.sidePositive,sideNegative=output.sideNegative}
  else state.control=nil end
 end
 return state.output
end

return P
