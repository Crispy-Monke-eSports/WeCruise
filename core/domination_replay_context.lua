-- Compact input provenance for offline replay. These are observations only,
-- never a persisted clearance or an input to live safety authority.
local State=require('domination_state')
local R={version=1}
function R.pose(s)
 if not s then return nil end
 return {poseRevision=s.poseRevision,poseTime=s.time,poseValid=s.poseValid,radarRevision=s.radarRevision,
  sensorRevision=s.sensorRevision,performanceRevision=s.performanceRevision,physics=s.physics,
  brakeFactor=s.brakeFactor,brakeUnavailable=s.brakeUnavailable,braking=s.braking,liftReserve=s.liftReserve,liftGeneration=s.liftGeneration}
end
-- This is the gateway result, not motor readback. The safety decision,
-- command batch and measured motor health are joined by session and revisions.
function R.actuation(s,decision,health,diag,ok,stale,healthTime)
 local g=decision and decision.goal
 local allocation=diag.allocation
 return {poseTime=s.time,poseRevision=s.poseRevision,radarRevision=s.radarRevision,
  decisionRevision=decision and decision.revision,generation=decision and decision.generation,
  healthTime=healthTime,result=stale and 'SUPERSEDED' or ok and 'COMMANDED' or 'WRITE_FAILED',
  priority=diag.testOverride and 'TEST_OVERRIDE' or allocation and allocation.priority,
  limits={stress=diag.stressLimited or health.transientOverstress or nil,
   attitude=diag.throttleStage=='PAUSE' or diag.throttleStage=='REDUCE' or diag.severe and not health.blockDrive or nil,
   radar=g and (g.radarHold or g.radarClimbBlocked or g.radarDescentBlocked or g.rotationBlocked) or nil,
   authority=decision and decision.permissions and not decision.permissions.translate or nil,
   saturation=diag.saturated or allocation and allocation.infeasible or nil}}
end
function R.navigation(flight,s,gas,diag,now,utc)
 return {version=R.version,pose=R.pose(s),now=now,searchUtc=utc,
  before=flight:view(),progressWatch=State.copy(flight.progressWatch),generation=flight.generation,bootResume=flight.bootResume,holdPending=flight.holdPending,
  faultLatched=flight.faultLatched,faultReason=flight.faultReason,
  gas=gas and {ready=gas.ready,full=gas.full,time=gas.time,volume=gas.volume} or nil,
  diag=diag and {controlTime=diag.controlTime,generation=diag.generation,collective=diag.collective,collectiveShortfall=diag.collectiveShortfall,requestedCollective=diag.requestedCollective,saturated=diag.saturated,severe=diag.severe,appliedMain=diag.appliedMain,emergencyBrake=diag.emergencyBrake,transientOverstress=diag.transientOverstress} or nil}
end
function R.safety(s,intent,ctx,now)
 return {version=R.version,pose=R.pose(s),intent=State.copy(intent),context=State.copy(ctx),now=now}
end
-- Gas planning consumes aggregate chamber observations, not the 42 raw
-- device rows. Those remain independently recorded in the burners stream.
function R.gas(state,s,g,diag,previous,dt,now)
 local zones={}
 for name,z in pairs(state.zones) do zones[name]={volume=z.volume,commanded=z.commanded,lift=z.lift} end
 local fast={}
 if diag then
  for _,k in ipairs({'collective','requestedCollective','collectiveShortfall','saturated','severe','goalY','verticalMode','controlTime','generation','desiredV','appliedMain','pitchDemand'}) do fast[k]=diag[k] end
 else fast=nil end
 return {version=R.version,pose=R.pose(s),goal=State.copy(g),diag=fast,previous=State.copy(previous),
  state={zones=zones,totalTarget=state.totalTarget,degraded=state.degraded,fault=state.fault},dt=dt,now=now}
end
return R
