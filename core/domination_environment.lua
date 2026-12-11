-- Pure radar environment projection and observed-clearance model.
-- Inputs are detached driver rows and the associated pose; no peripheral I/O.
local A=require('domination_math');local C=require('domination_config')
local G=require('domination_geometry');local State=require('domination_state');local E={}
function E.project(s,readings)
 local out={ready=false,kind='RADAR GEOMETRY INVALID',groups={},obstacles={},hits={},time=s.time,x=s.x,y=s.y,z=s.z,q=s.q}
 local low=G.lowest(s);if not low or s.tilt>8 then return out end;out.lowest=low
 local surface,lower,landable=nil,math.huge,true
 local localLower=math.huge;local localComplete=true
 local _,_,radius=G.envelope(s);local _,_,heading=A.orientation(s.q)
 local tiltLoss=G.terrainTiltLoss(s,radius)
 local period=C.radarCacheTicks/C.simulationTicksPerSecond
 for g in pairs(G.dirs) do out.groups[g]={count=0,online=0,distance=math.huge,cacheAgeBound=period} end
 out.readings={}
 for n,p in pairs(G.layout) do
  local g=G.group(n);local v=G.dirs[g];local a=out.groups[g];a.count=a.count+1
  local row=State.copy(readings[n] or {kind='UNKNOWN',error='Missing observation'})
  row.mount=p;row.direction=v;out.readings[n]=row
  local d,k=row.raw,row.kind
  -- A read returns a cached beam. The source tick is not exported by
  -- Avionics; include one internal period plus acquisition/pose skew.
  local age=period
  if A.finite(row.contactStarted) and A.finite(row.contactFinished) and row.contactFinished>=row.contactStarted then
   age=age+math.max(math.abs(row.contactStarted-s.time),math.abs(row.contactFinished-s.time))
  end
  row.cacheAgeBound=age;row.sourceEarliest=s.time-age
  a.cacheAgeBound=math.max(a.cacheAgeBound,age)
  if d then
   a.online=a.online+1
   local x,y,z=p[1]+.5+v[1]*.51,p[2]+.5+v[2]*.51,p[3]+.5+v[3]*.51
   local _,oy=G.offset(s,x,y,z);local _,dy=A.rot(s.q,v[1],v[2],v[3])
   row.ray=G.ray(s,n)
   local gap
   if g=='down' then
    gap=low-oy-dy*d
    out.downReadings=out.downReadings or {};out.downReadings[n]={kind=k,raw=d,clearance=gap}
    if n=='down_0' and k=='terrain' then out.down0Distance=d+.01 end
    if gap<lower then lower=gap;out.limitingRadar=n end
    if k=='terrain' then surface=math.max(surface or -math.huge,s.y-gap) elseif k=='ship' then landable=false end
   else
    local extent=g=='fore' and G.bounds[2][3]-z or g=='aft' and z-G.bounds[1][3] or g=='port' and G.bounds[2][1]-x or g=='starboard' and x-G.bounds[1][1] or G.bounds[2][2]-y
    gap=d-math.max(0,extent)
   end
   if k~='NO RETURN' then local wx,wy,wz=G.worldPoint(s,x+v[1]*d,y+v[2]*d,z+v[3]*d);out.hits[n]={kind=k,x=wx,y=wy,z=wz} end
   if g=='down' then
    local h=out.hits[n]
    if k=='terrain' and h then
     local localHull=G.terrainLocal(s,h,s.x,s.z,heading)
     if localHull then
      local localGap=s.y+localHull.sweepOffset-tiltLoss-h.y
      row.localClearance=localGap;row.localHull=localHull
      out.downReadings[n].localClearance=localGap
      if localGap<localLower then localLower=localGap;out.localLimitingRadar=n end
     else localComplete=false end
    else localComplete=false end
   end
   out.readings[n].clearance=gap;out.readings[n].hit=out.hits[n]
   a.distance=math.min(a.distance,gap)
  end
 end
 for g,a in pairs(out.groups) do a.ready=a.online==a.count;a.distance=a.distance<math.huge and a.distance or nil;if g~='down' then out.obstacles[g]=a end end
 local down=out.groups.down;out.ready=down.ready and landable;
 if out.ready and localComplete and localLower<math.huge then out.localClearance=localLower;out.hullProfileId=G.profileId end;out.range=lower<math.huge and math.max(0,lower) or nil
 if not out.ready then out.kind='DOWN RADAR INCOMPLETE' elseif surface and math.abs(s.y-surface-lower)<.0001 then out.kind='terrain';out.surfaceRefY=surface;out.surfaceWorldY=surface+low;out.clearance=lower;out.measured=lower else out.kind='NO RETURN' end
 return out
end
-- Local observation memory, planning context only: points and individual
-- ray segments, never a voxel/volume clearance certificate.
local function memoryNear(row,s,ttl)
 return A.finite(row.time) and s.time>=row.time and s.time-row.time<=ttl and A.norm(row.x-s.x,row.z-s.z)<=300
end
function E.observeMemory(previous,scan,s,generation)
 local out={generation=generation,contacts={},rays={}}
 if not G.validPose(s) or s.poseValid==false or not A.finite(s.time) then return out end
 local contacts,rays={},{}
 if previous and previous.generation==generation then
  for _,row in ipairs(previous.contacts or {}) do if memoryNear(row,s,row.kind=='terrain' and 6 or 1) then contacts[row.key]=row end end
  for _,row in ipairs(previous.rays or {}) do if memoryNear(row,s,1) then rays[row.key]=row end end
 end
 local function cell(x,y,z)return math.floor(x/4)..':'..math.floor(y/4)..':'..math.floor(z/4) end
 for n,row in pairs(scan.readings or {}) do
  local src=n:match('^down_') and scan.downSource or scan
  local ray=row.ray
  if src and A.finite(src.time) and s.time>=src.time and s.time-src.time<=1
   and A.finite(row.raw) and row.raw>=0 and ray and ray.worldOrigin and ray.worldDirection then
   local x,y,z=table.unpack(ray.worldOrigin);local dx,dy,dz=table.unpack(ray.worldDirection)
   if A.finite(x) and A.finite(y) and A.finite(z) and A.finite(dx) and A.finite(dy) and A.finite(dz) then
    local h=row.hit or (scan.hits and scan.hits[n])
    if h and A.finite(h.x) and A.finite(h.y) and A.finite(h.z) then
     local kind=h.kind=='terrain' and 'terrain' or h.kind=='ship' and 'ship' or 'unknown'
     local key=kind=='terrain' and kind..':'..cell(h.x,h.y,h.z) or kind..':'..n
     contacts[key]={key=key,kind=kind,x=h.x,y=h.y,z=h.z,time=src.time,poseRevision=src.poseRevision,beam=n}
    end
    -- A hit terminates the observed free ray; leave a full block at the
    -- endpoint. Unknown readings never imply a free segment.
    if row.kind=='NO RETURN' or row.kind=='terrain' or row.kind=='ship' then
     local key=n..':'..cell(x,y,z);local d=math.max(0,row.raw-1)
     rays[key]={key=key,x=x,y=y,z=z,ex=x+dx*d,ey=y+dy*d,ez=z+dz*d,time=src.time,poseRevision=src.poseRevision,beam=n}
    end
   end
  end
 end
 local function bounded(src,dst,limit)
  for _,row in pairs(src) do dst[#dst+1]=row end
  table.sort(dst,function(a,b)return a.time>b.time or a.time==b.time and a.key<b.key end)
  while #dst>limit do dst[#dst]=nil end
 end
 bounded(contacts,out.contacts,48);bounded(rays,out.rays,32)
 return out
end
function E.terrainMemory(s)
 local out={};local m=s.radar and s.radar.localMemory
 if not m or m.generation~=s.radar.generation then return out end
 for _,row in ipairs(m.contacts or {}) do if row.kind=='terrain' and memoryNear(row,s,6) then out[#out+1]=row end end
 return out
end
-- Shared snapshot correction for the planner and fast actuator guard.
-- A partial scan may still provide independent vertical protection, but never
-- authorizes translation or yaw. Local scan time is not a source timestamp.
function E.clearances(s)
 local r=s.radar
 local hullLow,_,radius=G.envelope(s)
 if not hullLow or s.tilt>8 or not r or not r.q or not A.finite(r.time) or s.time<r.time or s.time-r.time>1
  or not A.finite(r.x) or not A.finite(r.y) or not A.finite(r.z) then return {} end
 local motion=s.motionBounds or {}
 local speed,vy,yaw=math.max(s.speed or 0,motion.speed or 0),s.vyWorld or 0,math.max(math.abs(s.yawRate or 0),motion.yaw or 0)
 local period=C.radarCacheTicks/C.simulationTicksPerSecond
 local function uncertaintyBase(src)
  if not src.q or not A.finite(src.time) or s.time<src.time or s.time-src.time>1
   or not A.finite(src.x) or not A.finite(src.y) or not A.finite(src.z) then return nil end
  local ax,ay,az=A.rotation(A.mul(s.q,A.conj(src.q)))
  return A.norm(s.x-src.x,s.z-src.z)+math.rad(A.norm(ax,ay,az))*radius
 end
 local downSource=r.downSource or r
 local function ageFor(n)
  local a=r.groups and r.groups[n];local age=a and a.cacheAgeBound
  return A.finite(age) and math.max(period,age) or period
 end
 local downAge,upAge=ageFor('down'),ageFor('up')
 local sideBase=uncertaintyBase(r);local downBase=downSource==r and sideBase or uncertaintyBase(downSource)
 local rate=speed+math.rad(math.max(s.rate or yaw,motion.rate or 0))*radius
 local downUncertainty=downBase and downBase+rate*downAge
 local function available(n)
  local a=r.groups and r.groups[n]
  local error=n=='down' and downUncertainty or (n~='down' and sideBase and sideBase+rate*ageFor(n) or nil)
  if error and a and a.ready and A.finite(a.distance) then return a.distance-error end
 end
 local down,up=available('down'),available('up')
 local localDown=downUncertainty and A.finite(r.localClearance) and r.localClearance-downUncertainty+math.min(0,s.y-downSource.y)-downAge*math.max(0,-vy,motion.down or 0) or nil
 return {radius=radius,localDown=localDown,fore=available('fore'),aft=available('aft'),port=available('port'),starboard=available('starboard'),
  down=down and A.finite(downSource.lowest) and down+math.min(0,s.y+hullLow-downSource.y-downSource.lowest)-downAge*math.max(0,-vy,motion.down or 0) or nil,
  up=up and up-math.max(0,s.y-r.y)-upAge*math.max(0,vy,motion.up or 0) or nil,
  ready=r.ready and downUncertainty~=nil}
end
-- The central radar and the swept hull minimum describe different locations.
-- Keep the conservative hull clearance for protection; never silently use it
-- as evidence that the central underside is at the requested landing height.
function E.centerClearance(s)
 local r=s.radar
 local hit=r and r.hits and r.hits.down_0
 if not r or not r.ready or r.kind~='terrain' or not hit or hit.kind~='terrain' or not A.finite(hit.y)
  or not A.finite(r.time) or s.time<r.time or s.time-r.time>1 then return nil end
 local stamp=r.downSource and r.downSource.time or r.time
 if s.time<stamp or s.time-stamp>1 then return nil end
 local _,y=G.centerReference(s)
 if A.finite(y) then return y-hit.y end
end
-- Downward radar may see the seabed rather than the water surface.
-- Keep raw center clearance for diagnostics and expose the actual hover reference.
function E.hoverClearance(s)
 local center=E.centerClearance(s)
 if not A.finite(center) then return nil end
 local hit=s.radar.hits.down_0
 return center-math.max(0,C.seaLevelY-hit.y),math.max(hit.y,C.seaLevelY),hit.y<C.seaLevelY and 'SEA_LEVEL' or 'TERRAIN'
end
function E.arrivalEvidence(s,requested,tolerance,seaLimited,minimum)
 local gaps=E.clearances(s)
 if not gaps.ready then return false,'RADAR' end
 for _,n in ipairs({'down','up','fore','aft','port','starboard'}) do
  if not A.finite(gaps[n]) then return false,'RADAR_'..n:upper() end
 end
 local center=E.hoverClearance(s)
 if not A.finite(center) then return false,'CENTER_RADAR' end
 -- Fixed-layout arrivals verify the effective ordered clearance, including
 -- any conservative floor/obstacle margin. Never accept arbitrary excess height.
 if center+1e-6<(minimum or requested) then return false,'CENTER_TOO_LOW' end
 if math.abs(center-requested)>tolerance then
  return false,center>requested+tolerance and 'CENTER_TOO_HIGH' or 'CENTER_TOO_LOW'
 end
 return true
end
return E
