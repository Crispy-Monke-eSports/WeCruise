-- Bounded local detours using only Domination's existing fixed radar groups.
-- No claimed free volume, no reverse search, no change to the authorized destination.
local A=require('domination_math');local C=require('domination_config')
local P=require('domination_performance');local R=require('domination_radar')
local D={}
local function distance(s,p)return A.norm(p.x-s.x,p.z-s.z) end
local function course(s,p)return math.deg(math.atan2(p.x-s.x,p.z-s.z)) end
local function stopped(s)return s.speed<=.2 and math.abs(s.vyWorld)<=.25 and math.abs(s.yawRate)<=.25 and s.tilt<2 end
local function hold(s,a)
 return {x=s.x,z=s.z,y=math.max(s.y,a and a.y or s.y),heading=s.heading,brakeOnly=true,rotationBlocked=true,climbLimit=.35,descentLimit=0,vlimit=.35,avoidance=true}
end
local function snapshot(s)
 local r=s.radar
 local gaps=R.clearances(s)
 if not gaps.ready or not gaps.radius or not P.physics(s) or s.brakeUnavailable then return end
 for _,n in ipairs({'down','fore','aft','port','starboard','up'}) do
  if not A.finite(gaps[n]) then return end
 end
 local radius=gaps.radius
 gaps.terrain=false;gaps.ship=false
 for n,h in pairs(r.hits or {}) do
  if n:match('^fore_') and h.kind=='terrain' then gaps.terrain=true end
  if h.kind=='ship' and n:match('^(%a+)_')~='down' and A.finite(h.x) and A.finite(h.z) and A.norm(h.x-s.x,h.z-s.z)<radius+160 then gaps.ship=true end
 end
 return gaps
end
local function warning(s,r)
 local v=s.speed
 return r.terrain and r.fore<=r.radius+25+P.stopDistance(v,P.brake(s),C.brakeDelay)
end
local function state(a,name,s)
 a.stage=name;a.since=s.time;a.stable=nil
end
local function fail(m,s,a,reason)
 m.avoid=nil;m.avoidBlocked=true;m.avoidReason=reason
 return hold(s,a)
end
local function attempt(m,s,a)
 if (m.avoidAttempts or 0)>=C.avoidMaxAttempts then return false end
 m.avoidAttempts=(m.avoidAttempts or 0)+1
 state(a,'BRAKE',s);a.waypoint=nil;return true
end
local function turnGoal(s,a)
 local g=hold(s,a);g.heading=a.heading;g.rotationBlocked=false;g.alignTurn=true;return g
end
local function legGoal(s,a)
 local g=hold(s,a);g.x,g.z,g.heading=a.waypoint.x,a.waypoint.z,a.heading
 g.rotationBlocked=false;g.brakeOnly=false;g.travel=true;g.fullCruise=true;g.speedLimit=C.avoidSpeed
 return g
end
local function waypoint(s,h,len)
 local a=math.rad(h);return {x=s.x+math.sin(a)*len,z=s.z+math.cos(a)*len}
end
local function dwell(a,s,ok)
 if not ok then a.stable=nil;return false end
 a.stable=a.stable or s.time;return s.time-a.stable>=C.avoidSettle
end
function D.reset(m,all)
 m.avoid=nil
 if all then m.avoidAttempts=nil;m.avoidBlocked=nil;m.avoidReason=nil end
end
function D.begin(m,s)
 if not C.avoidEnabled or not m.dest or m.testFlight or m.siteSearch or m.localManeuver or m.arrivalReposition or m.avoidBlocked then return false end
 if m.avoid then return true end
 local a={x=s.x,z=s.z,y=s.y,start=s.time,initialDistance=distance(s,m.dest)};m.avoid=a
 if not attempt(m,s,a) then fail(m,s,a,'Detour attempt budget exhausted') end
 m.phase='CRUISE';m.arrivalAligned=false;m.dwell=nil
 m.departCurve=nil;m.departCurveComplete=true;m.approachCurve=nil;m.approachCurvePause=nil;m.approachCurveCommitted=nil;m.approachExecution=nil
 return true
end
function D.step(m,s,normal)
 if not C.avoidEnabled or not m.dest then return end
 if m.avoidBlocked then return hold(s) end
 if m.phase~='CRUISE' and m.phase~='ALT_HOLD' and m.phase~='REALIGN' then D.reset(m);return end
 local a=m.avoid;local r=snapshot(s)
 if not a then
  if not normal or not normal.travel or not r or r.ship or not warning(s,r) or m.liftHold then return end
  if not D.begin(m,s) then return end
  a=m.avoid;if not a then return hold(s) end
 end
 if not r then
  a.unknownSince=a.unknownSince or s.time;a.interrupted=true;a.stable=nil
  local g=hold(s,a);g.maneuverCoast=true;return g
 end
 if a.unknownSince then
  local dt=math.max(0,s.time-a.unknownSince);a.start=a.start+dt;a.since=a.since+dt;a.unknownSince=nil
 end
 if s.time-a.start>C.avoidTimeout or distance(s,a)>C.avoidMaxDistance then return fail(m,s,a,'Detour time/distance limit') end
 if (a.stage=='TURN_OUT' or a.stage=='TURN_BACK') and s.time-a.since>C.avoidTurnTimeout then return fail(m,s,a,'Turn could not be completed safely') end
 if r.ship or m.liftHold or r.down<C.takeoffClearance or r.up<4 then
  a.interrupted=true;a.stable=nil;return hold(s,a)
 end
 if a.interrupted then
  if dwell(a,s,stopped(s)) then a.interrupted=nil;a.stable=nil end
  return hold(s,a)
 end
 if a.stage=='BRAKE' then
  if dwell(a,s,stopped(s)) then
   if not a.side and not r.terrain then D.reset(m,true);return end
   local margin=r.radius+10
   if not a.side then a.side=r.port>=r.starboard and 1 or -1 end
   local found=false
   for _,side in ipairs({a.side,-a.side}) do
    a.heading=course(s,m.dest)+side*90
    local sidegap=side==1 and r.port or r.starboard
    if r.aft>=margin and sidegap>=margin+15 and not R.protect(s,turnGoal(s,a)).radarHold then a.side=side;found=true;break end
   end
   if not found then return fail(m,s,a,'No verified lateral passage') end
   state(a,'TURN_OUT',s)
  end
  return hold(s,a)
 elseif a.stage=='TURN_OUT' or a.stage=='TURN_BACK' then
  local g=turnGoal(s,a)
  local checked=R.protect(s,g)
  if checked.radarHold then a.interrupted=true;a.stable=nil;return hold(s,a) end
  if dwell(a,s,stopped(s) and math.abs(A.angle(a.heading,s.heading))<=2) then
   local len=a.stage=='TURN_OUT' and C.avoidLeg or math.min(C.avoidLeg,distance(s,m.dest))
   if a.stage=='TURN_BACK' and len<=3 then D.reset(m,true);return end
   a.waypoint=waypoint(s,a.heading,len)
   state(a,a.stage=='TURN_OUT' and 'BYPASS' or 'REJOIN',s)
   return hold(s,a)
  end
  return g
 elseif a.stage=='BYPASS' or a.stage=='REJOIN' then
  local h=math.rad(a.heading);local along=(a.waypoint.x-s.x)*math.sin(h)+(a.waypoint.z-s.z)*math.cos(h)
  if warning(s,r) or along<=3 then
   a.nextStage=a.stage=='BYPASS' and 'TURN_BACK' or (warning(s,r) and 'BRAKE' or 'FINISH')
   state(a,'SETTLE',s);return hold(s,a)
  end
  local g=legGoal(s,a)
  if R.protect(s,g).radarHold then a.interrupted=true;a.stable=nil;return hold(s,a) end
  return g
 elseif a.stage=='SETTLE' then
  if dwell(a,s,stopped(s)) then
   if a.nextStage=='TURN_BACK' then a.heading=course(s,m.dest);state(a,'TURN_BACK',s)
   elseif a.nextStage=='FINISH' and (distance(s,m.dest)<=5 or a.initialDistance-distance(s,m.dest)>=C.avoidProgress) then
    D.reset(m,true);return
   else
    if not attempt(m,s,a) then return fail(m,s,a,'Detour attempt budget exhausted') end
   end
  end
  return hold(s,a)
 end
 return fail(m,s,a,'Invalid avoidance state')
end
return D
