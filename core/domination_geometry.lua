-- LZ 01 static block coordinates and provisional propeller swept envelope.
-- Rotation point and world pose are not the radar's physical mounting point.
local A=require('domination_math');local C=require('domination_config');local G={}
G.origin=C.radarOrigin
G.hullBounds=C.hullBounds
G.layout=C.radarLayout
G.bearings=C.bearingLayout
-- Mounted blade entities are not in the supplied block NBT. These deliberately broad
-- configurable rotor cylinders are provisional, not measured blade dimensions.
G.bounds={{table.unpack(G.hullBounds[1])},{table.unpack(G.hullBounds[2])}}
for name,p in pairs(G.bearings) do
 local side=name=='aft_port_0' or name=='aft_starboard_3'
 local main=name=='aft_port_1' or name=='aft_starboard_2'
 local radius=side and C.rotorSideRadius or main and C.rotorMainRadius or C.rotorLiftRadius
 local axis=side and 1 or main and 3 or 2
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
return G
