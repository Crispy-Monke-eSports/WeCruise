-- Arrival assessment for LZ01. Central radar defines the order; all other
-- observations constrain feasibility. A SAFE result covers observed rays and
-- the configured conservative envelope, not unobserved volume.
local C=require('domination_config');local A=require('domination_math')
local G=require('domination_geometry');local E=require('domination_environment')
local P=require('domination_performance')
local L={}
local function floor(s)
 local low=G.lowest(s)
 return C.seaLevelY+C.seaClearance+(low and math.max(0,-low) or C.seaHullOffset)
end
local function fresh(s,now)
 local r=s.radar
 return r and A.finite(r.time) and s.time>=r.time and now>=r.time and now-r.time<=1
end
function L.requestedHeight(s,clearance,now)
 if not A.finite(clearance) or not fresh(s,now or s.time) then return nil end
 local hit=s.radar.hits and s.radar.hits.down_0
 local _,reference=G.centerReference(s)
 if not hit or hit.kind~='terrain' or not A.finite(hit.y) or not A.finite(reference) then return nil end
 local offset=reference-s.y
 return hit.y+clearance-offset,reference-hit.y,offset,hit.y
end
function L.assess(s,target,heading,now)
 now=now or s.time
 local result={assessmentStatus='UNKNOWN',reason='RADAR_UNKNOWN',limitingSensors={},unknownSensors={},
  coverage='OBSERVED_RAYS_ONLY',observedAt=now,radarTime=s.radar and s.radar.time,
  requestedClearance=target.clearance,minimumHullClearance=C.arrivalHullClearance}
 local wanted,central,offset,ground=L.requestedHeight(s,target.clearance,now)
 result.requestedArrivalY=wanted;result.centerClearance=central;result.centerReferenceOffsetY=offset;result.centerGroundY=ground
 local low=G.lowest(s)
 if not low or not fresh(s,now) then result.reason='GEOMETRY_OR_RADAR_STALE';return result end
 if A.norm(target.x-s.x,target.z-s.z)>1 or math.abs(A.angle(heading,s.heading))>C.arrivalHeadingTolerance
  or math.abs(s.yawRate)>C.arrivalYawRate or s.speed>C.arrivalAlignSpeed or s.tilt>2 then
  result.reason='POSITION_OR_HEADING_UNSETTLED';return result
 end
 local radar=s.radar;local gaps=E.clearances(s)
 -- The source pose of the rays, not merely the latest pose, must also
 -- correspond to the final approach. A scan from before a turn cannot
 -- establish a collision at the destination heading.
 if not A.finite(radar.x) or not A.finite(radar.z) or not radar.q then
  result.reason='RADAR_SOURCE_POSE_UNKNOWN';return result
 end
 local _,_,sourceHeading=A.orientation(radar.q)
 result.sourceHeading=sourceHeading;result.sourceDistance=A.norm(target.x-radar.x,target.z-radar.z)
 if result.sourceDistance>1 or math.abs(A.angle(heading,sourceHeading))>C.arrivalHeadingTolerance then
  result.reason='RADAR_SOURCE_POSE_UNSETTLED';return result
 end
 local minimum=floor(s);local complete=true;local obstruction=false;local terrainConflict=false
 local limits={}
 local function limit(n)limits[n]=true end
 local function unknown(n)complete=false;result.unknownSensors[#result.unknownSensors+1]=n end
 for n in pairs(G.layout)do
  local row=radar.readings and radar.readings[n];local hit=radar.hits and radar.hits[n]
  local dir=G.group(n)
  if not row or not A.finite(row.raw) or (row.kind~='terrain' and row.kind~='ship' and row.kind~='NO RETURN') then unknown(n)
  elseif dir=='down' then
   if row.kind=='ship' then obstruction=true;limit(n);complete=false
   elseif row.kind~='terrain' or not hit or not A.finite(hit.y) then unknown(n)
   else
    local required=hit.y-low+C.arrivalHullClearance
    minimum=math.max(minimum,required)
    if wanted and required>wanted+1e-6 then limit(n) end
    -- Decide collision at the intended level hull, not the transient tilted envelope.
    -- The observed upper terrain bound still constrains the commanded height.
    if ground and target.clearance+G.bounds[1][2]+ground-hit.y < -C.arrivalTerrainTolerance then
     terrainConflict=true;limit(n)
    end
   end
  else
   if not A.finite(gaps[dir]) then unknown(n)
   elseif A.finite(row.clearance) and row.clearance<C.arrivalHullClearance then
    obstruction=true;limit(n);complete=false
   end
  end
 end
 if not radar.ready then complete=false end
 if not P.physics(s,math.max(now,s.observedAt or now)) then complete=false;result.physicsUnavailable=true end
 result.knownLowerBoundY=minimum
 if complete then result.minimumSafeY=minimum end
 if wanted and wanted<floor(s)-1e-6 then limit('SEA_LEVEL');result.assessmentStatus='UNREACHABLE';result.reason='SEA_LEVEL_LIMIT'
 elseif wanted and (wanted>C.guardY or wanted<C.minY) then limit('ALTITUDE_LIMIT');result.assessmentStatus='UNREACHABLE';result.reason='ALTITUDE_LIMIT'
 elseif not wanted then result.reason='CENTER_RADAR_UNKNOWN'
 elseif obstruction then result.reason='OBSTACLE_CLEARANCE'
 elseif not complete then result.reason=result.physicsUnavailable and 'PHYSICS_UNAVAILABLE' or 'RADAR_INCOMPLETE'
 elseif terrainConflict and s.tilt>C.arrivalTilt then result.reason='TERRAIN_ASSESSMENT_UNSETTLED'
 elseif terrainConflict then result.assessmentStatus='BLOCKED';result.reason='HULL_OR_OBSTACLE_CLEARANCE';result.requiresCaptain=true
 elseif minimum>C.guardY then result.assessmentStatus='UNREACHABLE';result.reason='ALTITUDE_LIMIT'
 else
  result.assessmentStatus='SAFE';result.approvedArrivalY=math.max(wanted,minimum)
  result.marginAdjustment=result.approvedArrivalY-wanted
  result.effectiveCenterClearance=target.clearance+result.marginAdjustment
  result.reason=result.marginAdjustment>1e-6 and 'HULL_MARGIN_ADJUSTED' or 'OBSERVED_CLEARANCE_OK'
 end
 for n in pairs(limits)do result.limitingSensors[#result.limitingSensors+1]=n end
 table.sort(result.limitingSensors);table.sort(result.unknownSensors)
 return result
end
return L
