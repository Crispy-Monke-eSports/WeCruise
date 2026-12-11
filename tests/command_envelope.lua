-- Actual target-revision conflict from 2026-12-11 latest.zip. Timestamped
-- source/target rows at 44.35..44.55, writes complete at 44.60.
-- Network/anchor aliases preserve equality without raw identifiers.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local P=require('domination_performance')
local health={motors={},topology={},availability={}}
local journal,revisions={},{}
local values={S1={87,46,45,'A'},S2={90,45,44,'A'},S3={81,47,46,'B'},S4={88,46,45,'B'}}
for name,row in pairs(values) do
 local rev,target,nextTarget,anchor=table.unpack(row)
 health.motors[name]={connected=true,commandable=true,hasSource=true,overstress=false,network='N',anchor=anchor,
  speed=64,identityCoherent=false,observedRevision=rev,started=44.35,readFinished=44.55,
  target=-target,expected=-target,publishInFlight=true}
 health.topology[name]={network='N',anchor=anchor};health.availability[name]=true
 revisions[name]=rev+1
 journal[name]={[ (rev+1)%P.commandJournalSize ]={revision=rev+1,target=-nextTarget,prior=-target,started=44.55,pending=true}}
end
local bound=P.commandEnvelope(health,journal,revisions,44.55)
assert(bound.quality=='BOUNDED' and not bound.usableForMotion and not bound.kineticQualified and bound.pending==4)
for name,row in pairs(values) do assert(bound.rows[name].upperRPM==row[2],'pending reduction cannot release reserve') end
assert(math.abs(bound.rpmHeadroom-10)<1e-8,'recorded command interval still has 10 RPM mean command room')
-- Subsequent write completes, but release no lower setpoint until newer
-- measurement. New increase consumes interval room immediately.
local r=revisions.S1;local entry=journal.S1[r%P.commandJournalSize]
entry.pending=false;entry.ok=true;entry.attempted=true
assert(P.commandEnvelope(health,journal,revisions,44.60).rows.S1.upperRPM==46)
revisions.S1=r+1;journal.S1[(r+1)%P.commandJournalSize]={revision=r+1,target=-49,prior=-45,started=44.65,pending=true}
assert(P.commandEnvelope(health,journal,revisions,44.65).rows.S1.upperRPM==49)
journal.S1[(r+1)%P.commandJournalSize].pending=false;journal.S1[(r+1)%P.commandJournalSize].ok=false
journal.S1[(r+1)%P.commandJournalSize].attempted=true
assert(P.commandEnvelope(health,journal,revisions,44.70).reason=='WRITE_UNCERTAIN')
journal.S1[(r+1)%P.commandJournalSize]=nil
assert(P.commandEnvelope(health,journal,revisions,44.70).reason=='JOURNAL_GAP')
revisions.S1=r
health.motors.S1.hasSource=false;assert(P.commandEnvelope(health,journal,revisions,44.6).reason=='SOURCE_OR_HEALTH')
health.motors.S1.hasSource=true;health.motors.S1.network='changed'
assert(P.commandEnvelope(health,journal,revisions,44.6).reason=='IDENTITY_UNVERIFIED')
health.motors.S1.network='N'
assert(P.commandEnvelope(health,journal,revisions,45.1).reason=='SOURCE_STALE')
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
print('Recorded curve resource slice: first zero reserve at .35 s, one pause, direct evidence resumes at 2.25 s; separate command interval remains shadow-only')
