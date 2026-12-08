-- Fixed LZ01 layout from updated 2026-12-08 sublevels(1).zip (names AND block facing).
-- Coordinates are block offsets from down_0 (20481039,101,20485128), bow +Z.
local A=require('domination_math');local C=require('domination_config');local R={};local P=require('domination_performance')
R.origin={20481039,101,20485128}
R.hullBounds={{-28,0,-49},{29,41,53}} -- permanent static box, block faces
R.layout={
 down_0={0,0,0},down_1={16,11,30},down_2={0,3,41},down_3={-16,11,30},
 down_4={-16,11,-30},down_5={16,11,-30},aft_0={0,7,-33}, -- same block formerly facing down
 fore_0={0,7,45},fore_1={-10,13,33},fore_2={10,13,33},fore_3={0,30,45},
 port_0={10,8,0},port_1={28,13,39},port_2={28,13,-39},
 starboard_0={-28,13,-39},starboard_1={-28,13,39},starboard_2={-10,8,0},
 up_0={0,40,-11},up_1={0,40,11}}
R.bearings={aft_port_0={3,13,-36},aft_port_1={10,13,-32},aft_port_2={25,12,-30},aft_port_3={25,14,-30},aft_starboard_0={-25,12,-30},aft_starboard_1={-25,14,-30},aft_starboard_2={-10,13,-32},aft_starboard_3={-3,13,-36},fore_port_0={25,12,30},fore_port_1={25,14,30},fore_starboard_0={-25,12,30},fore_starboard_1={-25,14,30}}
-- Mounted blade entities are not in the supplied block NBT. These deliberately broad
-- configurable rotor cylinders are provisional, not measured blade dimensions.
R.bounds={{-28,0,-49},{29,41,53}}
for name,p in pairs(R.bearings) do
 local side=name=='aft_port_0' or name=='aft_starboard_3'
 local main=name=='aft_port_1' or name=='aft_starboard_2'
 local radius=side and C.rotorSideRadius or main and C.rotorMainRadius or C.rotorLiftRadius
 local axis=side and 1 or main and 3 or 2
 for i=1,3 do local extent=i==axis and C.rotorAxialMargin or radius
  R.bounds[1][i]=math.min(R.bounds[1][i],p[i]+.5-extent)
  R.bounds[2][i]=math.max(R.bounds[2][i],p[i]+.5+extent)
 end
end
local dirs={down={0,-1,0},fore={0,0,1},aft={0,0,-1},port={1,0,0},starboard={-1,0,0},up={0,1,0}}
local function group(n)return n:match('^(%a+)_') end
local function validPose(s)
 local p=s.pivot;return p and s.unitScale and s.q and math.abs(p[1]-R.origin[1])<80 and math.abs(p[2]-R.origin[2])<80 and math.abs(p[3]-R.origin[3])<100
end
local function offset(s,x,y,z)
 return A.rot(s.q,x+R.origin[1]-s.pivot[1],y+R.origin[2]-s.pivot[2],z+R.origin[3]-s.pivot[3])
end
function R.envelope(s)
 if not validPose(s) then return nil end
 local low,high,radius=math.huge,-math.huge,0
 for _,x in ipairs({R.bounds[1][1],R.bounds[2][1]}) do for _,y in ipairs({R.bounds[1][2],R.bounds[2][2]}) do for _,z in ipairs({R.bounds[1][3],R.bounds[2][3]}) do
  local dx,dy,dz=offset(s,x,y,z);low=math.min(low,dy);high=math.max(high,dy);radius=math.max(radius,A.norm(dx,dy,dz))
 end end end
 return low,high,radius
end
function R.lowest(s) local low=R.envelope(s);return low end
function R.worldPoint(s,x,y,z)
 if not validPose(s) then return end
 local dx,dy,dz=offset(s,x,y,z);return s.x+dx,s.y+dy,s.z+dz
end
local function read(n)
 local ok,c,r=pcall(function()
  local name='ship_radar_'..n;assert(peripheral.getType(name)=='radar');local p=assert(peripheral.wrap(name));return p.getContact(),p.getRange()
 end)
 if not ok or not A.finite(r) or r<2 then return nil,nil,nil,not ok and tostring(c) or 'Invalid range' end
 if c==nil then return r,'NO RETURN',r end
 if type(c)~='table' or not A.finite(c.distance) or c.distance<0 or c.distance>r+.01 or (c.kind~='terrain' and c.kind~='ship') then return nil,nil,r,'Invalid contact' end
 return c.distance,c.kind,r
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
 local out={ready=false,kind='RADAR GEOMETRY INVALID',groups={},obstacles={},hits={},time=s.time,x=s.x,y=s.y,z=s.z,q=s.q}
 local low=R.lowest(s);if not low or s.tilt>8 then return out end;out.lowest=low
 local surface,lower,landable=nil,math.huge,true
 for g in pairs(dirs) do out.groups[g]={count=0,online=0,distance=math.huge} end
 local readings,jobs={},{};out.readings={}
 for n in pairs(R.layout) do local name=n;jobs[#jobs+1]=function() local started=os.clock();local d,k,range,err=read(name);readings[name]={d,k};out.readings[name]={raw=d,kind=k or 'UNKNOWN',range=range,error=err,started=started,finished=os.clock(),mount=R.layout[name],direction=dirs[group(name)]} end end
 if parallel and parallel.waitForAll then parallel.waitForAll(table.unpack(jobs)) else for _,job in ipairs(jobs) do job() end end
 for n,p in pairs(R.layout) do
  local g=group(n);local v=dirs[g];local a=out.groups[g];a.count=a.count+1
  local d,k=table.unpack(readings[n])
  if d then
   a.online=a.online+1
   local x,y,z=p[1]+.5+v[1]*.51,p[2]+.5+v[2]*.51,p[3]+.5+v[3]*.51
   local _,oy=offset(s,x,y,z);local _,dy=A.rot(s.q,v[1],v[2],v[3])
   local gap
   if g=='down' then
    gap=low-oy-dy*d
    out.downReadings=out.downReadings or {};out.downReadings[n]={kind=k,raw=d,clearance=gap}
    if n=='down_0' and k=='terrain' then out.down0Distance=d+.01 end
    if gap<lower then lower=gap;out.limitingRadar=n end
    if k=='terrain' then surface=math.max(surface or -math.huge,s.y-gap) elseif k=='ship' then landable=false end
   else
    local extent=g=='fore' and R.bounds[2][3]-z or g=='aft' and z-R.bounds[1][3] or g=='port' and R.bounds[2][1]-x or g=='starboard' and x-R.bounds[1][1] or R.bounds[2][2]-y
    gap=d-math.max(0,extent)
   end
   if k~='NO RETURN' then local wx,wy,wz=R.worldPoint(s,x+v[1]*d,y+v[2]*d,z+v[3]*d);out.hits[n]={kind=k,x=wx,y=wy,z=wz} end
   out.readings[n].clearance=gap;out.readings[n].hit=out.hits[n]
   a.distance=math.min(a.distance,gap)
  end
 end
 for g,a in pairs(out.groups) do a.ready=a.online==a.count;a.distance=a.distance<math.huge and a.distance or nil;if g~='down' then out.obstacles[g]=a end end
 local down=out.groups.down;out.ready=down.ready and landable;out.range=lower<math.huge and math.max(0,lower) or nil
 if not out.ready then out.kind='DOWN RADAR INCOMPLETE' elseif surface and math.abs(s.y-surface-lower)<.0001 then out.kind='terrain';out.surfaceRefY=surface;out.surfaceWorldY=surface+low;out.clearance=lower;out.measured=lower else out.kind='NO RETURN' end
 return out
end
-- Shared snapshot correction for the planner and fast actuator guard.
-- A partial scan may still provide independent vertical protection, but never
-- authorizes translation or yaw. Local scan time is not a source timestamp.
function R.clearances(s)
 local r=s.radar
 local hullLow,_,radius=R.envelope(s)
 if not hullLow or s.tilt>8 or not r or not r.q or not A.finite(r.time) or s.time<r.time or s.time-r.time>1
  or not A.finite(r.x) or not A.finite(r.y) or not A.finite(r.z) then return {} end
 local speed,vy,yaw=s.speed or 0,s.vyWorld or 0,math.abs(s.yawRate or 0)
 local ax,ay,az=A.rotation(A.mul(s.q,A.conj(r.q)))
 local angular=math.rad(A.norm(ax,ay,az)+.5*(s.rate or yaw))*radius
 local uncertainty=A.norm(s.x-r.x,s.z-r.z)+speed*.5+angular
 local function available(n)
  local a=r.groups and r.groups[n]
  if a and a.ready and A.finite(a.distance) then return a.distance-uncertainty end
 end
 local down,up=available('down'),available('up')
 return {radius=radius,fore=available('fore'),aft=available('aft'),port=available('port'),starboard=available('starboard'),
  down=down and A.finite(r.lowest) and down+math.min(0,s.y+hullLow-r.y-r.lowest)-.5*math.max(0,-vy) or nil,
  up=up and up-math.max(0,s.y-r.y)-.5*math.max(0,vy) or nil,
  ready=r.ready}
end
-- The central radar and the swept hull minimum describe different locations.
-- Keep the conservative hull clearance for protection; never silently use it
-- as evidence that the central underside is at the requested landing height.
function R.centerClearance(s)
 local r=s.radar
 local hit=r and r.hits and r.hits.down_0
 if not r or not r.ready or r.kind~='terrain' or not hit or hit.kind~='terrain' or not A.finite(hit.y)
  or not A.finite(r.time) or s.time<r.time or s.time-r.time>1 then return nil end
 local _,y=R.worldPoint(s,.5,0,.5)
 if A.finite(y) then return y-hit.y end
end
function R.arrivalEvidence(s,requested,tolerance,seaLimited)
 local gaps=R.clearances(s)
 if not gaps.ready then return false,'RADAR' end
 for _,n in ipairs({'down','up','fore','aft','port','starboard'}) do
  if not A.finite(gaps[n]) then return false,'RADAR_'..n:upper() end
 end
 local center=R.centerClearance(s)
 if not A.finite(center) then return false,'CENTER_RADAR' end
 if seaLimited then return center>=requested-tolerance,'CENTER_HEIGHT' end
 if math.abs(center-requested)>tolerance then
  return false,center>requested+tolerance and 'CENTER_TOO_HIGH' or 'CENTER_TOO_LOW'
 end
 return true
end
-- A low-clearance exception only for bounded final-position corrections.
-- The full directional radar and braking checks below remain mandatory.
function R.arrivalPrecision(s,g,gaps)
 if not g.arrivalPrecision or g.travel or g.alignTurn or g.avoidance or g.noTranslate or g.recovery or g.seaRecovery or g.brakeOnly then return false end
 if not A.finite(g.arrivalX) or not A.finite(g.arrivalZ) or not A.finite(g.arrivalHeading) then return false end
 local r=s.radar
 return r and r.kind=='terrain' and gaps.ready and gaps.down and gaps.down>=C.arrivalPrecisionGap
  and A.norm(g.arrivalX-s.x,g.arrivalZ-s.z)<=C.arrivalPrecisionDistance
  and math.abs(A.angle(g.arrivalHeading,s.heading))<=C.arrivalPrecisionHeading
  and s.speed<=C.arrivalAlignSpeed and math.abs(s.vyWorld)<=C.arrivalAlignVertical
  and s.tilt<=C.arrivalTilt and math.abs(s.yawRate)<=C.arrivalYawRate
end
-- A reverse request is not actuator permission. Recheck the latest scan and
-- pose on every fast-loop tick. A single rear beam is not a swept-volume scan.
function R.reverseAllowed(s,g,gaps)
 if not C.fixedRadarLayout or not g.reverseCorrection or g.travel or g.alignTurn or g.brakeOnly
  or g.avoidance or g.noTranslate or g.recovery or g.seaRecovery or g.arrivalAligned
  or not A.finite(g.reverseCruiseY) or not A.finite(g.x) or not A.finite(g.z)
  or not A.finite(g.heading) or not A.finite(s.pressure) or s.pressure<C.pressureMin
  or not P.physics(s) or s.brakeUnavailable then return false end
 local distance=A.norm(g.x-s.x,g.z-s.z)
 local h=math.rad(s.heading);local along=(g.x-s.x)*math.sin(h)+(g.z-s.z)*math.cos(h)
 if distance<=.35 or distance>C.reverseCorrectionDistance or along>=-distance*math.cos(math.rad(C.reverseCorrectionCone))
  or math.abs(s.y-g.reverseCruiseY)>C.reverseCorrectionAltitude
  or math.abs(A.angle(g.heading,s.heading))>3 or math.abs(s.vyWorld)>.25 or s.tilt>=2
  or math.abs(s.yawRate)>.25 or s.speed>C.reverseCorrectionSpeed+.10 then return false end
 if not gaps.ready or not gaps.radius or not gaps.down or gaps.down<C.reverseCorrectionClearance or not gaps.up or gaps.up<6 then return false end
 for _,n in ipairs({'fore','aft','port','starboard'}) do
  if not A.finite(gaps[n]) or gaps[n]<gaps.radius+10 then return false end
 end
 local rear=math.max(0,-((s.vxWorld or 0)*math.sin(h)+(s.vzWorld or 0)*math.cos(h)))
 local stop=rear*C.brakeDelay+rear*rear/(2*P.brake(s))
 return gaps.aft>=gaps.radius+10+distance+stop
end
-- Latest snapshot, no automatic climb around a detected obstacle; preserve route.
function R.protect(s,g)
 if not C.fixedRadarLayout or not g then return g end
 local r=s.radar;local gaps=R.clearances(s)
 local f,p,t,u,low,b=gaps.fore,gaps.port,gaps.starboard,gaps.up,gaps.down,gaps.aft
 local safe={};for k,v in pairs(g) do safe[k]=v end
 local function brake(v,a,delay)return v*delay+v*v/(2*a) end
 local speed=s.speed or 0;local vy=s.vyWorld or 0;local yaw=math.abs(s.yawRate or 0)
 local heading=g.heading or s.heading
 if g.travel and not g.avoidance and not g.brakeOnly and A.norm(g.x-s.x,g.z-s.z)>18 then heading=math.deg(math.atan2(g.x-s.x,g.z-s.z)) end
 local turn=math.abs(A.angle(heading,s.heading))>2 or g.alignTurn or yaw>.5
 local radius=gaps.radius or 80
 local limit=10+brake(speed,P.brake(s),C.brakeDelay)
 local hullLow=R.lowest(s)
 local upLimit=4+brake(math.max(0,vy),C.climbBrake*P.factor(s),1)
 if f then local a=P.brake(s);local margin=C.avoidEnabled and g.travel and radius+25 or 10;safe.speedLimit=math.min(safe.speedLimit or math.huge,C.referenceSpeed*math.sqrt(P.factor(s)),math.max(0,math.sqrt((a*C.brakeDelay)^2+2*a*math.max(0,f-margin))-a*C.brakeDelay)) end
 local rotating=turn and (not p or not t or not f or not b or math.min(p,t,f,b)<radius+5)
 local h=math.rad(s.heading);local vx,vz=s.vxWorld or 0,s.vzWorld or 0
 local lateral=math.cos(h)*vx-math.sin(h)*vz
 local rearward=math.max(0,-(math.sin(h)*vx+math.cos(h)*vz))
 local precision=R.arrivalPrecision(s,g,gaps)
 safe.reverseAuthorized=false
 local reverse=R.reverseAllowed(s,g,gaps)
 if reverse then
  safe.reverseAuthorized=true
  safe.speedLimit=math.min(safe.speedLimit or math.huge,C.reverseCorrectionSpeed)
  safe.precisionDriveLimit=C.reverseCorrectionRPM
 end
 if precision then
  safe.speedLimit=math.min(safe.speedLimit or math.huge,C.arrivalPrecisionSpeed)
  safe.precisionDriveLimit=C.arrivalPrecisionRPM
 end
 local moving=(g.reverseCorrection and not reverse) or s.brakeUnavailable or not P.physics(s) or not f or not p or not t or not low or not u or not b or not gaps.ready or u<upLimit
  or b<4+brake(rearward,P.brake(s),C.brakeDelay)
  or p<4+brake(math.max(0,lateral),P.brake(s),C.brakeDelay) or t<4+brake(math.max(0,-lateral),P.brake(s),C.brakeDelay)
  or f<limit or low<(precision and C.arrivalPrecisionGap or (g.avoidance and C.takeoffClearance or C.minTravelClearance)) or rotating
  or (g.avoidance and g.alignTurn and speed>.2)
  or (g.avoidance and g.travel and math.abs(A.angle(g.heading,s.heading))>5)
 if moving then
  -- A failed precision gate must not cap emergency braking authority.
  safe.precisionDriveLimit=nil;safe.reverseAuthorized=false;safe.reverseCorrection=false
  safe.x,safe.z,safe.heading=s.x,s.z,s.heading;safe.travel=false;safe.fullCruise=false;safe.alignTurn=false;safe.brakeOnly=true;safe.radarHold=true;safe.rotationBlocked=true
  if g.travel or g.alignTurn then
   -- Keep a certified vertical-only reapproach independent of horizontal holds.
   if not g.arrivalRecovery then safe.y=s.y end;safe.descentLimit=0
  end
 end
 if g.arrivalAligned and low and r.surfaceWorldY and hullLow and g.arrivalClearance then safe.y=math.max(safe.y,r.surfaceWorldY-hullLow+g.arrivalClearance) end
 if not P.physics(s) or not low or not r.ready or (g.arrivalAligned and (not r.ready or r.kind~='terrain')) or (not g.arrivalAligned and low< C.minTravelClearance+brake(math.max(0,-vy),C.descentBrake*P.factor(s),1)) then
  safe.y=math.max(s.y,safe.y or s.y);safe.descentLimit=0;safe.arrivalAligned=false;safe.radarDescentBlocked=true
 end
 if not u or u<upLimit then
  safe.y=math.min(s.y,safe.y or s.y);safe.climbLimit=0;safe.radarClimbBlocked=true
 end
 return safe
end
return R
