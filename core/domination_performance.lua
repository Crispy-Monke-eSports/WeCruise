-- Conservative load-dependent envelope; no changes to the calibrated attitude PID.
local A=require('domination_math');local C=require('domination_config');local Mix=require('domination_mixer');local Kinetic=require('domination_kinetic');local rotors=require('domination_rotor_profile').rotors;local P={}
function P.physics(s,now)
 local p=s.physics;local observed=now or s.observedAt or s.time
 if p and A.finite(p.time) and observed>=p.time and observed-p.time<=C.physicsMaxAge and A.finite(p.mass) and p.mass>0 then return p end
end
-- Surveyed S rotors act along body Y. Project that axis into world Y;
function P.upProjection(s)
 local q=s.q
 if not q or not A.finite(q.w) or not A.finite(q.x) or not A.finite(q.y) or not A.finite(q.z) then return nil end
 local _,up=A.rot(q,0,1,0)
 return A.clamp(up,-1,1)
end
-- Estimate only spare propeller command authority, not total buoyancy or
function P.observeLift(state,s,gas,health,diag,now,bearings,generation,interval,intervalReason)
 if state.generation~=generation then state.anchor=nil;state.last=nil;state.acceleration=nil;state.generation=generation end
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
 local result={quality='UNKNOWN',estimatedAt=now,observedAcceleration=acceleration,generation=generation}
 local function reject(reason,motor,bearing)result.reason=reason;result.motor=motor;result.bearing=bearing;return result end
 -- Fail closed unless the complete snapshot below explicitly establishes
 local anchor=state.anchor;state.anchor=nil
 if diag and diag.testActuation then state.last=nil;state.acceleration=nil;result.observedAcceleration=nil;return reject('TEST_ACTUATION') end
 local p=P.physics(s,now)
 local up=P.upProjection(s)
 if not gas or not gas.ready or not A.finite(gas.time) or gas.time>now or now-gas.time>4 or not A.finite(gas.volume) then return reject('GAS_UNQUALIFIED') end
 result.gasVolume=gas.volume
 if not p or not A.finite(s.pressure) or s.pressure<C.pressureMin or not up or not health or health.gyroFault
  or health.blockDrive or health.degraded or not A.finite(health.time) or health.time>now or now-health.time>C.healthTimeout then return reject('PHYSICS_OR_HEALTH_UNQUALIFIED') end
 -- A fresh signed observation of all eight lift bearings is mandatory.
 if not bearings or not A.finite(bearings.time) or now<bearings.time or now-bearings.time>=C.bearingMaxAge or not bearings.rows then return reject('BEARING_BATCH_UNQUALIFIED') end
 local identities,observedRPM={},{};local rotorSourceAt=bearings.time
 for n in pairs(C.liftSign) do
  local m=health.motors and health.motors[n]
  local topology=health.topology and health.topology[n]
  if not m or m.error or not m.connected or not m.commandable or m.overstress~=false or m.hasSource~=true
   or not A.finite(m.speed) or math.abs(m.speed)<.1 or not m.network or not m.anchor
   or not topology or topology.network~=m.network or topology.anchor~=m.anchor
   or bearings.groups and bearings.groups[n] then return reject('LIFT_SOURCE_UNQUALIFIED',n) end
  identities[n]={network=m.network,anchor=m.anchor};observedRPM[n]=0
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local row=bearings.rows['ship_propeller_bearing_'..suffix]
   local pair,why=Mix.rotorPair(row,'lift',now,C.bearingMaxAge)
   if not pair then return reject(why,n,suffix) end
   if pair.first<bearings.time-1e-8 then return reject('PAIR_BEFORE_BATCH',n,suffix) end
   if math.abs(row.rotation)<C.bearingStopDegPerTick or (rotors[suffix].axialMin>0 and -1 or 1)*row.thrust<C.bearingStopDegPerTick*C.rotorForcePerDegree.lift*.5 then
    return reject('LIFT_FORCE_DIRECTION_OR_STOP',n,suffix)
   end
   -- The setpoint may have fallen while the rotor is still spinning.
   -- Count the faster rotor in a pair, not the command alone, when
   -- estimating how much additional force remains available.
   observedRPM[n]=math.max(observedRPM[n],math.abs(row.rotation)/C.bearingRotationPerRPM)
   rotorSourceAt=math.min(rotorSourceAt,pair.first)
  end
 end
 local cap=health.stressCaps and health.stressCaps.lift
 cap=A.finite(cap) and A.clamp(cap,0,C.liftHigh) or C.liftHigh
 local factor=math.max(0,up)*A.clamp(s.pressure/C.pressureReference,0,1)*math.min(1,C.referenceMass/p.mass)
 result.observedRPM=observedRPM;result.rotorSourceAt=rotorSourceAt
 if interval and interval.quality=='INTERVAL_ESTIMATED' and A.finite(interval.validUntil) and now<=interval.validUntil
  and A.finite(interval.sourceAt) and now>=interval.sourceAt then
  local candidate,base={},{}
  for n in pairs(C.motors) do
   local bound=interval.intervals and interval.intervals[n]
   if not bound or not A.finite(bound.maxAbs) then return result end
   candidate[n]=bound.maxAbs
   if C.liftSign[n] then candidate[n]=cap*C.liftSign[n];base[n]=math.max(bound.maxAbs,observedRPM[n]) end
  end
  Kinetic.limit(candidate,interval.budgets,nil,true)
  local spare=0
  for n,target in pairs(base) do spare=spare+math.max(0,Mix.force(math.abs(candidate[n]))-Mix.force(target))/4 end
  result.quality='ESTIMATED';result.source='COMMAND_KINETIC_INTERVAL'
  result.evidenceAt=math.min(interval.sourceAt,rotorSourceAt);result.validUntil=math.min(interval.validUntil,rotorSourceAt+C.bearingMaxAge)
  result.rpmCap=cap;result.projection=up
  result.headroom=spare*factor
  state.anchor={time=result.evidenceAt,validUntil=result.validUntil,generation=generation,headroom=result.headroom,rows=identities,cap=cap}
  return result
 end
 -- Only an already qualified V2 interval may be retained, and never
 -- beyond its original deadline. Source loss, topology change, cap loss,
 -- overload and ambiguous writes cannot borrow the previous observation.
 if anchor and (intervalReason=='JOURNAL_GAP' or intervalReason=='JOURNAL_TRUNCATED')
  and anchor.generation==generation and now>=anchor.time and now<=anchor.validUntil and cap>=anchor.cap then
  for n,row in pairs(identities) do local old=anchor.rows[n];if not old or old.network~=row.network or old.anchor~=row.anchor then return result end end
  result.quality='RETAINED';result.source='COMMAND_KINETIC_INTERVAL';result.estimatedAt=anchor.time;result.evidenceAt=anchor.time
  local remaining=0
  for _,rpm in pairs(observedRPM) do remaining=remaining+math.max(0,Mix.force(cap)-Mix.force(rpm))/4 end
  result.validUntil=anchor.validUntil;result.headroom=math.min(anchor.headroom*.5,remaining*factor);state.anchor=anchor
 end
 result.reason=intervalReason or 'INTERVAL_UNAVAILABLE'
 return result
end
function P.lift(s,active)
 local r=s.liftReserve
 local now=s.observedAt or s.time
 if not r or not A.finite(now) or not A.finite(r.estimatedAt) or not A.finite(r.headroom)
  or (s.liftGeneration~=nil and r.generation~=s.liftGeneration) then return nil end
 if r.quality=='RETAINED' then
  if active and A.finite(r.validUntil) and now>=r.estimatedAt and now<=r.validUntil then return r end
 elseif (r.quality=='ESTIMATED' or r.quality=='OBSERVED') and (not r.validUntil or now<=r.validUntil) and math.abs(now-r.estimatedAt)<=C.sensorTimeout
  and (not A.finite(r.evidenceAt) or now>=r.evidenceAt and now-r.evidenceAt<=C.healthTimeout) then return r end
end
function P.factor(s)
 local p=P.physics(s);local pressure=A.finite(s.pressure) and A.clamp(s.pressure/C.pressureReference,.1,1) or .5
 return math.min(1,p and C.referenceMass/p.mass or .5)*pressure
end
-- Project existing reactive/predictive actuator limits, with no new
function P.brakingEnvelope(h,coefficient,stale,degraded,sideCoefficient,bearings)
 local env={version=2,coefficient=coefficient,sideCoefficient=sideCoefficient,main=0,side=0,
  directions={fore=0,aft=0,port=0,starboard=0},quality=h.capabilityQuality or 'LIMIT_MODEL',sourceAt=h.capabilitySourceAt,validUntil=h.capabilityValidUntil}
 if stale or h.blockDrive or h.gyroFault or h.capabilityQuality=='UNAVAILABLE' then
  env.reason=stale and 'HEALTH_STALE' or (h.blockDrive or h.gyroFault) and 'DRIVE_BLOCKED' or 'CAPABILITY_UNAVAILABLE';return env
 end
 local cap=h.stressCaps or {};local available=h.availability or {}
 local mainLimit=math.floor(math.max(0,math.min(C.mainMax,cap.main or C.mainMax,degraded and C.degradedMax or C.mainMax)))
 local sideLimit=math.floor(math.max(0,math.min(C.sideMax,cap.side or C.sideMax,degraded and C.degradedMax or C.sideMax)))
 -- Forecast only this braking axis. Other axes retain their charged
 -- magnitude; a pending reduction elsewhere cannot pay for counterthrust.
 -- Search the equal main RPM cap rather than independently clipping motors
 -- and accidentally crediting an asymmetrical yaw command as braking.
 local function wrench(axis,sg)
  local out={}
  for n,m in pairs(h.motors or {}) do if A.finite(m.target) then out[n]=m.target end end
  local function at(rpm)
   if axis=='main' then out.M1,out.M2=sg*rpm,sg*rpm else out.T1=sg*rpm end
   return Kinetic.feasible(out,h.kinetic)
  end
  local lo,hi=0,axis=='main' and mainLimit or sideLimit
  if not at(0) then return 0 end
  if not at(hi) then
   while hi-lo>1 do local mid=math.floor((lo+hi)/2);if at(mid) then lo=mid else hi=mid end end
   at(lo)
  end
  local w=Mix.wrench(out)
  return math.min(1,math.abs(axis=='main' and w.forward or w.side))
 end
 local groups=bearings and bearings.groups or {}
 local fraction=(groups.M1 or groups.M2) and .5 or 1
 if groups.M1 and groups.M2 then fraction=0 end
 if available.M1~=false and available.M2~=false then
  env.directions.fore=wrench('main',-C.forwardSign)*fraction
  env.directions.aft=wrench('main',C.forwardSign)*fraction
 end
 if available.T1~=false and not groups.T1 then
  env.directions.port=wrench('side',-C.sideSign)
  env.directions.starboard=wrench('side',C.sideSign)
 end
 env.main=math.min(env.directions.fore,env.directions.aft)
 env.side=math.min(env.directions.port,env.directions.starboard)
 return env
end
-- Headroom is pressure/mass-normalized command authority, not measured
function P.reserveRequired(s,turning)
 return C.liftReserveMinimum+(turning and math.min(1,.25*math.abs(s.yawRate or 0)) or 0)
end
function P.brakeUnavailable(env)
 return env and (env.main<=0 or (A.finite(env.coefficient) and env.coefficient<=.01)) or false
end
-- One horizontal braking envelope. The physical coefficient is an
function P.brake(s,emergency,axis)
 local calibration=emergency and C.emergencyBrakeAccel or C.brakeAccel
 local env=type(s.braking)=='table' and s.braking or nil
 local learned=env and env.coefficient
 if (not env or env.legacy) and A.finite(s.brakeFactor) then calibration=calibration*A.clamp(s.brakeFactor,0,1) end
 if A.finite(learned) then calibration=math.min(calibration,math.max(0,learned)) end
 local lateral=axis=='side' or axis=='port' or axis=='starboard'
 if lateral then
  calibration=calibration*(C.sideBrakeRatio or .05)
  if env and A.finite(env.sideCoefficient) then calibration=math.min(calibration,math.max(0,env.sideCoefficient)) end
 end
 local power=env and ((env.directions and axis and env.directions[axis]) or (lateral and env.side or env.main))
 local fraction=A.finite(power) and A.clamp(power,0,1) or (env and 0 or 1)
 local nominal=calibration*P.factor(s)*fraction
 return nominal>0 and nominal or 1e-9 -- positive sentinel for stopping equations
end
function P.brakeWeaker(previous,next)
 if not next then return false end
 if not previous then return true end
 local before=previous.coefficient or math.huge
 local after=next.coefficient or math.huge
 for _,axis in ipairs({'fore','aft','port','starboard'}) do
  local lateral=axis=='port' or axis=='starboard'
  local old=previous.directions and previous.directions[axis] or (lateral and previous.side or previous.main)
  local new=next.directions and next.directions[axis] or (lateral and next.side or next.main)
  if A.finite(old) and A.finite(new) and new<old-1e-8 then return true end
 end
 return next.main<previous.main or next.side<previous.side or after<before
  or (next.sideCoefficient or math.huge)<(previous.sideCoefficient or math.huge)
end
function P.turn(s)
 local p=P.physics(s);local row=p and p.inertia and p.inertia[2];local inertia=type(row)=='table' and row[2]
 local ratio=A.finite(inertia) and inertia>0 and C.referenceYawInertia/inertia or .5
 return math.sqrt(math.min(P.factor(s),ratio,1))
end
-- Reduce the physical yaw envelope if the shared main-drive authority is
function P.approachMainRPM(s)
 local main=s.braking and s.braking.main
 return C.mainMax*(A.finite(main) and A.clamp(main,0,1)^(1/C.thrustExponent) or 1)
end
function P.approachSpeed(s)
 return math.min(C.approachStraightMax,C.referenceSpeed*math.sqrt(P.factor(s))+2)
end
function P.approachYawRate(s)
 local available=s.braking and s.braking.main
 return math.rad(C.approachYawShare*C.alignRate*P.turn(s))*math.sqrt(A.finite(available) and A.clamp(available,0,1) or 1)
end
-- Shared route accounting. Estimates rank local choices, not permissions.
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
function P.routeSeconds(s,d,arrivalHeading,mode,forwardCap)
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
  local sideAccel=P.brake(s,false,'side')
  transit=math.max(
   legSeconds(math.abs(forward),forward<0 and -vh or vh,C.localManeuverSpeed,a,a),
   legSeconds(math.abs(side),side<0 and -vs or vs,sideRate,sideAccel,sideAccel))+C.brakeDelay
  finalHeading=s.heading
 else
  local along=dist>.1 and (dx*(s.vxWorld or 0)+dz*(s.vzWorld or 0))/dist or 0
  local cap=forwardCap or C.referenceSpeed*math.sqrt(P.factor(s))
  departTurn=turnSeconds(s,s.heading,course)
  transit=legSeconds(dist,departTurn>0 and 0 or along,cap,a,a)+C.brakeDelay
  finalHeading=course
 end
 local arrivalTurn=turnSeconds(s,finalHeading,arrivalHeading or finalHeading)
 return (departTurn or 0)+transit+arrivalTurn
end
-- Accept only paired, reviewed altitude bands for this installation. A single
local function cruiseEvidence(s)
 local evidence=C.cruiseAltitudeEvidence
 if type(evidence)~='table' or type(evidence.commit)~='string' or #evidence.commit~=40 or not evidence.commit:match('^%x+$')
  or type(evidence.rows)~='table' or #evidence.rows<2 or #evidence.rows>12 then return nil end
 local p=P.physics(s);local lo,hi=evidence.massMin,evidence.massMax
 if not p or not A.finite(lo) or not A.finite(hi) or lo<=0 or p.mass<lo or p.mass>hi or not A.finite(s.pressure) then return nil end
 local anchor=false
 local previous=-math.huge
 for i=1,#evidence.rows do
  local row=evidence.rows[i]
  if type(row)~='table' or not A.finite(row.yMin) or not A.finite(row.yMax) or not A.finite(row.y)
   or row.yMin<=previous or row.yMin>row.y or row.y>row.yMax or row.yMax-row.yMin>4
   or not A.finite(row.pressureMin) or not A.finite(row.pressureMax) or row.pressureMin<=0 or row.pressureMin>row.pressureMax
   or not A.finite(row.forwardRuns) or row.forwardRuns<2 or row.forwardRuns%1~=0
   or not A.finite(row.returnRuns) or row.returnRuns<2 or row.returnRuns%1~=0
   or not A.finite(row.speed) or row.speed<=0 or row.speed>C.referenceSpeed then return nil end
  previous=row.yMax
  if row.yMin<=s.y and s.y<=row.yMax and row.pressureMin<=s.pressure and s.pressure<=row.pressureMax then anchor=true end
 end
 return anchor and evidence.rows or nil
end
local function bandSpeed(rows,y,fallback)
 for _,row in ipairs(rows or {}) do
  if row.yMin<=y and y<=row.yMax then return math.min(fallback,row.speed) end
 end
end
local function descentSeconds(fall,factor)
 local slow=math.min(fall,2)
 local near=math.min(math.max(0,fall-slow),C.descentCushion-slow)
 local open=math.max(0,fall-slow-near)
 return open/(C.descentMax*factor)+near/C.descentNear+slow/C.descentFinal
end
P.descentSeconds=descentSeconds
function P.approachWindow(s,fall)
 local descent=descentSeconds(math.max(0,fall),math.sqrt(P.factor(s)))
 local speed=math.max(C.approachDescentSpeed,s.speed or 0)
 local slow=C.approachDescentSpeed
 local approachBrake=math.max(0,speed^2-slow^2)/(2*P.brake(s))+speed*C.brakeDelay
 return math.max(C.approachDescentDistance,descent*slow+approachBrake)
end
function P.cruiseChoice(s,d,arrivalHeading,minimum,maximum,landingY)
 if maximum<=minimum then return maximum end
 local factor=math.sqrt(P.factor(s))
 local rows=cruiseEvidence(s)
 local baseSpeed=bandSpeed(rows,minimum,C.referenceSpeed*factor)
 -- Preserve the existing conservative choice for unpaired conditions.
 if not baseSpeed then
  local transit=P.routeSeconds(s,d,arrivalHeading,'forward')
  local function fallback(y)
   local rise=math.max(0,y-s.y)/math.max(.05,C.climbSpeed*factor)
   local fall=math.max(0,y-landingY)/math.max(.05,C.descentNear*factor)
   return rise+transit+fall
  end
  return fallback(minimum)<fallback(maximum) and minimum or maximum
 end
 local function cost(y,speed)
  local rise=math.max(0,y-s.y)/math.max(.05,C.climbSpeed*factor)
  return rise+P.routeSeconds(s,d,arrivalHeading,'forward',speed)+descentSeconds(math.max(0,y-landingY),factor)
 end
 local best,bestTime=minimum,cost(minimum,baseSpeed)
 for _,row in ipairs(rows) do
  if row.y>minimum and row.y<=maximum then
   local candidate=cost(row.y,bandSpeed(rows,row.y,C.referenceSpeed*factor))
   -- Ignore tiny predicted wins within the existing settle tolerance.
   if candidate+C.alignSettle<bestTime then best,bestTime=row.y,candidate end
  end
 end
 return best
end
function P.remaining(m,s,g,target)
 if not m.dest or not g or g.radarHold or g.radarClimbBlocked or g.radarDescentBlocked or m.testFlight or m.avoid or m.avoidBlocked
  or m.siteSearch or m.liftHold or m.approachCurvePause or g.approachStatus=='PAUSED' or g.approachStatus=='RESOURCE_PAUSED' or g.approachStatus=='CORRIDOR_PAUSED' or g.realignEscapeStatus
  or s.brakeUnavailable or not P.physics(s)
  or not s.radar or not s.radar.ready or not A.finite(s.radar.time) or s.radar.time>s.time or s.time-s.radar.time>1 then return nil end
 local phase=m.phase
 if phase~='DEPART' and phase~='REALIGN' and phase~='CRUISE' and phase~='ALT_HOLD' and phase~='ALIGN' and phase~='DESCEND' then return nil end
 local d=m.dest
 if phase=='DEPART' and (g.departureCurvePaused and m.departCurveStatus~='QUALIFYING' and math.abs(s.y-(m.departY or s.y))<=P.departTolerance() or m.departBlocker=='LIFT_RESERVE' and not m.reserveReady and m.departSettled and s.time-m.departSettled>=2 and not g.travel) then return nil end
 if not A.finite(target) then return nil end
 local climb=phase=='DEPART' and math.max(0,(m.departY or s.y)-s.y) or 0
 local travelY=(phase=='ALIGN' or phase=='DESCEND') and s.y or math.max(s.y,g.y or s.y)
 local delay=phase=='DEPART' and 2 or 0
 local route
 if phase=='ALIGN' or phase=='DESCEND' then
  route=(m.arrivalAligned and 0 or turnSeconds(s,s.heading,m.arrivalHeading or s.heading))
  if m.approachCapture and A.norm(d.x-s.x,d.z-s.z)>1 then route=P.routeSeconds(s,d,m.arrivalHeading,'local') end
 else
  local mode=g.reverseAuthorized and g.reverseCorrection and 'reverse' or m.localManeuver and 'local' or 'forward'
  local forwardCap=mode=='forward' and bandSpeed(cruiseEvidence(s),travelY,C.referenceSpeed*math.sqrt(P.factor(s))) or nil
  -- A live explicit speed envelope is part of the current route cost.
  if mode=='forward' and g.travel and not g.curvedApproach and A.finite(g.speedLimit) then
   if g.speedLimit<=0 then return nil end
   forwardCap=math.min(forwardCap or C.referenceSpeed*math.sqrt(P.factor(s)),g.speedLimit)
  end
  if g.curvedApproach and (m.approachCurve or m.departCurve) then
   local path=m.approachCurve or m.departCurve;local cache=path.eta
   local maximum=math.min(P.approachSpeed(s),g.speedLimit or math.huge)
   if maximum<=0 then return nil end
   local yaw,brake,main=P.approachYawRate(s),P.brake(s),P.approachMainRPM(s)
   if not cache or cache.maximum~=maximum or s.time-cache.time>=2 or s.time<cache.time or math.abs(s.speed-cache.speed)>.5 or math.abs(brake-cache.brake)>.02
    or math.abs(yaw-(cache.yaw or 0))>.005 or math.abs(main-(cache.main or 0))>4 then
    local seconds=require('domination_approach_path').seconds(path,path.progress,s.speed,maximum,yaw,brake,C.brakeDelay,main)
    local coupling=(path.couplingSeconds or 0)*math.max(0,path.turnEnd-path.progress)/math.max(1,path.turnEnd)
    cache={time=s.time,speed=s.speed,brake=brake,maximum=maximum,yaw=yaw,main=main,progress=path.progress,seconds=seconds+coupling};path.eta=cache
   end
   -- Do not count down against the clock when the vessel is stationary.
   local completed=math.max(0,path.progress-(cache.progress or path.progress))
   route=math.max(0,cache.seconds-completed/math.max(.1,cache.speed))
   if g.departureCurve then route=route+P.routeSeconds({x=path.endX,z=path.endZ,y=s.y,heading=path.endHeading,speed=0,pressure=s.pressure,physics=s.physics,time=s.time},d,m.arrivalHeading,'forward') end
  else route=P.routeSeconds(s,d,m.arrivalHeading,mode,forwardCap) end
 end
 local fall=math.max(0,travelY-target)
 local factor=math.sqrt(P.factor(s))
 local descent=descentSeconds(fall,factor)
 if g.curvedApproach and not g.departureCurve and A.finite(g.y) then
  local transitFall=math.max(0,s.y-math.max(g.y,target))
  route=math.max(route,transitFall/C.transitSinkMax)
  descent=descentSeconds(math.max(0,math.max(g.y,target)-target),factor)
 end
 local rise=climb/math.max(.05,g.climbLimit or C.climbSpeed)
 if phase=='DEPART' and g.climbTransit and g.travel then route=math.max(route,rise);rise=0 end
 return rise+route+descent+delay+C.arrivalAlignDwell+C.arrivalVerifiedDwell
end
function P.cruise(m)return m.effectiveCruiseY or C.cruiseY end
function P.departTolerance() return C.departAltitudeTolerance end
-- One evidence dwell for normal flight and experiment setup. A verified
function P.admission(previous,now,reason,pauseEligible,required)
 local old=previous or {};local since,paused,last=old.since,old.paused,old.last
 if not A.finite(now) or last and now<last then return {seconds=0,ready=false,reason='TIME_DISCONTINUITY'} end
 local pause=reason~=nil and pauseEligible and since~=nil
 if not reason then
  if paused then since=since and since+math.max(0,now-paused);paused=nil end
  since=since or now
 elseif pause then
  paused=paused or last or now
  if now-paused>1.25 then since=nil;paused=nil;pause=false end
 else since=nil;paused=nil end
 local seconds=since and math.max(0,(paused or now)-since) or 0
 local ready=not reason and seconds>=required or false
 return {since=since,paused=paused,last=now,seconds=seconds,ready=ready,
  reason=pause and 'LIFT_RESERVE_RACE_PAUSED' or reason or (ready and 'READY' or 'DWELL')}
end
function P.update(m,s,gas,diag,floor,now)
 if not m.dest then return end
 -- Compare independently sampled telemetry against the evaluation clock, not the earlier pose timestamp.
 local observed=now or s.observedAt or s.time
 local p=P.physics(s,observed);local target=m.arrivalRepositionY or m.approachTransitY or P.cruise(m)
 local flight=m.phase=='DEPART' or m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN'
 if not flight then m.performance='NORMAL';m.liftHold=nil;m.plateauSince=nil;m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveReady=nil;m.reserveAvailable=nil;m.reserveReason=nil;m.reserveSeconds=nil;return end
 local gasFresh=gas and (gas.time==nil or (A.finite(gas.time) and observed>=gas.time and observed-gas.time<=4))
 local reason
 if not gasFresh then reason='GAS_STALE'
 elseif not gas.ready then reason='GAS_NOT_READY'
 elseif not p then reason='PHYSICS_STALE'
 elseif not A.finite(s.pressure) or s.pressure<C.pressureMin then reason='PRESSURE'
 elseif not diag or not A.finite(diag.collective) then reason='NO_COLLECTIVE'
 elseif diag.saturated then reason='GYRO_SATURATED'
 elseif A.finite(diag.collectiveShortfall) and diag.collectiveShortfall>.65 then reason='COLLECTIVE_UNFULFILLED'
 elseif diag.collective>=C.liftReserveCollective then reason='COLLECTIVE_HIGH'
 elseif not P.lift(s) and s.poseRevision~=nil then reason='LIFT_RESERVE_UNKNOWN'
 elseif P.lift(s) and P.lift(s).headroom<P.reserveRequired(s,m.approachCurve~=nil) then reason='NO_PROPULSION_RESERVE'
 elseif s.tilt>=2 then reason='TILT' end
 local lift=P.lift(s)
 m.reserveAvailable=not reason and lift~=nil and lift.headroom>=P.reserveRequired(s,m.approachCurve~=nil)
 if not reason and math.abs(s.vyWorld)>.25 then reason='VERTICAL_SPEED' end
 local retained=reason=='LIFT_RESERVE_UNKNOWN' and P.lift(s,true)
 local pause=retained and retained.quality=='RETAINED' and retained.headroom>=P.reserveRequired(s,false)
  and math.abs(s.vyWorld)<=.25 and s.tilt<2
 local admission=P.admission({since=m.reserveSince,paused=m.reservePauseAt,last=m.reserveLastAt},s.time,reason,pause,C.liftReserveDwell)
 m.reserveSince,m.reservePauseAt,m.reserveLastAt=admission.since,admission.paused,admission.last
 m.reserveSeconds,m.reserveReady,m.reserveReason=admission.seconds,admission.ready,admission.reason
 local plateau=gasFresh and gas.full and diag and A.finite(diag.collective) and (diag.saturated or diag.collective>=C.liftReserveCollective) and math.abs(s.vyWorld)<=.08 and s.tilt<2 and s.speed<=.3
 if plateau then m.plateauSince=m.plateauSince or s.time else m.plateauSince=nil end
 if m.plateauSince and s.time-m.plateauSince>=C.liftPlateauDwell then
  local r=s.radar
  local minimum=math.max(floor+C.takeoffClearance,r and r.kind=='terrain' and r.surfaceRefY+C.takeoffClearance or floor+C.takeoffClearance)
  local candidate=math.min(target,s.y-C.liftAltitudeReserve)
  if not m.arrivalReposition and r and r.ready and candidate>=minimum and candidate<target-1 then
   m.effectiveCruiseY=candidate;m.departY=candidate;m.departSettled=nil;m.phase='DEPART'
   m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading};m.liftHold=true;m.reserveReady=false;m.reserveSince=nil;m.reservePauseAt=nil;m.reserveLastAt=nil;m.reserveSeconds=0;m.reserveReason='ADAPTIVE_SETTLE';m.plateauSince=nil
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
local adaptable={'accel','brake','yaw','vertical','mainForward','mainReverse','sidePositive','sideNegative','sideBrakePositive','sideBrakeNegative'}
local motors={'M1','M2','S1','S2','S3','S4','T1'}
local coefficients={accel=4,brake=5,yaw=45,vertical=4,mainForward=256,mainReverse=256,sidePositive=1000,sideNegative=1000,sideBrakePositive=4,sideBrakeNegative=4}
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
 local rotor=h.propulsion;local lateral=rotor and rotor.groups and rotor.groups.T1
 local qualifiedSide=rotor and rotor.quality=='OBSERVED' and whenFresh(rotor.time,now,1.5) and lateral and lateral.count==2
  and h.bearingCommands and A.finite(h.bearingCommands.T1) and math.abs(h.bearingCommands.T1-rows.T1.target)<=C.motorTolerance
 return {sideThrust=qualifiedSide and lateral.force[1] or nil,sideThrustTime=qualifiedSide and rotor.time or nil,time=s.time,mass=physics.mass,pressure=s.pressure,gas=gas.volume,factor=P.factor(s),
  forward=s.vxWorld*math.sin(heading)+s.vzWorld*math.cos(heading),
  side=s.vxWorld*math.cos(heading)-s.vzWorld*math.sin(heading),
  vertical=s.vyWorld,yaw=s.yawRate,heading=s.heading,
  main=(rows.M1.target+rows.M2.target)*C.forwardSign/2,
  differential=(rows.M1.target-rows.M2.target)/2,sideRPM=rows.T1.target*C.sideSign,
  collective=d.collective,cruise=d.cruise and g.travel and not g.brakeOnly and not g.arrivalBraking,
  sideTravel=g.localTranslation and not g.travel and not g.brakeOnly and not g.arrivalAligned,
  verticalTarget=d.desiredV,braking=d.emergencyBrake or g.brakeOnly or g.arrivalBraking
   or (not g.reverseAuthorized and (rows.M1.target+rows.M2.target)*C.forwardSign<0),
  noTranslate=g.noTranslate,generation=generation}
end
local function measure(state,key,value,now)
 if not A.finite(value) or value<0 or (key~='brake' and key~='sideBrakePositive' and key~='sideBrakeNegative' and value==0) or value>coefficients[key] then return end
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
 if (key=='brake' or key=='sideBrakePositive' or key=='sideBrakeNegative') and entry.n>=6 and entry.error<math.max(.02,.35*entry.mean) then
  -- Poor or absent response stays relevant until explicit service/reboot.
  local ceiling=key..'Ceiling'
  state[ceiling]=math.min(state[ceiling] or math.huge,math.max(0,.75*(entry.mean-entry.error)))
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
    elseif q.braking and q.main<=-32 and q.forward>1 and prev.forward>1 and math.abs(df)<=4 then
     -- Partial service braking cannot calibrate full available braking.
     if df>=-.01 or q.main<=-.9*C.mainMax then measure(state,'brake',math.max(0,-df/factor),now) end
    elseif q.cruise and q.main*q.forward>0 and math.abs(q.forward)>=1 and math.abs(df)<.10
      and math.abs(q.main)>=24 and math.abs(q.main)<C.mainMax-8 then
     measure(state,q.forward>0 and 'mainForward' or 'mainReverse',
      math.abs(q.main/q.forward)*math.sqrt(factor/C.localSideReferenceFactor),now)
    end
   end
   -- Signed lateral braking requires actual counter-thrust from a fresh
   if straight and math.abs(q.main)<16 and math.abs(q.forward)<.25 and q.side*prev.side>0
    and math.abs(q.side)>.08 and q.side*q.sideRPM<0 and A.finite(q.sideThrust) and q.side*q.sideThrust<0
    and q.sideThrustTime~=state.lastSideBrakeSample and math.abs(q.sideRPM)>=32 and math.abs(ds)<=4 then
    local response=-ds*(q.side>0 and 1 or -1)/factor
    if response<=.01 or math.abs(q.sideRPM)>=.9*C.sideMax then
     measure(state,q.side>0 and 'sideBrakePositive' or 'sideBrakeNegative',math.max(0,response),now)
     state.lastSideBrakeSample=q.sideThrustTime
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
  if state[k] and state[k].n>=6 and state[k].error<((k=='brake' or k=='sideBrakePositive' or k=='sideBrakeNegative') and math.max(.02,.35*state[k].mean) or .35*state[k].mean) then qualified=true end
 end
 if not qualified then state.output=nil;state.control=nil;return end
 if not state.output or state.dirty or expired then
  local output={version=1,quality={}}
  for _,k in ipairs(adaptable) do
   local t=state[k]
   if t and t.n>=6 and t.error<((k=='brake' or k=='sideBrakePositive' or k=='sideBrakeNegative') and math.max(.02,.35*t.mean) or .35*t.mean) then
    output[k]=(k=='brake' or k=='sideBrakePositive' or k=='sideBrakeNegative') and state[k..'Ceiling'] or t.mean
    output.quality[k]={count=t.n,residual=t.error,lastObservation=t.at}
   end
  end
  state.output=output;state.dirty=nil
  if output.mainForward or output.sidePositive or output.sideNegative then
   state.control={version=1,mainForward=output.mainForward,
    sidePositive=output.sidePositive,sideNegative=output.sideNegative}
  else state.control=nil end
 end
 return state.output
end

-- Separate actuator capability from route geometry. No hardware writes or
local M={};P.motionPolicy=M
-- V2 independent signed-axis observation. This describes stand-off and
function M.axisEvidence(rows,qualified)
 local out={quality=qualified and 'OBSERVED_MARGINS' or 'UNKNOWN',usableForMotion=false,axes={},threats={},restrictions={},unknown={}}
 for _,name in ipairs({'fore','aft','port','starboard','up','down'}) do
  local r=rows[name] or {}
  local axis={available=r.available,standOff=r.standOff,velocity=r.velocity,serviceStop=r.serviceStop}
  if not qualified or not A.finite(r.available) or not A.finite(r.standOff) or r.standOff<0 or not A.finite(r.velocity) or r.velocity<0
   or not A.finite(r.serviceStop) or r.serviceStop<0 then
   axis.grade='UNKNOWN';out.unknown[#out.unknown+1]=name;out.quality='UNKNOWN'
  else
   axis.stoppingMargin=r.available-r.serviceStop
   axis.planningMargin=axis.stoppingMargin-r.standOff
   if axis.stoppingMargin<=0 then
    axis.grade='STOP_MARGIN_EXHAUSTED';out.threats[#out.threats+1]=name
   elseif axis.planningMargin<0 then
    axis.grade='STANDOFF_RESTRICTED';out.restrictions[#out.restrictions+1]=name
   else axis.grade='WITHIN_OBSERVED_MARGIN' end
  end
  out.axes[name]=axis
 end
 return out
end
function M.reserve(s,active)
 local direct=P.lift(s)
 if direct and direct.headroom>0 then return {mode='TRACK',lift=direct,fresh=true} end
 local retained=active and P.lift(s,true)
 if retained and retained.quality=='RETAINED' and retained.headroom>0 then
  return {mode='LIMITED',lift=retained,reason='LIFT_RESERVE_RETAINED'}
 end
 -- Only explicitly identified timing gaps avoid counting as a physical
 -- failure. Unknown, contradictory, low or absent source evidence is
 -- still restrictive and cannot admit new movement.
 local reason=s.liftReserve and s.liftReserve.reason
 local timing=not direct and not retained and (reason=='JOURNAL_GAP' or reason=='JOURNAL_TRUNCATED' or reason=='PAIR_TIME_SKEW')
 return {mode='BRAKE',reason=timing and reason or (direct or retained) and 'LIFT_RESERVE_LOW' or 'LIFT_RESERVE_UNKNOWN',evidenceGap=timing or nil}
end
-- Execution state owns temporary resource loss, not the route. An evidence
function M.advance(previous,s,capability,geometryOK)
 local state={}
 for k,v in pairs(previous or {}) do state[k]=v end
 local now=s.time
 if not A.finite(now) or state.last and now<state.last then
  return {mode='BRAKE',reason='TIME_DISCONTINUITY',interruptions=0,totalPaused=0}
 end
 state.last=now;state.interruptions=state.interruptions or 0;state.totalPaused=state.totalPaused or 0
 state.budgetPaused=state.budgetPaused or state.totalPaused
 if capability.mode=='BRAKE' then
  state.goodSince=nil
  if not state.pauseSince then
   state.pauseSince=now;state.holdY=s.y
   state.evidenceGap=capability.evidenceGap or nil
   if not capability.evidenceGap then state.interruptions=state.interruptions+1 end
  elseif state.evidenceGap and not capability.evidenceGap then
   -- A contradiction during a timing pause is a new physical incident.
   state.evidenceGap=nil;state.interruptions=state.interruptions+1
  end
  state.reason=capability.reason
 end
 if state.pauseSince then
  local elapsed=math.max(0,now-state.pauseSince)
  local exhausted=state.interruptions>=3 or state.budgetPaused+elapsed>=8
  if capability.fresh and geometryOK then
   if exhausted then
    -- Do not switch control regimes while still moving, and never admit a
    if s.speed<=.3 and math.abs(s.yawRate or 0)<=.5 and capability.lift.headroom>=P.reserveRequired(s,false) then
     state.mode='FALLBACK';return state
    end
   else
    state.totalPaused=state.totalPaused+elapsed;state.budgetPaused=state.budgetPaused+elapsed
    state.pauseSince=nil;state.holdY=nil;state.reason=nil;state.evidenceGap=nil
   end
  end
  if state.pauseSince then state.mode='BRAKE';return state end
 end
 -- After ten seconds of uninterrupted fresh tracking, subsequent
 -- incidents receive a new bounded recovery window. Lifetime pause
 -- statistics remain intact for analysis. Retention never counts.
 if capability.fresh and geometryOK and capability.mode=='TRACK' then
  state.goodSince=state.goodSince or now
  if now-state.goodSince>=10 then state.interruptions=0;state.budgetPaused=0 end
 else state.goodSince=nil end
 state.mode=capability.mode;state.reason=capability.reason;return state
end

return P
