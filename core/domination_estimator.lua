-- State Estimator: independent acquisition stamps and atomic composite views.
-- Native position is borrowed read-only for the existing pressure driver.
local C=require('domination_config')
local A=require('domination_math')
local R=require('domination_radar');local Environment=require('domination_environment')
local P=require('domination_performance')
local State=require('domination_state')
local E={};E.__index=E
local function shallow(t) local o={};for k,v in pairs(t or {})do o[k]=v end;return o end
function E.new(braking)
 return setmetatable({revision=0,poseRevision=0,radarRevision=0,performanceRevision=0,braking=braking},E)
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
 self.localMemory=nil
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
local function sameTerrain(previous,scan,reference,generation)
 if not previous or previous.generation~=generation
  or not previous.ready or not scan.ready or previous.kind~='terrain' or scan.kind~='terrain'
  or not A.finite(previous.y) or not A.finite(reference.y)
  or not A.finite(previous.x) or not A.finite(reference.x)
  or not A.finite(previous.z) or not A.finite(reference.z) then return false end
 if A.norm(reference.x-previous.x,reference.z-previous.z)>C.radarRepeatHorizontal then return false end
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
 local prior=self.downAnchor
 local identical=sameTerrain(prior,scan,reference,generation)
 local repeated=identical and math.abs(reference.y-prior.y)>=C.radarRepeatVertical
 local r=State.copy(scan)
 if repeated then
  -- Retain the original downward source; fresh side and roof contacts
  -- must never be discarded just because the ground readings repeated.
  r.downSource={time=prior.time,x=prior.x,y=prior.y,z=prior.z,q=State.copy(prior.q),lowest=prior.lowest,poseRevision=prior.poseRevision,cacheAgeBound=prior.groups.down.cacheAgeBound}
  for _,k in ipairs({'ready','kind','surfaceRefY','surfaceWorldY','clearance','measured','range','localClearance','hullProfileId','limitingRadar','localLimitingRadar','down0Distance','downReadings'}) do
   r[k]=State.copy(prior[k])
  end
  r.groups.down=State.copy(prior.groups.down)
  for n in pairs(R.layout) do
   if n:match('^down_') then r.readings[n]=State.copy(prior.readings[n]);r.hits[n]=State.copy(prior.hits[n]) end
  end
  if reference.time-prior.time>1 then r.ready=false;r.kind='DOWN RADAR STALE';r.clearance=nil;r.surfaceRefY=nil;r.localClearance=nil end
 end
 self.radarRevision=self.radarRevision+1;self.revision=self.revision+1
 r.time=reference.time;r.poseRevision=reference.poseRevision
 r.measurementStarted=started;r.measurementFinished=finished;r.radarRevision=self.radarRevision
 r.generation=generation
 self.localMemory=Environment.observeMemory(self.localMemory,r,reference,generation)
 r.localMemory=self.localMemory;self.radar=r
 -- Keep the first identical sample as the displacement baseline even when
 -- individual sub-threshold scans are accepted. Reset on genuinely new evidence.
 if not identical then self.downAnchor=r end
 return true,repeated and 'REPEATED_DOWN_RANGES_RETAINED' or nil
end
-- Current pose projection of retained observations, not a new scan.
-- Nested tables in published views are read-only by contract.
function E:view()
 if not self.pose then return nil end
 local s=shallow(self.pose);s.sensorRevision=self.revision
 local braking=self.braking and self.braking()
 if braking~=self.lastBrake then
  self.performanceRevision=self.performanceRevision+1
  self.lastBrake=braking
 end
 s.performanceRevision=self.performanceRevision;s.braking=braking
 s.brakeUnavailable=braking and P.brakeUnavailable(braking) or nil
 if self.radar then
  local r=shallow(self.radar)
  if r.downSource and (s.time<r.downSource.time or s.time-r.downSource.time>1) then
   r.ready=false;r.kind='DOWN RADAR STALE';r.clearance=nil;r.surfaceRefY=nil;r.localClearance=nil
  end
  if r.kind=='terrain' then
   local low=R.lowest(s)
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
