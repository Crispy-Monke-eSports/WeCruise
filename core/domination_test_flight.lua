-- Explicitly authorized experimental mission. Only navigation goals;
-- all actuator leases, hardware limits and collision guards remain active.
local A=require('domination_math');local C=require('domination_config')
local R=require('domination_radar');local P=require('domination_performance');local V=require('domination_vertical')
local T={version=1,radius=1200,seconds=2400}
local stages={CLIMB=true,TURN=true,ACCEL=true,BRAKE=true,SETTLE=true,UP=true,DOWN=true,RETURN=true}
local targets={2,4,math.huge,math.huge}
function T.base() return {x=433,z=63,clearance=1,heading=0,label='Testflygning / bas'} end
local function range(s) return A.norm(s.x-433,s.z-63) end
function T.eligible(s)
 local hover=R.hoverClearance(s)
 return C.fixedRadarLayout and range(s)<=1 and A.finite(hover) and math.abs(hover-1)<=.35 and s.speed<=.15 and math.abs(s.vyWorld)<=.15 and s.tilt<1 and math.abs(s.yawRate)<=.25 and R.clearances(s).ready and P.physics(s) and not s.brakeUnavailable
end
function T.new(s)
 return {version=T.version,stage='CLIMB',index=1,heading=s.heading%360,started=s.time,stageSince=s.time,results={},peak=0,y=C.cruiseY}
end
function T.valid(q)
 if type(q)~='table' or q.version~=1 or not stages[q.stage] or not A.finite(q.index) or q.index%1~=0 or q.index<1 or q.index>4 or not A.finite(q.heading) or q.heading<0 or q.heading>=360 or not A.finite(q.y) or q.y<C.minY or q.y>C.guardY or not A.finite(q.started) or not A.finite(q.stageSince) or not A.finite(q.peak) or q.peak<0 or type(q.results)~='table' or #q.results>4 then return false end
 for i,r in ipairs(q.results) do if type(r)~='table' or r.index~=i or not A.finite(r.peak) or r.peak<0 or not A.finite(r.seconds) or r.seconds<0 or not A.finite(r.distance) or r.distance<0 or not A.finite(r.startSpeed) or r.startSpeed<0 then return false end end
 return true
end
local function stage(q,s,name)
 q.stage=name;q.stageSince=s.time;q.dwell=nil
end
function T.returnHome(m,s,reason)
 local q=m.testFlight
 if not q or q.stage=='RETURN' then return end
 stage(q,s,'RETURN');q.reason=reason
 m.effectiveCruiseY=C.cruiseY;m.localManeuver=nil;m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading}
 m.departY=math.min(C.guardY,math.max(s.y,C.cruiseY));m.departSettled=nil;m.departRadarHold=nil
 m.phase='DEPART';m.alignSince=nil;m.aligned=false;m.arrivalAligned=false;m.reserveSince=nil;m.reserveReady=nil
 m.message='Test complete/interrupted - returning to base'
end
local function stopped(s) return s.speed<=.15 and math.abs(s.vyWorld)<=.15 and math.abs(s.yawRate)<=.25 and s.tilt<1 end
local function goal(s,q)
 return {x=s.x,z=s.z,y=q.y,heading=q.heading,testStage=q.stage,testIndex=q.index,
  testOrigin={x=433,z=63},testRadius=T.radius,brakeOnly=true,descentLimit=0,climbLimit=0}
end
local function room(s,gaps)
 for _,n in ipairs({'fore','aft','port','starboard'}) do if not A.finite(gaps[n]) or gaps[n]<(gaps.radius or 80)+25 then return false end end
 return gaps.ready and gaps.down and gaps.down>=20 and gaps.up and gaps.up>=20
end
function T.step(m,s,gas,diag)
 local q=m.testFlight;if not q or q.stage=='RETURN' then return nil end
 local gaps=R.clearances(s)
 local good=P.physics(s) and not s.brakeUnavailable and gas and gas.ready and diag and not diag.saturated and A.finite(s.pressure) and s.pressure>=C.pressureMin
 if s.time<q.started or s.time-q.started>T.seconds or range(s)>T.radius or s.tilt>=C.hardTilt or (diag and diag.severe) then T.returnHome(m,s,'TEST_LIMIT');return nil end
 local g=goal(s,q)
 if not good or not gaps.ready then
  T.returnHome(m,s,'TELEMETRY_OR_RESERVE');return nil
 end
 if q.stage~='CLIMB' and not room(s,gaps) then T.returnHome(m,s,'CORRIDOR');return nil end
 if s.time-q.stageSince>(q.stage=='CLIMB' and 360 or 150) then T.returnHome(m,s,'STAGE_TIMEOUT');return nil end
 if q.stage=='CLIMB' then
  m.phase='DEPART';g.heading=m.depart.heading;g.x=m.depart.x;g.z=m.depart.z;g.brakeOnly=false
  g.climbLimit,g.descentLimit=V.limits(s,q.y,false)
  if math.abs(s.y-q.y)<=.75 and stopped(s) and m.reserveReady then stage(q,s,'TURN') end
 elseif q.stage=='TURN' then
  m.phase='REALIGN';g.alignTurn=true;g.testTurn=true
  if stopped(s) and math.abs(A.angle(q.heading,s.heading))<=1 then stage(q,s,'ACCEL');q.peak=0 end
 elseif q.stage=='ACCEL' then
  m.phase='CRUISE'
  local h=math.rad(q.heading);local along=s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)
  local a=P.brake(s);local stop=s.speed*C.brakeDelay+s.speed*s.speed/(2*a)
  local remaining=T.radius-range(s)
  q.peak=math.max(q.peak,s.speed)
  local limit=math.max(0,math.sqrt((a*C.brakeDelay)^2+2*a*math.max(0,gaps.fore-30))-a*C.brakeDelay)
  local cap=math.min(targets[q.index],limit)
  if along<-.2 or math.abs(A.angle(q.heading,s.heading))>5 or math.abs(s.y-q.y)>2 or (diag and diag.warning) then T.returnHome(m,s,'ACCEL_STABILITY');return nil end
  if cap<1 or remaining<=stop+80 then T.returnHome(m,s,'TEST_ROOM');return nil end
  if s.speed>=cap-.15 or (s.time-q.stageSince>=65 and s.speed>=1) then
   stage(q,s,'BRAKE');q.brakeX=s.x;q.brakeZ=s.z;q.brakeSpeed=s.speed
   g.testStage='BRAKE';g.emergencyBrake=true;g.brakeOnly=true
  else
   g.x=s.x+math.sin(h)*math.min(remaining-30,600);g.z=s.z+math.cos(h)*math.min(remaining-30,600)
   g.brakeOnly=false;g.travel=true;g.fullCruise=true;g.speedLimit=cap
  end
 elseif q.stage=='BRAKE' then
  m.phase='ALT_HOLD';g.emergencyBrake=true
  if s.speed<=.15 then
   q.results[#q.results+1]={index=q.index,peak=q.peak,startSpeed=q.brakeSpeed or q.peak,seconds=s.time-q.stageSince,distance=A.norm(s.x-(q.brakeX or s.x),s.z-(q.brakeZ or s.z))}
   stage(q,s,'SETTLE')
  end
 elseif q.stage=='SETTLE' then
  m.phase='ALT_HOLD'
  if stopped(s) then q.dwell=q.dwell or s.time else q.dwell=nil end
  if q.dwell and s.time-q.dwell>=3 then
   if q.index<4 then q.index=q.index+1;q.heading=(q.heading+180)%360;stage(q,s,'TURN')
   else q.y=math.min(C.guardY-15,C.cruiseY+25);stage(q,s,'UP') end
  end
 elseif q.stage=='UP' or q.stage=='DOWN' then
  m.phase='ALT_HOLD';g.brakeOnly=false;g.x=q.verticalX or s.x;g.z=q.verticalZ or s.z
  q.verticalX,q.verticalZ=g.x,g.z
  g.climbLimit,g.descentLimit=V.limits(s,q.y,false)
  -- Experimental vertical target remains inside the observed corridor.
  if gaps.up<math.max(0,q.y-s.y)+10 or gaps.down<math.max(0,s.y-q.y)+15 then T.returnHome(m,s,'VERTICAL_ROOM');return nil end
  if math.abs(s.y-q.y)<=.5 and stopped(s) then
   if q.stage=='UP' then q.y=C.cruiseY-15;stage(q,s,'DOWN') else T.returnHome(m,s,'COMPLETE');return nil end
  end
 end
 m.message='TEST '..q.stage..' '..q.index..'/4'
 return g
end
return T
