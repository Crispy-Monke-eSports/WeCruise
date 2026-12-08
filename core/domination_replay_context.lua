-- Compact input provenance for offline replay. These are observations only,
-- never a persisted clearance or an input to live safety authority.
local State=require('domination_state')
local R={version=1}
function R.pose(s)
 if not s then return nil end
 return {poseRevision=s.poseRevision,poseTime=s.time,poseValid=s.poseValid,radarRevision=s.radarRevision,
  sensorRevision=s.sensorRevision,performanceRevision=s.performanceRevision,physics=s.physics,
  brakeFactor=s.brakeFactor,brakeUnavailable=s.brakeUnavailable}
end
function R.navigation(flight,s,gas,diag,now,utc)
 return {version=R.version,pose=R.pose(s),now=now,searchUtc=utc,
  before=flight:view(),generation=flight.generation,bootResume=flight.bootResume,holdPending=flight.holdPending,
  faultLatched=flight.faultLatched,faultReason=flight.faultReason,
  gas=gas and {ready=gas.ready,full=gas.full,time=gas.time} or nil,
  diag=diag and {collective=diag.collective,saturated=diag.saturated} or nil}
end
function R.safety(s,intent,ctx,now)
 return {version=R.version,pose=R.pose(s),intent=State.copy(intent),context=State.copy(ctx),now=now}
end
return R
