-- Actual target-revision conflict from 2026-12-11 latest.zip. Timestamped
-- source/target rows at 44.35..44.55, writes complete at 44.60.
-- Network/anchor aliases preserve equality without raw identifiers.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance');local K=require('domination_kinetic')
local values={S1={87,46,45},S2={90,45,44},S3={81,47,46},S4={88,46,45}}
for name,row in pairs(values) do
 local rev,target,nextTarget=table.unpack(row)
 local motor={connected=true,commandable=true,overstress=false,observedRevision=rev,started=44.35,readFinished=44.55,target=-target,expected=-target}
 local history={[ (rev+1)%C.capabilityJournalSize ]={revision=rev+1,target=-nextTarget,prior=-target,started=44.55,pending=true}}
 -- The old trace lacks the earlier settling-window journal. The complete
 -- interval model must fail closed rather than invent that history.
 local missing,why=K.commandInterval(motor,history,rev+1,43.75,44.55,name)
 assert(not missing and why=='JOURNAL_GAP')
 -- Synthetic settled predecessor isolates the actual recorded write pair.
 history[rev%C.capabilityJournalSize]={revision=rev,started=43,finished=43.1,ok=true,prior=-target,target=-target}
 local bound=assert(K.commandInterval(motor,history,rev+1,43.75,44.55,name))
 assert(bound.maxAbs==target and bound.minAbs==nextTarget)
end
-- Actual reserve sequence, replayed through the pure resource execution
-- state machine. Kinematics/corridor are synthetic and held qualified.
local trace=dofile('tests/fixtures/curve_resource_be64014.lua')
local s={y=180.34,speed=1.67,yawRate=0};local execution,resumed
for _,row in ipairs(trace) do
 s.time=100+row[1];s.observedAt=s.time
 s.liftReserve={quality=row[2],headroom=row[3],estimatedAt=100+row[4],validUntil=row[5] and 100+row[5]}
 local cap=P.motionPolicy.reserve(s,true)
 execution=P.motionPolicy.advance(execution,s,cap,true)
 if row[1]>=.35 and row[1]<2.25 then assert(execution.mode=='BRAKE' and execution.interruptions==1,'one interruption, no plan reset or new acceleration on retained') end
 if row[1]>=2.25 and execution.mode=='TRACK' then resumed=resumed or row[1] end
end
assert(resumed==2.25 and execution.interruptions==1)
print('Recorded curve resource slice: first zero reserve at .35 s, one pause, direct evidence resumes at 2.25 s; complete history is mandatory for the new capability interval')
