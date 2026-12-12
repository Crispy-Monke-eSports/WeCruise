local A=require('domination_math');local C=require('domination_config')
local S={}
local function vectorCall(fn)
 if type(fn)~='function' then return end
 local ok,x,y,z=pcall(function() return A.xyz(fn()) end)
 if ok then return x,y,z end
end
-- Some Sable versions expose per-tick deltas, others physical rates.
local function choose(key,mode,raw,reference,angular,valid)
 if mode=='pose' or not raw then return reference,'pose' end
 local state=S[key] or {};S[key]=state
 if type(mode)=='number' then state.scale=mode end
 if mode=='auto' and valid then
  local mag=A.norm(reference[1],reference[2],reference[3])
  if mag>(angular and 0.3 or 0.08) then
   local best,err
   for _,k in ipairs({1,20}) do
    local e=A.norm(raw[1]*k-reference[1],raw[2]*k-reference[2],raw[3]*k-reference[3])/mag
    if not err or e<err then best,err=k,e end
   end
   if err<0.6 then
    if state.candidate==best then state.count=(state.count or 0)+1 else state.candidate,state.count=best,1 end
    if state.count>=3 then state.scale=best end
   else state.count=0 end
  end
 end
 if not state.scale then return reference,'pose (native unverified)' end
 local k=state.scale
 local v={raw[1]*k,raw[2]*k,raw[3]*k}
 -- Ignore implausible native disagreement; pose remains independent fallback.
 if mode=='auto' and valid and A.norm(v[1]-reference[1],v[2]-reference[2],v[3]-reference[3])>math.max(angular and 0.35 or 0.12,A.norm(reference[1],reference[2],reference[3])*0.8) then
  return reference,'pose (native mismatch)',v
 end
 if angular and valid and mode=='auto' then
  local blend={};for i=1,3 do blend[i]=C.rateBlend*v[i]+(1-C.rateBlend)*reference[i] end
  return blend,'blend x'..k,v
 end
 return v,'native x'..k,v
end
-- Pressure is sampled by its own slow worker, not by the attitude loop.
function S.pollPressure(s)
 if not s then return nil end
 if not aero or type(aero.getAirPressure)~='function' then return false,'Air pressure API unavailable' end
 -- Retain the native position from getLogicalPose, as in the working preflight.
 local ok,p=pcall(aero.getAirPressure,s.nativePosition)
 local measuredAt=s.time
 if not ok or not A.finite(p) or p<0 then
  -- Try the exact preflight pattern once, in this slow worker only.
  ok,p=pcall(function()
   local pose=sublevel.getLogicalPose();measuredAt=os.clock()
   return aero.getAirPressure(pose.position)
  end)
 end
 if ok and A.finite(p) and p>=0 then S.pressure=p;S.pressureTime=measuredAt;return true end
 return false,ok and 'Invalid air pressure value' or tostring(p)
end
-- Read mass and tensor in the slow worker; never call physics peripherals in the 20 Hz allocator.
function S.pollPhysics()
 local started=os.clock()
 local ok,m,com,inertia=pcall(function() return sublevel.getMass(),sublevel.getCenterOfMass(),sublevel.getInertiaTensor() end)
 if not ok or not A.finite(m) or m<=0 then S.physics=nil;return false end
 local valid,x,y,z=pcall(A.xyz,com);if not valid then S.physics=nil;return false end
 local tensor={}
 for i=1,3 do
  if type(inertia)~='table' or type(inertia[i])~='table' then S.physics=nil;return false end
  tensor[i]={};for j=1,3 do if not A.finite(inertia[i][j]) then S.physics=nil;return false end;tensor[i][j]=inertia[i][j] end
  if tensor[i][i]<=0 then S.physics=nil;return false end
 end
 S.physics={time=started,mass=m,center={x,y,z},inertia=tensor};return true
end
-- Only bridge one short, aligned, lower derivative disagreement after a
local function continuity(key,mode,chosen,source,native,reference,window,stamp,poseTime,valid)
 local state=S[key] or {}
 local old=state.lastNative
 if not valid or not native or not stamp or math.abs(stamp-poseTime)>.15 then
  state.lastNative=nil;state.agreementAt=nil;return chosen,source,'UNQUALIFIED'
 end
 local mag=A.norm(native[1],native[2],native[3]);local pmag=A.norm(reference[1],reference[2],reference[3])
 local diff=A.norm(native[1]-reference[1],native[2]-reference[2],native[3]-reference[3])
 local dot=native[1]*reference[1]+native[2]*reference[2]+native[3]*reference[3]
 local agree=diff<=math.max(key=='angular' and .35 or .12,mag*.2)
 local elapsed=state.agreementAt and stamp-state.agreementAt
 if mode=='auto' and source=='pose (native mismatch)' and old and elapsed and elapsed>=0 and elapsed<=.3
  and mag>.1 and pmag>mag*.2 and pmag<mag*.75 and dot>=mag*pmag*.95
  and A.norm(native[1]-old[1],native[2]-old[2],native[3]-old[3])<=math.max(.15,mag*.15)
  and (not window or A.norm(window[1]-native[1],window[2]-native[2],window[3]-native[3])<=math.max(.3,mag*.65)) then
  return native,'native (bounded timing mismatch)','TIMING_MISMATCH'
 end
 if agree then state.lastNative=native;state.agreementAt=stamp end
 return chosen,source,agree and 'AGREEMENT' or 'DISAGREEMENT'
end
-- A physics tick can be delivered late: one short derivative is low, the
-- next is high. Qualify an isolated high derivative only when the calibrated
-- native observation, the longer window AND the adjacent two-interval
-- displacement agree, with a recent independent agreement anchor. Keep raw
-- rates in telemetry; never discard an uncorroborated or sustained rate.
local function pairedLinearSpike(native,reference,window,paired,stamp,poseTime,dt,valid)
 local state=S.linear
 if not state then return false end
 if not valid or not native or not stamp or math.abs(stamp-poseTime)>.10 then
  state.qualifiedNative=nil;state.qualifiedAt=nil;return false
 end
 local mag=A.norm(native[1],native[2],native[3]);local raw=A.norm(reference[1],reference[2],reference[3])
 local function agrees(v,tolerance)
  return v and A.norm(v[1]-native[1],v[2]-native[2],v[3]-native[3])<=tolerance
 end
 local windowOK=agrees(window,math.max(.06,mag*.18))
 local pairOK=agrees(paired,math.max(.06,mag*.18))
 local old=state.qualifiedNative;local elapsed=state.qualifiedAt and stamp-state.qualifiedAt
 local stable=old and elapsed and elapsed>=0 and elapsed<=.35 and agrees(old,math.max(.06,mag*.15))
 local dot=native[1]*reference[1]+native[2]*reference[2]+native[3]*reference[3]
 local isolated=mag>.15 and raw>=1.45*mag and raw<=3*mag and dot>=.97*mag*raw
  and dt<=.11 and stable and windowOK and pairOK and not state.lastHighSpike
 if agrees(reference,math.max(.06,mag*.18)) or (windowOK and pairOK and raw<1.45*mag) then
  state.qualifiedNative=native;state.qualifiedAt=stamp;state.lastHighSpike=false
 elseif raw>=1.45*mag then state.lastHighSpike=true end
 return not not isolated
end
-- Never derive a rate across a failed pose read. Native unit calibration is retained.
function S.resetPose()
 S.previous=nil;S.poseWindow=nil;S.bodyAgreement=nil
 for _,key in ipairs({'angular','linear'}) do if S[key] then S[key].lastNative=nil;S[key].agreementAt=nil;S[key].qualifiedNative=nil;S[key].qualifiedAt=nil;S[key].lastHighSpike=nil end end
end
-- Independent physics observation, without assuming that COM and pose
function S.bodyEvidence(row,s,started,finished)
 local result={quality='UNKNOWN',source='CFC_BODY_STATE',started=started,finished=finished,usableForMotion=false}
 if type(row)~='table' or not A.finite(started) or not A.finite(finished) or finished<started or not A.finite(s.time) then return result end
 local ok,vx,vy,vz,wx,wy,wz,px,py,pz=pcall(function()
  local x,y,z=A.xyz(row.vWorld);local a,b,c=A.xyz(row.wWorld);local i,j,k=A.xyz(row.position)
  return x,y,z,a,b,c,i,j,k
 end)
 if not ok or not A.finite(row.mass) or row.mass<=0 then result.reason='INVALID_BODY_STATE';return result end
 result.linear={vx,vy,vz};result.angularRadians={wx,wy,wz};result.position={px,py,pz};result.mass=row.mass
 result.skew=math.max(math.abs(started-s.time),math.abs(finished-s.time));result.positionDifference=A.norm(px-s.x,py-s.y,pz-s.z)
 if result.skew>C.bodyStateMaxSkew then result.reason='TIME_SKEW';return result end
 if s.physics and A.finite(s.physics.mass) and math.abs(row.mass-s.physics.mass)>.02*s.physics.mass then result.reason='MASS_MISMATCH';return result end
 local p,q,r=A.rot(A.conj(s.q),wx,wy,wz)
 result.angularBodyDegrees={math.deg(p),math.deg(q),math.deg(r)}
 result.quality='OBSERVED';result.reason='REFERENCE_POINT_UNVALIDATED'
 return result
end
-- Select CFC only when current physical reference point, units and frame
function S.qualifyBody(state,b,s,linear,angular,valid,selectedLinear,selectedAngular)
 state=state or {};local result={state=state}
 local function reset(reason)
  state.linearCount,state.angularCount,state.last=nil,nil,nil
  if b then b.reason=reason;b.usableForMotion=false end
  return result
 end
 if not b or b.quality~='OBSERVED' or not valid or not linear or not angular or not s.q then return reset(b and b.reason or 'BODY_UNAVAILABLE') end
 local p=s.physics
 if not p or not A.finite(p.time) or s.time<p.time or s.time-p.time>C.physicsMaxAge
  or not A.finite(p.mass) or math.abs(b.mass-p.mass)>.02*p.mass then return reset('PHYSICS_UNQUALIFIED') end
 local dx,dy,dz=s.x-b.position[1],s.y-b.position[2],s.z-b.position[3]
 local offset=A.norm(dx,dy,dz);local frame
 if offset<=.25 then frame='POSE_POINT';dx,dy,dz=0,0,0
 elseif s.pivot and p.center then
  local ok,x,y,z=pcall(function()
   return A.rot(s.q,p.center[1]-s.pivot[1],p.center[2]-s.pivot[2],p.center[3]-s.pivot[3])
  end)
  if ok and A.norm(x+dx,y+dy,z+dz)<=.25 then frame='COM_TO_POSE' end
 end
 if not frame then return reset('REFERENCE_POINT_MISMATCH') end
 local wx,wy,wz=table.unpack(b.angularRadians)
 local v={b.linear[1]+wy*dz-wz*dy,b.linear[2]+wz*dx-wx*dz,b.linear[3]+wx*dy-wy*dx}
 local w={math.deg(wx),math.deg(wy),math.deg(wz)}
 if state.last and (s.time<=state.last or s.time-state.last>.3 or state.frame~=frame) then state.linearCount,state.angularCount=nil,nil end
 state.last=s.time;state.frame=frame
 local function qualify(key,observed,reference,baseline,minimum,floor,fraction,cap)
  local errors={pose={},selected={}}
  local count=state[key] or 0
  local agreement=true
  -- Compare each component independently. A vector-magnitude tolerance
  local function compare(ref,label)
   if not ref then return end
   for i=1,3 do
    local x,y=observed[i],ref[i]
    if not A.finite(x) or not A.finite(y) then agreement=false
    else
     local diff=x-y
     local tolerance=math.min(cap,math.max(floor,math.abs(y)*fraction))
     errors[label][i]=diff
     if math.abs(diff)>tolerance then agreement=false end
    end
   end
  end
  compare(reference,'pose');compare(baseline,'selected')
  if not agreement then count=0
  elseif A.norm(reference[1],reference[2],reference[3])>=minimum then count=math.min(C.bodyStateQualifyingSamples,count+1)
  elseif A.norm(observed[1],observed[2],observed[3])>minimum then count=0 end
  state[key]=count
  return count>=C.bodyStateQualifyingSamples,agreement,errors
 end
 local linearOK,linearAgrees,linearErrors=qualify('linearCount',v,linear,selectedLinear,.15,C.bodyLinearAgreementFloor,C.bodyLinearAgreementFraction,C.bodyLinearAgreementCap)
 local angularOK,angularAgrees,angularErrors=qualify('angularCount',w,angular,selectedAngular,.4,C.bodyAngularAgreementFloor,C.bodyAngularAgreementFraction,C.bodyAngularAgreementCap)
 b.linearAgreement=linearAgrees;b.angularAgreement=angularAgrees
 b.linearResidual=linearErrors;b.angularResidual=angularErrors
 b.referencePoint=frame;b.poseLinear=v;b.worldAngularDegrees=w;b.linearQualified=linearOK;b.angularQualified=angularOK
 b.usableForMotion=linearOK or angularOK
 b.quality=b.usableForMotion and 'QUALIFIED' or 'OBSERVED'
 if b.usableForMotion then b.reason=nil elseif not linearAgrees or not angularAgrees then b.reason='COMPONENT_DISAGREEMENT' else b.reason='POSE_AGREEMENT_DWELL' end
 if linearOK then result.linear=v end
 if angularOK then result.angular=w end
 return result
end
function S.sample()
 local pose,poseTime,ax,ay,az,vx,vy,vz,angularTime,linearTime,body
 local acquisition={}
 local function readPose() acquisition.poseStarted=os.clock();pose=sublevel.getLogicalPose();poseTime=os.clock();acquisition.poseFinished=poseTime end
 local function angular() if C.nativeAngular~='pose' then acquisition.angularStarted=os.clock();ax,ay,az=vectorCall(sublevel.getAngularVelocity);angularTime=os.clock();acquisition.angularFinished=angularTime end end
 local function linear() if C.nativeLinear~='pose' then acquisition.linearStarted=os.clock();vx,vy,vz=vectorCall(sublevel.getLinearVelocity);linearTime=os.clock();acquisition.linearFinished=linearTime end end
 local function readBody()
  if C.bodyStateMode~='qualified' or type(createfc)~='table' or type(createfc.getBodyState)~='function' then return end
  acquisition.bodyStarted=os.clock();local ok,row=pcall(createfc.getBodyState);acquisition.bodyFinished=os.clock()
  if ok then body=row else acquisition.bodyError=tostring(row) end
 end
 if parallel then parallel.waitForAll(readPose,angular,linear,readBody) else readPose();angular();linear();readBody() end
 local s={time=poseTime,nativePosition=pose.position,acquisition=acquisition}
 s.x,s.y,s.z=A.xyz(pose.position);s.q=A.quat(pose.orientation)
 if pose.rotationPoint then local ok,x,y,z=pcall(A.xyz,pose.rotationPoint);if ok then s.pivot={x,y,z} end end
 if pose.scale then local ok,x,y,z=pcall(A.xyz,pose.scale);s.unitScale=ok and x==1 and y==1 and z==1 end
 s.pitch,s.roll,s.heading,s.tilt=A.orientation(s.q)
 local prev=S.previous
 s.dt=prev and s.time-prev.time or 0.05
 s.rawDt=s.dt
 local valid=prev and s.dt>=0.02 and s.dt<=C.sensorTimeout
 local dt=valid and s.dt or 0.05
 local pr,vr={0,0,0},{0,0,0}
 if valid then
  -- q_new * conj(q_old): world rotation, not Euler differences.
  local x,y,z=A.rotation(A.mul(s.q,A.conj(prev.q)))
  pr={x/dt,y/dt,z/dt};vr={(s.x-prev.x)/dt,(s.y-prev.y)/dt,(s.z-prev.z)/dt}
 end
 s.nativeAngularX,s.nativeAngularY,s.nativeAngularZ=ax,ay,az
 s.nativeLinearX,s.nativeLinearY,s.nativeLinearZ=vx,vy,vz
 s.poseAngularX,s.poseAngularY,s.poseAngularZ=pr[1],pr[2],pr[3]
 s.poseLinearX,s.poseLinearY,s.poseLinearZ=vr[1],vr[2],vr[3]
 local windowLinear,windowAngular,pairedLinear
 if not valid then S.poseWindow={} end
 local window=S.poseWindow or {};S.poseWindow=window
 while #window>0 and (s.time-window[1].time>C.sensorTimeout or #window>=6) do table.remove(window,1) end
 local first=window[1]
 if valid and first and s.time-first.time>=.12 then
  local span=s.time-first.time;windowLinear={(s.x-first.x)/span,(s.y-first.y)/span,(s.z-first.z)/span}
  local x,y,z=A.rotation(A.mul(s.q,A.conj(first.q)));windowAngular={x/span,y/span,z/span}
  s.rateWindowSeconds=span;s.windowLinear=windowLinear;s.windowAngular=windowAngular
 end
 local paired=window[#window-1]
 if valid and paired then
  local span=s.time-paired.time
  if span>=.09 and span<=.35 then pairedLinear={(s.x-paired.x)/span,(s.y-paired.y)/span,(s.z-paired.z)/span} end
 end
 window[#window+1]={time=s.time,x=s.x,y=s.y,z=s.z,q=s.q}
 local ar,lr,an,ln
 ar,s.angularSource,an=choose('angular',C.nativeAngular,ax and {math.deg(ax),math.deg(ay),math.deg(az)},pr,true,valid)
 lr,s.linearSource,ln=choose('linear',C.nativeLinear,vx and {vx,vy,vz},vr,false,valid)
 ar,s.angularSource,s.angularQuality=continuity('angular',C.nativeAngular,ar,s.angularSource,an,pr,windowAngular,angularTime,poseTime,valid)
 lr,s.linearSource,s.linearQuality=continuity('linear',C.nativeLinear,lr,s.linearSource,ln,vr,windowLinear,linearTime,poseTime,valid)
 local timingSpike=pairedLinearSpike(ln,vr,windowLinear,pairedLinear,linearTime,poseTime,dt,valid)
 if timingSpike then
  lr=ln;s.linearSource='native (paired pose timing)';s.linearQuality='TIMING_SPIKE';s.pairedLinear=pairedLinear
 end
 s.linearSafetyQuality=timingSpike and 'PAIRED_TIMING_SPIKE' or 'CONSERVATIVE_ALL_SOURCES'
 s.physics=S.physics
 if acquisition.bodyStarted then s.bodyEvidence=S.bodyEvidence(body,s,acquisition.bodyStarted,acquisition.bodyFinished) end
 local selected=S.qualifyBody(S.bodyAgreement,s.bodyEvidence,s,windowLinear or vr,windowAngular or pr,valid,lr,ar)
 S.bodyAgreement=selected.state
 if selected.linear then lr=selected.linear;s.linearSource='CFC_QUALIFIED';s.linearQuality='AGREEMENT' end
 if selected.angular then ar=selected.angular;s.angularSource='CFC_QUALIFIED';s.angularQuality='AGREEMENT' end
 -- Independent safety envelope: take the outward component of every
 local bounds={speed=0,fore=0,aft=0,port=0,starboard=0,up=0,down=0,yaw=0,rate=0}
 local h=math.rad(s.heading);local sh,ch=math.sin(h),math.cos(h)
 local function motion(v)
  if not v then return end
  local f,b=v[1]*sh+v[3]*ch,v[1]*ch-v[3]*sh
  bounds.speed=math.max(bounds.speed,A.norm(v[1],v[3]))
  bounds.fore=math.max(bounds.fore,f);bounds.aft=math.max(bounds.aft,-f)
  bounds.port=math.max(bounds.port,b);bounds.starboard=math.max(bounds.starboard,-b)
  bounds.up=math.max(bounds.up,v[2]);bounds.down=math.max(bounds.down,-v[2])
 end
 local function rotation(v)
  if not v then return end
  local _,y=A.rot(A.conj(s.q),v[1],v[2],v[3])
  bounds.yaw=math.max(bounds.yaw,math.abs(y));bounds.rate=math.max(bounds.rate,A.norm(v[1],v[2],v[3]))
 end
 motion(lr);rotation(ar)
 if valid then
  if not timingSpike then motion(vr) end
  rotation(pr);motion(ln);rotation(an);motion(windowLinear);rotation(windowAngular)
  if timingSpike then motion(pairedLinear) end
 end
 s.motionBounds=bounds
 s.pitchRate,s.yawRate,s.rollRate=A.rot(A.conj(s.q),ar[1],ar[2],ar[3])
 s.vxWorld,s.vyWorld,s.vzWorld=lr[1],lr[2],lr[3];s.speed=A.norm(lr[1],lr[3])
 s.rate=A.norm(ar[1],ar[2],ar[3]);s.dt=valid and dt or 0.05
 s.hasPoseInterval=not not valid
 s.discontinuity=prev~=nil and not valid
 s.pressureAge=S.pressureTime and math.max(0,os.clock()-S.pressureTime) or nil
 s.pressure=s.pressureAge and s.pressureAge<3 and S.pressure or nil
 -- Native pose and slow physics reads can finish on different ticks.
 s.observedAt=os.clock()
 S.previous=s;return s
end
return S
