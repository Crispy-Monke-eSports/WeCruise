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
 local t=r and (r.downSource and r.downSource.time or r.time)
 return r and A.finite(t) and s.time>=t and now>=t and now-t<=1 and A.finite(r.time) and now>=r.time and now-r.time<=1
end
function L.requestedHeight(s,clearance,now)
 if not A.finite(clearance) or not fresh(s,now or s.time) then return nil end
 local hit=s.radar.hits and s.radar.hits.down_0
 local _,reference=G.centerReference(s)
 if not hit or hit.kind~='terrain' or not A.finite(hit.y) or not A.finite(reference) then return nil end
 local offset=reference-s.y
 local surface=math.max(hit.y,C.seaLevelY)
 return surface+clearance-offset,reference-surface,offset,hit.y,surface
end
function L.assess(s,target,heading,now)
 now=now or s.time
 local result={assessmentStatus='UNKNOWN',reason='RADAR_UNKNOWN',limitingSensors={},unknownSensors={},
  coverage='OBSERVED_RAYS_LOCAL_PROFILE',hullProfileId=G.profileId,rotorProfileId=G.rotorProfileId,localTerrain={},profileFallbackSensors={},observedAt=now,radarTime=s.radar and (s.radar.downSource and s.radar.downSource.time or s.radar.time),
  requestedClearance=target.clearance,minimumHullClearance=C.arrivalHullClearance}
 local wanted,central,offset,ground,surface=L.requestedHeight(s,target.clearance,now)
 result.requestedArrivalY=wanted;result.centerClearance=central;result.centerReferenceOffsetY=offset;result.centerGroundY=ground;result.hoverReferenceY=surface;result.hoverReference=ground and (ground<C.seaLevelY and 'SEA_LEVEL' or 'TERRAIN') or nil
 result.rawCenterTerrainClearance=ground and central+surface-ground or nil
 local low,_,radius=G.envelope(s)
 if not low or not fresh(s,now) then result.reason='GEOMETRY_OR_RADAR_STALE';return result end
 if A.norm(target.x-s.x,target.z-s.z)>1 or math.abs(A.angle(heading,s.heading))>C.arrivalHeadingTolerance
  or math.max(math.abs(s.yawRate),s.motionBounds and s.motionBounds.yaw or 0)>C.arrivalYawRate
  or math.max(s.speed,s.motionBounds and s.motionBounds.speed or 0)>C.arrivalAlignSpeed or s.tilt>2 then
  result.reason='POSITION_OR_HEADING_UNSETTLED';return result
 end
 local radar=s.radar;local gaps=E.clearances(s)
 -- The source pose of the rays, not merely the latest pose, must also
 -- correspond to the final approach. A scan from before a turn cannot
 -- establish a collision at the destination heading.
 if not A.finite(radar.x) or not A.finite(radar.z) or not radar.q then
  result.reason='RADAR_SOURCE_POSE_UNKNOWN';return result
 end
 local down=radar.downSource or radar
 if not A.finite(down.x) or not A.finite(down.z) or not down.q then result.reason='RADAR_SOURCE_POSE_UNKNOWN';return result end
 local _,_,downHeading=A.orientation(down.q)
 if A.norm(target.x-down.x,target.z-down.z)>1 or math.abs(A.angle(heading,downHeading))>C.arrivalHeadingTolerance then result.reason='RADAR_SOURCE_POSE_UNSETTLED';return result end
 local _,_,sourceHeading=A.orientation(radar.q)
 result.sourceHeading=sourceHeading;result.sourceDistance=A.norm(target.x-radar.x,target.z-radar.z)
 if result.sourceDistance>1 or math.abs(A.angle(heading,sourceHeading))>C.arrivalHeadingTolerance then
  result.reason='RADAR_SOURCE_POSE_UNSETTLED';return result
 end
 local seaFloor=floor(s);local minimum=seaFloor;local complete=true;local obstruction=false;local terrainConflict=false
 result.seaLimited=wanted~=nil and wanted<seaFloor;result.seaFloorY=seaFloor
 local tiltLoss=G.terrainTiltLoss(s,radius);local observedGap=math.huge
 local levelWanted=surface and math.max(surface+target.clearance+s.pivot[2]-G.origin[2],C.seaLevelY+C.seaClearance+math.max(0,s.pivot[2]-G.origin[2]-G.bounds[1][2]))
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
    local final=G.terrainLocal(s,hit,target.x,target.z,heading)
    local current=G.terrainLocal(s,hit,s.x,s.z,s.heading)
    if not final or not current then unknown(n)
    else
     local localLow=math.min(final.sweepOffset,current.sweepOffset)-tiltLoss
     local required=hit.y-localLow+C.arrivalHullClearance
     minimum=math.max(minimum,required);observedGap=math.min(observedGap,s.y+localLow-hit.y)
     result.localTerrain[n]={final=final,current=current,requiredY=required,observedClearance=s.y+localLow-hit.y}
     if final.fallback or current.fallback then result.profileFallbackSensors[#result.profileFallbackSensors+1]=n end
     if wanted and required>wanted+1e-6 then limit(n) end
     -- Exact static column only for collision evidence. Uncertainty and
     -- measured rotor sweep constrain the approved height independently.
     if levelWanted and final.exactStaticOffset and levelWanted+final.exactStaticOffset-hit.y < -C.arrivalTerrainTolerance then
      terrainConflict=true;limit(n)
     end
    end
   end
  else
   if not A.finite(gaps[dir]) then unknown(n)
   elseif gaps[dir]<C.arrivalHullClearance then
    obstruction=true;limit(n);complete=false
   end
  end
 end
 if not radar.ready then complete=false end
 if not P.physics(s,math.max(now,s.observedAt or now)) then complete=false;result.physicsUnavailable=true end
 result.knownLowerBoundY=minimum
 if observedGap<math.huge then result.observedHullClearance=observedGap end
 table.sort(result.profileFallbackSensors)
 if complete then result.minimumSafeY=minimum end
 if result.seaLimited then limit('SEA_LEVEL') end
 if wanted and wanted>C.guardY then limit('ALTITUDE_LIMIT');result.assessmentStatus='UNREACHABLE';result.reason='ALTITUDE_LIMIT'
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
  result.reason=result.seaLimited and 'SEA_LEVEL_ADJUSTED' or result.marginAdjustment>1e-6 and 'HULL_MARGIN_ADJUSTED' or result.hoverReference=='SEA_LEVEL' and 'SEA_SURFACE_CLEARANCE_OK' or 'OBSERVED_CLEARANCE_OK'
 end
 for n in pairs(limits)do result.limitingSensors[#result.limitingSensors+1]=n end
 table.sort(result.limitingSensors);table.sort(result.unknownSensors)
 return result
end
return L
