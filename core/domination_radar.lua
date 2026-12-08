-- Fixed LZ01 layout from Avionics PeripheralNames in the 2026-12-08 save.
-- Coordinates are block offsets from down_0 (20481039,101,20485128), bow +Z.
local A=require('domination_math');local C=require('domination_config');local R={}
R.origin={20481039,101,20485128}
R.bounds={{-28,0,-49},{29,41,53}} -- block faces; static hull, not swept propellers
R.layout={
 down_0={0,0,0},down_1={16,11,30},down_2={0,3,41},down_3={-16,11,30},
 down_4={-16,11,-30},down_5={16,11,-30},down_6={0,7,-33},
 fore_0={0,7,45},fore_1={-10,13,33},fore_2={10,13,33},fore_3={0,30,45},
 port_0={10,8,0},port_1={28,13,39},port_2={28,13,-39},
 starboard_0={-28,13,-39},starboard_1={-28,13,39},starboard_2={-10,8,0},
 up_0={0,40,-11},up_1={0,40,11}}
R.bearings={aft_port_0={3,13,-36},aft_port_1={10,13,-32},aft_port_2={25,12,-30},aft_port_3={25,14,-30},aft_starboard_0={-25,12,-30},aft_starboard_1={-25,14,-30},aft_starboard_2={-10,13,-32},aft_starboard_3={-3,13,-36},fore_port_0={25,12,30},fore_port_1={25,14,30},fore_starboard_0={-25,12,30},fore_starboard_1={-25,14,30}}
local dirs={down={0,-1,0},fore={0,0,1},port={1,0,0},starboard={-1,0,0},up={0,1,0}}
local function group(n)return n:match('^(%a+)_') end
local function validPose(s)
 local p=s.pivot;return p and s.unitScale and s.q and math.abs(p[1]-R.origin[1])<80 and math.abs(p[2]-R.origin[2])<80 and math.abs(p[3]-R.origin[3])<100
end
local function offset(s,x,y,z)
 return A.rot(s.q,x+R.origin[1]-s.pivot[1],y+R.origin[2]-s.pivot[2],z+R.origin[3]-s.pivot[3])
end
function R.lowest(s)
 if not validPose(s) then return nil end
 local low=math.huge
 for _,x in ipairs({R.bounds[1][1],R.bounds[2][1]}) do for _,y in ipairs({0,41}) do for _,z in ipairs({-49,53}) do local _,dy=offset(s,x,y,z);low=math.min(low,dy) end end end
 return low
end
local function read(n)
 local ok,c,r=pcall(function()
  local name='ship_radar_'..n;assert(peripheral.getType(name)=='radar');local p=assert(peripheral.wrap(name));return p.getContact(),p.getRange()
 end)
 if not ok or not A.finite(r) or r<2 then return nil end
 if c==nil then return r,'NO RETURN' end
 if type(c)~='table' or not A.finite(c.distance) or c.distance<0 or c.distance>r+.01 or (c.kind~='terrain' and c.kind~='ship') then return nil end
 return c.distance,c.kind
end
-- Unit test fixtures may explicitly select the old single-ray model.
local function legacy(s)
 local d,k=read('down_0');if not d then return {ready=false,kind='NO DOWN RADAR'} end
 if k=='NO RETURN' then return {ready=true,kind=k,range=d} end
 if k~='terrain' then return {ready=false,kind=k} end
 local h=(d+.01)*math.cos(math.rad(s.tilt));return {ready=true,kind=k,clearance=h,measured=h,surfaceRefY=s.y-h,range=256}
end
function R.sample(s)
 if not C.fixedRadarLayout then return legacy(s) end
 local out={ready=false,kind='RADAR GEOMETRY INVALID',groups={},obstacles={},time=s.time}
 local low=R.lowest(s);if not low or s.tilt>8 then return out end
 local surface,lower,landable=nil,math.huge,true
 for g in pairs(dirs) do out.groups[g]={count=0,online=0,distance=math.huge} end
 for n,p in pairs(R.layout) do
  local g=group(n);local v=dirs[g];local a=out.groups[g];a.count=a.count+1
  local d,k=read(n)
  if d then
   a.online=a.online+1
   local x,y,z=p[1]+.5+v[1]*.51,p[2]+.5+v[2]*.51,p[3]+.5+v[3]*.51
   local _,oy=offset(s,x,y,z);local _,dy=A.rot(s.q,v[1],v[2],v[3])
   local gap
   if g=='down' then
    gap=low-oy-dy*d;lower=math.min(lower,gap)
    if k=='terrain' then surface=math.max(surface or -math.huge,s.y-gap) elseif k=='ship' then landable=false end
   else
    local extent=g=='fore' and 53-z or g=='port' and 29-x or g=='starboard' and x+28 or 41-y
    gap=d-math.max(0,extent)
   end
   a.distance=math.min(a.distance,gap)
  end
 end
 for g,a in pairs(out.groups) do a.ready=a.online==a.count;a.distance=a.distance<math.huge and a.distance or nil;if g~='down' then out.obstacles[g]=a end end
 local down=out.groups.down;out.ready=down.ready and landable;out.range=lower<math.huge and math.max(0,lower) or nil
 if not out.ready then out.kind='DOWN RADAR INCOMPLETE' elseif surface and math.abs(s.y-surface-lower)<.0001 then out.kind='terrain';out.surfaceRefY=surface;out.clearance=lower;out.measured=lower else out.kind='NO RETURN' end
 return out
end
-- Latest snapshot, no automatic climb around a detected obstacle; preserve route.
function R.protect(s,g)
 if not C.fixedRadarLayout or not g then return g end
 local r=s.radar;local fresh=r and A.finite(r.time) and s.time-r.time<=1 and s.time>=r.time
 local function available(n) local a=fresh and r.groups and r.groups[n];return a and a.ready and A.finite(a.distance) and a.distance or nil end
 local f,p,t,u,d=available('fore'),available('port'),available('starboard'),available('up'),available('down')
 local safe={};for k,v in pairs(g) do safe[k]=v end
 local function brake(v,a,delay)return v*delay+v*v/(2*a) end
 local speed=s.speed or 0;local vy=s.vyWorld or 0;local yaw=math.abs(s.yawRate or 0)
 local turn=math.abs(A.angle(g.heading or s.heading,s.heading))>2 or g.alignTurn or yaw>.5
 local limit=10+brake(speed,C.brakeAccel,C.brakeDelay)
 local low=d and d-(math.max(0,-vy)*math.max(0,s.time-r.time)+.5*math.max(0,-vy))
 local rotating=turn and (not p or not t or not f or math.min(p,t,f)<60)
 local moving=not f or not p or not t or not low or math.min(p,t)<4 or f<limit or low<C.minTravelClearance or rotating
 if moving then
  safe.x,safe.z,safe.heading=s.x,s.z,s.heading;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.brakeOnly=true;safe.radarHold=true
  if g.travel or g.alignTurn then safe.y=s.y;safe.descentLimit=0 end
 end
 if not low or (g.arrivalAligned and (not r.ready or r.kind~='terrain')) or (not g.arrivalAligned and low< C.minTravelClearance+brake(math.max(0,-vy),C.descentBrake,1)) then
  safe.y=math.max(s.y,safe.y or s.y);safe.descentLimit=0;safe.arrivalAligned=false;safe.radarDescentBlocked=true
 end
 if not u or u<4+brake(math.max(0,vy),C.climbBrake,1) then
  safe.y=math.min(s.y,safe.y or s.y);safe.climbLimit=0;safe.radarClimbBlocked=true
 end
 return safe
end
return R
