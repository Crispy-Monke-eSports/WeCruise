-- LZ 01 confirmed underside and independently measured rotor swept envelopes.
-- Rotation point and world pose are not the radar's physical mounting point.
local A=require('domination_math');local C=require('domination_config');local H=require('domination_static_hull');local B=require('domination_rotor_profile');local G={}
G.profileId=H.profileId;G.profileSourceSha256=H.sourceSha256;G.rotorProfileId=B.profileId;G.rotorProfile=B.rotors
G.origin=C.radarOrigin
G.hullBounds=C.hullBounds
G.layout=C.radarLayout
G.bearings=C.bearingLayout
-- Retain surveyed global hull bounds. Add the confirmed static underside
-- footprint and measured full-block cylinders; never infer interior or mass.
G.bounds={{table.unpack(G.hullBounds[1])},{table.unpack(G.hullBounds[2])}}
for z,row in pairs(H.lowerRows) do
 for i=1,#row do
  if row:sub(i,i)~='.' then
   local x=i-34
   G.bounds[1][1]=math.min(G.bounds[1][1],x);G.bounds[2][1]=math.max(G.bounds[2][1],x+1)
   G.bounds[1][3]=math.min(G.bounds[1][3],z);G.bounds[2][3]=math.max(G.bounds[2][3],z+1)
  end
 end
end
local rotors={}
assert(B.sourceSha256==H.sourceSha256,'Rotor/hull source mismatch')
for name,p in pairs(G.bearings) do
 local b=assert(B.rotors[name],'Missing measured rotor '..name)
 for i=1,3 do assert(b.mount[i]==p[i],'Rotor mount mismatch '..name) end
 local radius=math.sqrt(b.radiusSquared)
 rotors[#rotors+1]={name=name,x=p[1]+.5,y=p[2]+.5,z=p[3]+.5,axis=b.axis,radius=radius,axialMin=b.axialMin,axialMax=b.axialMax}
 for i=1,3 do
  local lo=i==b.axis and b.axialMin or -radius
  local hi=i==b.axis and b.axialMax or radius
  G.bounds[1][i]=math.min(G.bounds[1][i],p[i]+.5+lo)
  G.bounds[2][i]=math.max(G.bounds[2][i],p[i]+.5+hi)
 end
end
for name in pairs(B.rotors) do assert(G.bearings[name],'Unmapped measured rotor '..name) end
G.dirs={down={0,-1,0},fore={0,0,1},aft={0,0,-1},port={1,0,0},starboard={-1,0,0},up={0,1,0}}
function G.group(n)return n:match('^(%a+)_') end
function G.validPose(s)
 local p=s.pivot;return p and s.unitScale and s.q and math.abs(p[1]-G.origin[1])<80 and math.abs(p[2]-G.origin[2])<80 and math.abs(p[3]-G.origin[3])<100
end
function G.offset(s,x,y,z)
 return A.rot(s.q,x+G.origin[1]-s.pivot[1],y+G.origin[2]-s.pivot[2],z+G.origin[3]-s.pivot[3])
end
-- Geometry is independent of route authority and time. Cache only the
-- pure numerical envelope, keyed by every mutable input, even in replay.
local lastEnvelope
function G.envelope(s)
 if not G.validPose(s) then return nil end
 local p,q=s.pivot,s.q;local old=lastEnvelope
 if old and old[1]==p[1] and old[2]==p[2] and old[3]==p[3] and old[4]==q.w and old[5]==q.x and old[6]==q.y and old[7]==q.z then
  return old[8],old[9],old[10]
 end
 local low,high,radius=math.huge,-math.huge,0
 for _,x in ipairs({G.bounds[1][1],G.bounds[2][1]}) do for _,y in ipairs({G.bounds[1][2],G.bounds[2][2]}) do for _,z in ipairs({G.bounds[1][3],G.bounds[2][3]}) do
  local dx,dy,dz=G.offset(s,x,y,z);low=math.min(low,dy);high=math.max(high,dy);radius=math.max(radius,A.norm(dx,dy,dz))
 end end end
 lastEnvelope={p[1],p[2],p[3],q.w,q.x,q.y,q.z,low,high,radius}
 return low,high,radius
end
-- Extra support of the surveyed hull+rotor enclosing box over a signed
-- world-yaw interval, in each current body radar direction. The continuous
-- sinusoidal extrema are evaluated analytically, not just at endpoints.
-- The result is a conservative swept extension, not a certificate that
-- unobserved volume is free.
local sweepCache;local sweepHits,sweepMisses=0,0
local function copySweep(v)local out={};for n,x in pairs(v)do out[n]=x end;return out end
function G.sweepStats()return {hits=sweepHits,misses=sweepMisses} end
function G.yawSweep(s,first,last)
 if not G.validPose(s) or not A.finite(first) or not A.finite(last) then return nil end
 local p,q=s.pivot,s.q;local old=sweepCache
 if old and old[1]==p[1] and old[2]==p[2] and old[3]==p[3] and old[4]==q.w and old[5]==q.x and old[6]==q.y and old[7]==q.z and old[8]==first and old[9]==last then
  sweepHits=sweepHits+1;return copySweep(old[10])
 end
 sweepMisses=sweepMisses+1
 local lo,hi=math.rad(math.min(0,first,last)),math.rad(math.max(0,first,last))
 local out={}
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  local d=G.dirs[n];local dx,dy,dz=A.rot(s.q,d[1],d[2],d[3])
  local initial,swept=-math.huge,-math.huge
  for _,x in ipairs({G.bounds[1][1],G.bounds[2][1]}) do
   for _,y in ipairs({G.bounds[1][2],G.bounds[2][2]}) do
    for _,z in ipairs({G.bounds[1][3],G.bounds[2][3]}) do
     local wx,wy,wz=G.offset(s,x,y,z)
     local a,b,c=dx*wx+dz*wz,dx*wz-dz*wx,dy*wy
     local function at(t)return a*math.cos(t)+b*math.sin(t)+c end
     initial=math.max(initial,a+c);swept=math.max(swept,at(lo),at(hi))
     local peak=math.atan2(b,a)
     if peak+2*math.pi*math.ceil((lo-peak)/(2*math.pi))<=hi then swept=math.max(swept,A.norm(a,b)+c) end
    end
   end
  end
  out[n]=math.max(0,swept-initial)
 end
 sweepCache={p[1],p[2],p[3],q.w,q.x,q.y,q.z,first,last,out}
 return copySweep(out)
end
function G.lowest(s) local low=G.envelope(s);return low end
function G.worldPoint(s,x,y,z)
 if not G.validPose(s) then return end
 local dx,dy,dz=G.offset(s,x,y,z);return s.x+dx,s.y+dy,s.z+dz
end
function G.ray(s,name)
 local p=G.layout[name];local v=G.dirs[G.group(name)]
 if not p or not v or not G.validPose(s) then return nil end
 local x,y,z=p[1]+.5+v[1]*.51,p[2]+.5+v[2]*.51,p[3]+.5+v[3]*.51
 local wx,wy,wz=G.worldPoint(s,x,y,z);local dx,dy,dz=A.rot(s.q,v[1],v[2],v[3])
 return {localOrigin={x,y,z},worldOrigin={wx,wy,wz},localDirection=v,worldDirection={dx,dy,dz}}
end
function G.centerReference(s)
 return G.worldPoint(s,.5,0,.5)
end
-- Transform the observed terrain point into the intended level hull.
-- Separate static column evidence from measured moving rotor envelopes.
local mounts={}
for _,p in pairs(G.layout) do
 local key=p[1]..':'..p[3];mounts[key]=math.min(mounts[key] or math.huge,p[2])
end
local function column(x,z)
 local low=H.column(x,z);local mount=mounts[x..':'..z]
 return mount and math.min(low or math.huge,mount) or low
end
local function axisDistance(a,b,r) return math.max(0,math.abs(a-b)-r) end
local function overlaps(a,center,b,r)
 return a+r>=center+b.axialMin and a-r<=center+b.axialMax
end
-- Lowest point of a signed full-block swept cylinder intersecting a
-- horizontal patch. At radius=0 this is exact for the cylinder model.
local function rotorLow(b,lx,lz,radius)
 local ax,az=axisDistance(lx,b.x,radius),axisDistance(lz,b.z,radius)
 local r2=b.radius*b.radius
 if b.axis==2 then
  if ax*ax+az*az<=r2 then return b.y+b.axialMin end
 elseif b.axis==1 then
  if overlaps(lx,b.x,b,radius) and az<=b.radius then return b.y-math.sqrt(math.max(0,r2-az*az)) end
 elseif overlaps(lz,b.z,b,radius) and ax<=b.radius then
  return b.y-math.sqrt(math.max(0,r2-ax*ax))
 end
end
local terrainCache={};local terrainCacheCount=0;local terrainCacheOffset
local function detached(v)local o={};for k,w in pairs(v) do o[k]=w end;return o end
function G.terrainLocal(s,hit,x,z,heading)
 if not G.validPose(s) or not hit or not A.finite(hit.x) or not A.finite(hit.y) or not A.finite(hit.z)
  or not A.finite(x) or not A.finite(z) or not A.finite(heading) then return nil end
 local h=math.rad(heading);local co,si=math.cos(h),math.sin(h)
 local dx,dz=hit.x-x,hit.z-z
 local lx=co*dx-si*dz+s.pivot[1]-G.origin[1]
 local lz=si*dx+co*dz+s.pivot[3]-G.origin[3]
 local offset=G.origin[2]-s.pivot[2]
 -- Exact numeric local coordinates and offset are the entire geometry
 -- input. Never cache clearance permissions, radar age or a world hit.
 if terrainCacheOffset~=offset or terrainCacheCount>=64 then terrainCache={};terrainCacheCount=0;terrainCacheOffset=offset end
 local cached=terrainCache[lx] and terrainCache[lx][lz]
 if cached then return detached(cached) end
 local radius=1
 local direct=column(math.floor(lx),math.floor(lz))
 local static
 for ix=math.floor(lx-radius),math.floor(lx+radius) do
  for iz=math.floor(lz-radius),math.floor(lz+radius) do
   local y=column(ix,iz);if y then static=math.min(static or math.huge,y) end
  end
 end
 local rotor,exactRotor
 for _,b in ipairs(rotors) do
  local v=rotorLow(b,lx,lz,radius)
  if v then rotor=math.min(rotor or math.huge,v) end
  local exact=rotorLow(b,lx,lz,0)
  if exact then exactRotor=math.min(exactRotor or math.huge,exact) end
 end
 -- An empty static column is not unknown if the rotor alone occupies it.
 -- A point outside both modeled surfaces still uses conservative fallback.
 local fallback=not static and not rotor
 local sweep=math.min(static or math.huge,rotor or math.huge)
 if fallback then sweep=G.bounds[1][2] end
 local result={localX=lx,localZ=lz,staticOffset=static and static+offset,
  exactStaticOffset=direct and direct+offset,rotorOffset=rotor and rotor+offset,
  exactRotorOffset=exactRotor and exactRotor+offset,
  sweepOffset=sweep+offset,fallback=fallback}
 terrainCache[lx]=terrainCache[lx] or {};terrainCache[lx][lz]=result;terrainCacheCount=terrainCacheCount+1
 return detached(result)
end
function G.terrainTiltLoss(s,radius)
 return 2*radius*math.sin(math.rad(math.abs(s.tilt or 0))/2)
end
return G
