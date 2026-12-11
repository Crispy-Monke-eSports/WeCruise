-- Separate actuator capability from route geometry. No hardware writes or
-- collision authority here. Only the live guard can approve motion.
local P=require('domination_performance');local A=require('domination_math')
local M={}
function M.reserve(s,active)
 local direct=P.lift(s)
 if direct and direct.headroom>0 then return {mode='TRACK',lift=direct,fresh=true} end
 local retained=active and P.lift(s,true)
 if retained and retained.quality=='RETAINED' and retained.headroom>0 then
  return {mode='LIMITED',lift=retained,reason='LIFT_RESERVE_RETAINED'}
 end
 return {mode='BRAKE',reason=(direct or retained) and 'LIFT_RESERVE_LOW' or 'LIFT_RESERVE_UNKNOWN'}
end
-- Execution state owns temporary resource loss, not the route. An evidence
-- interruption cannot erase a plan or reset a mission deadline. A stopped
-- vessel can start moving again only on direct evidence. Repeated resource
-- interruptions choose a single, conservative non-curve fallback for this
-- mission, rather than looping through REALIGN and the same terminal plan.
function M.advance(previous,s,capability,geometryOK)
 local state={}
 for k,v in pairs(previous or {}) do state[k]=v end
 local now=s.time
 if not A.finite(now) or state.last and now<state.last then
  return {mode='BRAKE',reason='TIME_DISCONTINUITY',interruptions=0,totalPaused=0}
 end
 state.last=now;state.interruptions=state.interruptions or 0;state.totalPaused=state.totalPaused or 0
 if capability.mode=='BRAKE' then
  if not state.pauseSince then
   state.pauseSince=now;state.interruptions=state.interruptions+1;state.holdY=s.y
  end
  state.reason=capability.reason
 end
 if state.pauseSince then
  local elapsed=math.max(0,now-state.pauseSince)
  local exhausted=state.interruptions>=3 or state.totalPaused+elapsed>=8
  if capability.fresh and geometryOK then
   if exhausted then
    -- Do not switch control regimes while still moving, and never admit a
    -- replacement leg on retained or zero reserve.
    if s.speed<=.3 and math.abs(s.yawRate or 0)<=.5 and capability.lift.headroom>=P.reserveRequired(s,false) then
     state.mode='FALLBACK';return state
    end
   else
    state.totalPaused=state.totalPaused+elapsed;state.pauseSince=nil;state.holdY=nil;state.reason=nil
   end
  end
  if state.pauseSince then state.mode='BRAKE';return state end
 end
 state.mode=capability.mode;state.reason=capability.reason;return state
end
return M
