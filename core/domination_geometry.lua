-- LZ 01 static block coordinates and provisional propeller swept envelope.
-- Rotation point and world pose are not the radar's physical mounting point.
local A=require('domination_math');local C=require('domination_config');local H=require('domination_hull_profile');local G={}
G.profileId=H.profileId;G.profileSourceSha256=H.sourceSha256
G.origin=C.radarOrigin
G.hullBounds=C.hullBounds
G.layout=C.radarLayout
G.bearings=C.bearingLayout
-- Mounted blade entities are not in the supplied block NBT. These deliberately broad
-- configurable rotor cylinders are provisional, not measured blade dimensions.
G.bounds={{table.unpack(G.hullBounds[1])},{table.unpack(G.hullBounds[2])}}
local rotors={}
for name,p in pairs(G.bearings) do
 local side=name=='aft_port_0' or name=='aft_starboard_3'
 local main=name=='aft_port_1' or name=='aft_starboard_2'
 local radius=side and C.rotorSideRadius or main and C.rotorMainRadius or C.rotorLiftRadius
 local axis=side and 1 or main and 3 or 2
 rotors[#rotors+1]={x=p[1]+.5,y=p[2]+.5,z=p[3]+.5,axis=axis,radius=radius}
 for i=1,3 do local extent=i==axis and C.rotorAxialMargin or radius
  G.bounds[1][i]=math.min(G.bounds[1][i],p[i]+.5-extent)
  G.bounds[2][i]=math.max(G.bounds[2][i],p[i]+.5+extent)
 end
end
G.dirs={down={0,-1,0},fore={0,0,1},aft={0,0,-1},port={1,0,0},starboard={-1,0,0},up={0,1,0}}
function G.group(n)return n:match('^(%a+)_') end
function G.validPose(s)
 local p=s.pivot;return p and s.unitScale and s.q and math.abs(p[1]-G.origin[1])<80 and math.abs(p[2]-G.origin[2])<80 and math.abs(p[3]-G.origin[3])<100
end
function G.offset(s,x,y,z)
 return A.rot(s.q,x+G.origin[1]-s.pivot[1],y+G.origin[2]-s.pivot[2],z+G.origin[3]-s.pivot[3])
end
function G.envelope(s)
 if not G.validPose(s) then return nil end
 local low,high,radius=math.huge,-math.huge,0
 for _,x in ipairs({G.bounds[1][1],G.bounds[2][1]}) do for _,y in ipairs({G.bounds[1][2],G.bounds[2][2]}) do for _,z in ipairs({G.bounds[1][3],G.bounds[2][3]}) do
  local dx,dy,dz=G.offset(s,x,y,z);low=math.min(low,dy);high=math.max(high,dy);radius=math.max(radius,A.norm(dx,dy,dz))
 end end end
 return low,high,radius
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
-- Separate exact-column evidence from uncertainty and provisional rotors.
local mounts={}
for _,p in pairs(G.layout) do
 local key=p[1]..':'..p[3];mounts[key]=math.min(mounts[key] or math.huge,p[2])
end
local function column(x,z)
 local low=H.column(x,z);local mount=mounts[x..':'..z]
 return mount and math.min(low or math.huge,mount) or low
end
local function axisDistance(a,b,r) return math.max(0,math.abs(a-b)-r) end
function G.terrainLocal(s,hit,x,z,heading)
 if not G.validPose(s) or not hit or not A.finite(hit.x) or not A.finite(hit.y) or not A.finite(hit.z)
  or not A.finite(x) or not A.finite(z) or not A.finite(heading) then return nil end
 local h=math.rad(heading);local co,si=math.cos(h),math.sin(h)
 local dx,dz=hit.x-x,hit.z-z
 local lx=co*dx-si*dz+s.pivot[1]-G.origin[1]
 local lz=si*dx+co*dz+s.pivot[3]-G.origin[3]
 local radius=1
 local direct=column(math.floor(lx),math.floor(lz))
 local static
 for ix=math.floor(lx-radius),math.floor(lx+radius) do
  for iz=math.floor(lz-radius),math.floor(lz+radius) do
   local y=column(ix,iz);if y then static=math.min(static or math.huge,y) end
  end
 end
 local rotor
 for _,b in ipairs(rotors) do
  local ax,az=axisDistance(lx,b.x,radius),axisDistance(lz,b.z,radius)
  local y
  if b.axis==2 then
   if ax*ax+az*az<=b.radius*b.radius then y=b.y-C.rotorAxialMargin end
  elseif b.axis==1 then
   if ax<=C.rotorAxialMargin and az<=b.radius then y=b.y-math.sqrt(b.radius*b.radius-az*az) end
  elseif az<=C.rotorAxialMargin and ax<=b.radius then y=b.y-math.sqrt(b.radius*b.radius-ax*ax) end
  if y then rotor=math.min(rotor or math.huge,y) end
 end
 local offset=G.origin[2]-s.pivot[2]
 local fallback=not static
 local sweep=math.min(static or G.bounds[1][2],rotor or math.huge)
 return {localX=lx,localZ=lz,staticOffset=static and static+offset,
  exactStaticOffset=direct and direct+offset,rotorOffset=rotor and rotor+offset,
  sweepOffset=sweep+offset,fallback=fallback}
end
function G.terrainTiltLoss(s,radius)
 return 2*radius*math.sin(math.rad(math.abs(s.tilt or 0))/2)
end
return G
