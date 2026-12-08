-- Bounded, deterministic alternative-site search. Pure except injected clock.
-- The original clearance/heading stay fixed. No terrain map is fabricated.
local A=require('domination_math');local C=require('domination_config')
local L=require('domination_arrival');local R=require('domination_radar')
local V=require('domination_vertical');local P=require('domination_performance')
local S={}
local offsets={{0,1},{1,0},{-1,0},{0,-1},{1,1},{-1,1},{1,-1},{-1,-1}}
local function finite(v)return A.finite(v) end
function S.clock() return os.epoch and os.epoch('utc')/1000 or nil end
function S.limits()return {radius=C.searchRadius,spacing=C.searchSpacing,attempts=C.searchAttempts,seconds=C.searchSeconds,candidateSeconds=C.searchCandidateSeconds,speed=C.searchSpeed} end
function S.candidate(q,i)
 local v=offsets[i];if not v then return nil end
 local h=math.rad(q.heading);local x,z=v[1]*q.spacing,v[2]*q.spacing
 return {x=q.origin.x+x*math.cos(h)+z*math.sin(h),z=q.origin.z-x*math.sin(h)+z*math.cos(h),heading=q.heading,clearance=q.clearance,label=q.origin.label}
end
function S.new(m,utc)
 if not finite(utc) then return nil,'UTC clock unavailable' end
 local origin=m.originalTarget or m.dest
 local q=S.limits();q.origin={x=origin.x,z=origin.z,label=origin.label};q.heading=m.arrivalHeading;q.clearance=m.dest.clearance
 q.authorizedAt=utc;q.deadline=utc+q.seconds;q.index=0;q.stage='NEXT';q.results={}
 return q
end
function S.valid(q,m)
 if type(q)~='table' or type(q.origin)~='table' or type(q.results)~='table' or not m.dest or not m.originalTarget then return false end
 if q.origin.x~=m.originalTarget.x or q.origin.z~=m.originalTarget.z or q.heading~=m.arrivalHeading or q.clearance~=m.dest.clearance then return false end
 if not finite(q.radius) or q.radius<=0 or q.radius>C.searchRadius or q.spacing~=C.searchSpacing or q.attempts~=C.searchAttempts or q.seconds~=C.searchSeconds or q.candidateSeconds~=C.searchCandidateSeconds or q.speed~=C.searchSpeed then return false end
 if not finite(q.authorizedAt) or not finite(q.deadline) or q.deadline~=q.authorizedAt+q.seconds or not finite(q.index) or q.index%1~=0 or q.index<0 or q.index>q.attempts or #q.results>q.attempts then return false end
 if q.stage~='NEXT' and q.stage~='CLIMB' and q.stage~='MOVE' and q.stage~='ASSESS' and q.stage~='SELECTED' and q.stage~='EXHAUSTED' and q.stage~='COMPLETE' then return false end
 if q.index>0 and q.stage~='NEXT' and (not finite(q.candidateDeadline) or q.candidateDeadline>q.deadline or q.candidateDeadline<q.authorizedAt) then return false end
 if q.index>0 and q.stage~='NEXT' and q.stage~='EXHAUSTED' then
  local t=S.candidate(q,q.index)
  if not t or A.norm(t.x-q.origin.x,t.z-q.origin.z)>q.radius or t.x~=m.dest.x or t.z~=m.dest.z then return false end
 end
 if q.y~=nil and (not finite(q.y) or q.y<C.minY or q.y>C.guardY) then return false end
 if (q.stage=='MOVE' or q.stage=='ASSESS' or q.stage=='SELECTED') and not finite(q.y) then return false end
 if q.stage=='COMPLETE' and m.phase~='ARRIVED' and not m.returning then return false end
 for i,v in ipairs(q.results) do if type(v)~='table' or v.index~=i or type(v.reason)~='string' or #v.reason>100 then return false end end
 return true
end
local function hold(s)
 return {x=s.x,z=s.z,y=math.max(s.y,V.floorY(s)),heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
end
local function result(q,reason,assessment)
 local t=S.candidate(q,q.index)
 if t then q.results[q.index]={index=q.index,x=t.x,z=t.z,reason=reason,assessment=assessment and assessment.assessmentStatus,requestedArrivalY=assessment and assessment.requestedArrivalY,minimumSafeY=assessment and assessment.minimumSafeY} end
end
function S.reject(m,reason,a)
 local q=m.siteSearch;result(q,reason,a);q.stage='NEXT';q.y=nil;m.arrivalRecoveryY=nil;m.arrivalReposition=nil;m.arrivalRepositionY=nil;m.waitHoldY=nil
 m.phase='SEARCH_SITE';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil;m.arrivalCorrectionY=nil;m.arrivalAssessment=a
end
local function exhausted(m,why,s)
 local q=m.siteSearch;q.stage='EXHAUSTED';q.reason=why
 m.phase='SEARCH_SITE';m.arrivalAligned=false;m.arrivalDecisionId=nil;m.message='Alternative search ended - holding safely';m.arrivalBlocker=why
 return hold(s)
end
function S.step(m,s,utc,gas,diag)
 local q=m.siteSearch
 if not q then return nil end
 if q.stage=='COMPLETE' then return nil end
 if q.stage=='EXHAUSTED' then
  -- Only sustained actual terrain penetration permits another decision.
  local a=L.assess(s,m.dest,q.heading,s.time);m.arrivalAssessment=a
  if a.requiresCaptain and finite(a.radarTime) then
   if not m.arrivalConflictRadarTime or a.radarTime-m.arrivalConflictRadarTime>1.01 or a.radarTime<m.arrivalConflictRadarTime then m.arrivalConflictSince=a.radarTime end
   m.arrivalConflictSince=m.arrivalConflictSince or a.radarTime;m.arrivalConflictRadarTime=a.radarTime
   if a.radarTime-m.arrivalConflictSince>=C.arrivalConflictDwell and not m.arrivalDecisionId then
    m.arrivalDecisionSerial=(m.arrivalDecisionSerial or 0)+1;m.arrivalDecisionId=m.flightId..':'..m.arrivalDecisionSerial
    m.phase='WAIT_CAPTAIN_DECISION';m.message='Search exhausted - confirmed terrain conflict'
   end
  else m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil;m.arrivalDecisionId=nil;m.phase='SEARCH_SITE' end
  return hold(s)
 end
 if not finite(utc) or utc<q.authorizedAt or utc>=q.deadline then return exhausted(m,'SEARCH_TIME_EXHAUSTED',s) end
 if A.norm(s.x-q.origin.x,s.z-q.origin.z)>q.radius then return exhausted(m,'SEARCH_RADIUS_EXCEEDED',s) end
 if q.stage=='SELECTED' then
  local a=L.assess(s,m.dest,q.heading,s.time)
  if a.assessmentStatus=='BLOCKED' or a.assessmentStatus=='UNREACHABLE' or (a.assessmentStatus=='UNKNOWN' and a.reason=='OBSTACLE_CLEARANCE') then
   S.reject(m,a.reason,a);return hold(s)
  end
  -- Transient unknown data inhibits descent in ordinary arrival logic,
  -- but does not consume an otherwise valid selected candidate.
  return nil
 end
 if q.stage=='NEXT' then
  if q.index>=q.attempts then return exhausted(m,'SEARCH_ATTEMPTS_EXHAUSTED',s) end
  q.index=q.index+1;q.candidateDeadline=math.min(q.deadline,utc+q.candidateSeconds);local t=S.candidate(q,q.index)
  if not t or A.norm(t.x-q.origin.x,t.z-q.origin.z)>q.radius or math.abs(t.x)>29999984 or math.abs(t.z)>29999984 then
   result(q,'OUTSIDE_AUTHORIZED_AREA');return hold(s)
  end
  q.stage='CLIMB';q.y=nil;m.dest=t
  m.arrivalAssessment=nil;m.arrivalDecisionId=nil;m.waitHoldY=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil
  return hold(s)
 end
 if utc>=q.candidateDeadline then S.reject(m,'CANDIDATE_TIMEOUT');return hold(s) end
 local gaps=R.clearances(s);local radar=s.radar
 local ready=gaps.ready and radar and radar.kind=='terrain' and finite(radar.surfaceRefY) and P.physics(s) and not s.brakeUnavailable
 for _,n in ipairs({'down','up','fore','aft','port','starboard'}) do if not finite(gaps[n]) then ready=false end end
 if not ready then m.arrivalBlocker='SEARCH_RADAR_OR_PHYSICS';return hold(s) end
 local dist=A.norm(m.dest.x-s.x,m.dest.z-s.z)
 local y=math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1,V.floorY(s))
 if q.stage=='CLIMB' then
  q.y=q.y or y
  -- A settled climb overshoot must not deadlock a no-descent search phase.
  if s.y>q.y+.5 and math.abs(s.vyWorld)<=C.arrivalAlignVertical and gaps.down>=C.takeoffClearance then q.y=s.y end
  if q.y>C.guardY or gaps.up<5+math.max(0,q.y-s.y) then S.reject(m,'NO_CLIMB_CLEARANCE');return hold(s) end
  if gaps.down>=C.takeoffClearance and math.abs(s.y-q.y)<=.5 and math.abs(s.vyWorld)<=C.arrivalAlignVertical and s.speed<=C.arrivalAlignSpeed and math.abs(A.angle(q.heading,s.heading))<=C.arrivalHeadingTolerance then
   q.stage='MOVE';return hold(s)
  end
  local g=hold(s);g.y=math.max(q.y,s.y);g.arrivalRecovery=true;g.climbLimit=.35;g.searchOrigin=q.origin;g.searchRadius=q.radius
  return g
 end
 if q.stage=='MOVE' then
  -- Search is not ordinary full cruise, but still requires live gas and
  -- adequate attitude/collective reserve before translation.
  local observed=s.observedAt or s.time
  if not gas or not gas.ready or (gas.time and (observed<gas.time or observed-gas.time>4)) or not diag or not finite(diag.collective) or diag.saturated or diag.collective>=C.liftReserveCollective or math.abs(s.vyWorld)>.25 or s.tilt>=2 or not finite(s.pressure) or s.pressure<C.pressureMin then
   m.arrivalBlocker='SEARCH_LIFT_RESERVE';return hold(s)
  end
  if dist<=.35 and s.speed<=.10 then q.stage='ASSESS';return hold(s) end
  if gaps.down<C.takeoffClearance then q.stage='CLIMB';q.y=nil;return hold(s) end
  -- Preserve the final heading; move slowly in the measured corridor.
  if math.abs(A.angle(q.heading,s.heading))>C.arrivalHeadingTolerance then return hold(s) end
  local g={x=m.dest.x,z=m.dest.z,y=math.max(q.y,s.y),heading=q.heading,searchMovement=true,searchOrigin=q.origin,searchRadius=q.radius,
   speedLimit=q.speed,precisionDriveLimit=C.searchRPM,climbLimit=.35,descentLimit=0,vlimit=.35}
  return g
 end
 if q.stage=='ASSESS' then
  local a=L.assess(s,m.dest,q.heading,s.time);m.arrivalAssessment=a
  if a.assessmentStatus=='SAFE' then
   result(q,'SELECTED',a);q.stage='SELECTED';m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil
   return hold(s)
  elseif a.assessmentStatus=='BLOCKED' or a.assessmentStatus=='UNREACHABLE' or a.reason=='OBSTACLE_CLEARANCE' then
   S.reject(m,a.reason,a)
  end
  return hold(s)
 end
 return exhausted(m,'INVALID_SEARCH_STATE',s)
end
return S
