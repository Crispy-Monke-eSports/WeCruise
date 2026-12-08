-- State Estimator: independent acquisition stamps and atomic composite views.
-- Native position is borrowed read-only for the existing pressure driver.
local C=require('domination_config')
local A=require('domination_math')
local R=require('domination_radar')
local State=require('domination_state')
local E={};E.__index=E
local function shallow(t) local o={};for k,v in pairs(t or {})do o[k]=v end;return o end
function E.new()
 return setmetatable({revision=0,poseRevision=0,radarRevision=0,performanceRevision=0},E)
end
function E:publishPose(raw,started,finished)
 assert(type(raw)=='table' and A.finite(raw.time) and A.finite(started) and A.finite(finished)
  and started<=raw.time and raw.time<=finished,'Invalid pose timestamps')
 local p={}
 for k,v in pairs(raw)do
  if k=='nativePosition' then p[k]=v else p[k]=State.copy(v) end
 end
 self.poseRevision=self.poseRevision+1;self.revision=self.revision+1
 p.poseRevision=self.poseRevision;p.measurementStarted=started;p.measurementFinished=finished
 p.poseValid=true;self.pose=p
 return self:view()
end
function E:invalidatePose(reason,now)
 self.revision=self.revision+1
 if self.pose then
  local p=shallow(self.pose);p.poseValid=false;p.poseError=reason;p.invalidatedAt=now;self.pose=p
 end
 return self:view()
end
-- A new peripheral call timestamp does not prove that the simulator produced
-- a new contact. In the actual flight all six terrain distances were exactly
-- repeated despite a .271-block vertical displacement. Re-projecting them
-- with the newer pose manufactured a moving ground surface.
local function repeatedTerrain(previous,scan,reference,generation)
 if not C.fixedRadarLayout or not previous or previous.generation~=generation
  or not previous.ready or not scan.ready or previous.kind~='terrain' or scan.kind~='terrain'
  or not A.finite(previous.y) or not A.finite(reference.y)
  or not A.finite(previous.x) or not A.finite(reference.x)
  or not A.finite(previous.z) or not A.finite(reference.z) then return false end
 if math.abs(reference.y-previous.y)<C.radarRepeatVertical
  or A.norm(reference.x-previous.x,reference.z-previous.z)>C.radarRepeatHorizontal then return false end
 local count=0
 for n in pairs(R.layout) do
  if n:match('^down_') then
   local a=previous.readings and previous.readings[n];local b=scan.readings and scan.readings[n]
   if not a or not b or a.kind~='terrain' or b.kind~='terrain' or not A.finite(a.raw) or a.raw~=b.raw then return false end
   count=count+1
  end
 end
 return count==6
end
function E:publishRadar(scan,reference,generation,currentGeneration,started,finished)
 if generation~=currentGeneration then return false,'GENERATION_CHANGED' end
 assert(reference and A.finite(reference.time) and A.finite(started) and A.finite(finished) and finished>=started,'Invalid radar timestamps')
 if repeatedTerrain(self.radar,scan,reference,generation) then return false,'REPEATED_TERRAIN_RANGES_WHILE_MOVING' end
 local r=State.copy(scan)
 self.radarRevision=self.radarRevision+1;self.revision=self.revision+1
 r.time=reference.time;r.poseRevision=reference.poseRevision
 r.measurementStarted=started;r.measurementFinished=finished;r.radarRevision=self.radarRevision
 r.generation=generation;self.radar=r
 return true
end
function E:publishPerformance(brakeFactor,brakeUnavailable,now)
 self.performanceRevision=self.performanceRevision+1;self.revision=self.revision+1
 self.performance={brakeFactor=brakeFactor,brakeUnavailable=brakeUnavailable,time=now}
end
-- Current pose projection of retained observations, not a new scan.
-- Nested tables in published views are read-only by contract.
function E:view()
 if not self.pose then return nil end
 local s=shallow(self.pose);s.sensorRevision=self.revision
 s.performanceRevision=self.performanceRevision
 local p=self.performance or {};s.brakeFactor=p.brakeFactor;s.brakeUnavailable=p.brakeUnavailable
 if self.radar then
  local r=shallow(self.radar)
  if r.kind=='terrain' then
   local low=C.fixedRadarLayout and R.lowest(s)
   if low and r.surfaceWorldY then r.surfaceRefY=r.surfaceWorldY-low end
   if A.finite(r.surfaceRefY) then r.clearance=s.y-r.surfaceRefY end
  end
  s.radar=r;s.radarRevision=r.radarRevision
 end
 return s
end
function E:radarView() return self.radar end
function E.fresh(s,now)
 return s and s.poseValid~=false and A.finite(s.time) and A.finite(now) and now>=s.time and now-s.time<C.sensorTimeout
end
return E
