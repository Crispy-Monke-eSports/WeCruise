local A=require('domination_math');local C=require('domination_config')
local S={}
local function vectorCall(fn)
 if type(fn)~='function' then return end
 local ok,x,y,z=pcall(function() return A.xyz(fn()) end)
 if ok then return x,y,z end
end
-- Some Sable versions expose per-tick deltas, others physical rates.
-- Compare native vectors with pose deltas before trusting the unit/frame.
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
  return reference,'pose (native mismatch)'
 end
 if angular and valid and mode=='auto' then
  for i=1,3 do v[i]=C.rateBlend*v[i]+(1-C.rateBlend)*reference[i] end
  return v,'blend x'..k
 end
 return v,'native x'..k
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
-- Never derive a rate across a failed pose read. Native unit calibration is retained.
function S.resetPose() S.previous=nil end
function S.sample()
 local pose,poseTime,ax,ay,az,vx,vy,vz
 local function readPose() pose=sublevel.getLogicalPose();poseTime=os.clock() end
 local function angular() if C.nativeAngular~='pose' then ax,ay,az=vectorCall(sublevel.getAngularVelocity) end end
 local function linear() if C.nativeLinear~='pose' then vx,vy,vz=vectorCall(sublevel.getLinearVelocity) end end
 if parallel then parallel.waitForAll(readPose,angular,linear) else readPose();angular();linear() end
 local s={time=poseTime,nativePosition=pose.position}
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
 local ar,lr
 ar,s.angularSource=choose('angular',C.nativeAngular,ax and {math.deg(ax),math.deg(ay),math.deg(az)},pr,true,valid)
 lr,s.linearSource=choose('linear',C.nativeLinear,vx and {vx,vy,vz},vr,false,valid)
 s.pitchRate,s.yawRate,s.rollRate=A.rot(A.conj(s.q),ar[1],ar[2],ar[3])
 s.vxWorld,s.vyWorld,s.vzWorld=lr[1],lr[2],lr[3];s.speed=A.norm(lr[1],lr[3])
 s.rate=A.norm(ar[1],ar[2],ar[3]);s.dt=valid and dt or 0.05
 s.hasPoseInterval=not not valid
 s.discontinuity=prev~=nil and not valid
 s.pressureAge=S.pressureTime and math.max(0,os.clock()-S.pressureTime) or nil
 s.pressure=s.pressureAge and s.pressureAge<3 and S.pressure or nil
 s.physics=S.physics
 -- Native pose and slow physics reads can finish on different ticks.
 s.observedAt=os.clock()
 S.previous=s;return s
end
return S
