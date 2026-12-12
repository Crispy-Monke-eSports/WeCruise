-- Own model derived from verified physical/API behaviour. No mod code or
-- binaries. Raw force and simulated response are not flight authorization.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math')
local Mix=require('domination_mixer');local S=require('domination_sensors')
local profile=require('domination_rotor_profile').rotors
local function near(a,b,t) assert(math.abs(a-b)<t, tostring(a)..' ~= '..tostring(b)) end
for _,kind in ipairs({'lift','main','side'}) do
 local gain=C.rotorForcePerDegree[kind]
 near(gain,(2/3)*C.rotorSailPower[kind]^1.5,.0001)
 assert(Mix.rotorResponse(kind,0,100,0)==0)
 local one=Mix.rotorResponse(kind,0,100,20)
 assert(one>0 and one<100)
 near(Mix.rotorResponse(kind,Mix.rotorResponse(kind,0,100,8),100,12),one,1e-10)
 local reversed=Mix.rotorResponse(kind,100,-100,20)
 assert(reversed<0 and reversed>-100)
end
assert(Mix.rotorResponse('side',0,100,20)>Mix.rotorResponse('main',0,100,20))
assert(Mix.rotorResponse('main',0,100,20)>Mix.rotorResponse('lift',0,100,20))
local rows,commands={},{}
for n,suffixes in pairs(C.bearingGroups) do
 local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
 commands[n]=C.liftSign[n] and -48 or 0
 for _,suffix in ipairs(suffixes) do
  local normal=profile[suffix].axialMin>0 and 1 or -1
  local force=C.liftSign[n] and 10*C.rotorForcePerDegree[kind] or 0
  rows['ship_propeller_bearing_'..suffix]={rotation=force/C.rotorForcePerDegree[kind],thrust=-normal*force,rotationStarted=1,rotationFinished=1,thrustStarted=1,thrustFinished=1}
 end
end
local pred=Mix.rotorForecast(rows,commands,20,nil,1,1.1)
assert(pred.quality=='MODEL' and not pred.usableForMotion)
local n=0
for _,row in pairs(pred.rows) do n=n+1;if row.kind=='lift' then assert(row.predicted>row.actual and row.predicted<row.steady) end end
assert(n==12)
local pose={time=1.1,physics={time=1.1,center={C.radarOrigin[1]+.58,C.radarOrigin[2]+17.97,C.radarOrigin[3]+1}}}
local budget={N={room=100000,motors={}}};for n,rpm in pairs(commands) do budget.N.motors[n]={prior=math.abs(rpm),cost=336} end
local request=Mix.wrench(commands)
local b={rows=rows,time=1,commands=commands,revisions={}}
local journal,revisions={},{}
local projected=Mix.rotorObservation(b,journal,revisions,1.1)
assert(projected.quality=='MODEL')
local suffix=C.bearingGroups.S1[1]
local measured=projected.rows[suffix].measured
near(projected.rows[suffix].actual,Mix.rotorResponse('lift',measured,48*C.bearingRotationPerRPM*C.rotorForcePerDegree.lift,2),1e-7)
journal.S1={[1]={revision=1,prior=-48,target=-50,started=1.05,finished=1.10,ok=true,attempted=true}}
revisions.S1=1
local changed=Mix.rotorObservation(b,journal,revisions,1.15)
assert(changed.quality=='MODEL' and changed.rows[suffix].upper>=changed.rows[suffix].lower and changed.rows[suffix].actual>projected.rows[suffix].actual)
journal.S1[1].pending=true;assert(Mix.rotorObservation(b,journal,revisions,1.15).reason=='COMMAND_HISTORY_UNCERTAIN')
journal.S1[1]=nil;assert(Mix.rotorObservation(b,journal,revisions,1.15).quality=='UNKNOWN')
journal.S1=nil;revisions.S1=nil
local row=rows['ship_propeller_bearing_'..suffix];row.thrustFinished=1.15
assert(Mix.rotorObservation(b,journal,revisions,1.2).reason=='PAIR_TIME_SKEW')
row.thrustFinished=1
local candidate,diag=Mix.allocate(request,{pose=pose,bearing=b,rotorJournal=journal,rotorRevisions=revisions,mainCap=256,sideCap=256,liftCap=56,kinetic=budget,now=1.1,predictive=true})
assert(diag.version==2 and diag.model.mode=='MEASURED_ROTOR_PREDICTION' and diag.model.cost<=diag.model.baselineCost)
assert(diag.model.applied and diag.model.worstCaseImprovement>0,'fresh measured rotor lag changes the actual allocated command')
-- The recorded projected rotor evidence is sufficient to replay the
-- exact optimization without raw bearings or command journal access.
local reproduced,rd=Mix.allocate(request,{pose=pose,rotorState=diag.model.evidence,mainCap=256,sideCap=256,liftCap=56,kinetic=budget,now=1.1,predictive=true})
for n,v in pairs(candidate) do assert(reproduced[n]==v) end
near(rd.model.cost,diag.model.cost,1e-12)
-- Exercise an uncertain command interval and verify the worst-case
-- guarantee against every corner of the enclosing six-axis error box.
local uncertain,ud=Mix.allocate(request,{pose=pose,rotorState=changed,mainCap=256,sideCap=256,liftCap=56,kinetic=budget,now=1.15,predictive=true})
assert(ud.model.mode=='MEASURED_ROTOR_PREDICTION')
local m=ud.model;local weights={2,12,3,24,4,24}
for mask=0,63 do
 local before,after=0,0
 for i=1,6 do
  local offset=(math.floor(mask/2^(i-1))%2==0 and -1 or 1)*m.wrenchUncertainty[i]
  before=before+weights[i]*((m.baselineWrench[i]+offset-m.requestedWrench[i])/m.normalizer[i])^2
  after=after+weights[i]*((m.predictedWrench[i]+offset-m.requestedWrench[i])/m.normalizer[i])^2
 end
 assert(before-after>=m.worstCaseImprovement-1e-10,'prediction must improve for every uncertainty corner')
end
local _,staleState=Mix.allocate(request,{pose=pose,rotorState=changed,kinetic=budget,now=1.2,predictive=true})
assert(staleState.model.reason=='PREDICTION_STATE_STALE')
assert(require('domination_kinetic').feasible(candidate,budget))
for n,v in pairs(candidate) do if C.liftSign[n] then assert(v*C.liftSign[n]>=1 and math.abs(v)<=56) else assert(v==0,'prediction cannot create a new propulsion axis') end end
local old,stale=Mix.allocate(request,{pose=pose,bearing=b,rotorJournal=journal,rotorRevisions=revisions,liftCap=56,kinetic=budget,now=3,predictive=true})
assert(stale.model.mode=='STEADY_MODEL' and not stale.model.applied)
local blocked,disabled=Mix.allocate(Mix.demand(-128,80,40,0,0,48),{driveDisabled=true,kinetic=budget,predictive=true,pose=pose,bearing=b,rotorJournal=journal,rotorRevisions=revisions,now=1.1})
assert(blocked.M1==0 and blocked.M2==0 and blocked.T1==0)
local measuredWrench=Mix.physicalWrench(commands,pose,rows,1,1.1)
assert(measuredWrench.quality=='OBSERVED')
rows.ship_propeller_bearing_fore_port_0.thrust=0
local rejected=Mix.physicalWrench(commands,pose,rows,1,1.1)
assert(rejected.quality=='PARTIAL' and rejected.rejected.fore_port_0=='FORCE_RATE_MISMATCH')
assert(Mix.rotorForecast(rows,commands,20,nil,1,1.1).quality=='PARTIAL')
assert(Mix.rotorForecast(rows,commands,20,nil,1,6).quality=='UNKNOWN')
local s={time=2,x=3,y=4,z=5,q={w=1,x=0,y=0,z=0},physics={mass=13152.125,time=2}}
local body={vWorld={x=1,y=2,z=3},wWorld={x=0,y=.1,z=0},position={x=3,y=4,z=5},mass=13152.125}
local b=S.bodyEvidence(body,s,1.98,2.01)
assert(b.quality=='OBSERVED' and not b.usableForMotion)
near(b.angularBodyDegrees[2],math.deg(.1),1e-10)
assert(S.bodyEvidence(body,s,1,2).reason=='TIME_SKEW')
local state
for i=1,3 do
 s.time=2+i*.05;s.physics.time=s.time
 local evidence=S.bodyEvidence(body,s,s.time-.01,s.time+.01)
 local selected=S.qualifyBody(state,evidence,s,{1,2,3},{0,math.deg(.1),0},true)
 state=selected.state
 if i<3 then assert(not selected.linear and not selected.angular)
 else assert(selected.linear and selected.angular and evidence.quality=='QUALIFIED' and evidence.usableForMotion) end
end
s.time=s.time+.05;s.physics.time=s.time
local mismatch=S.bodyEvidence(body,s,s.time-.01,s.time+.01)
local selected=S.qualifyBody(state,mismatch,s,{-1,-2,-3},{0,0,0},true)
assert(not selected.linear and not selected.angular and not mismatch.usableForMotion)
-- CFC COM velocity at an offset: v_pivot=v_COM+omega cross r.
s.pivot={0,0,0};s.physics.center={1,0,0}
body.position={x=4,y=4,z=5};body.wWorld={x=0,y=.1,z=0}
state=nil
for i=1,3 do
 s.time=s.time+.05;s.physics.time=s.time
 local evidence=S.bodyEvidence(body,s,s.time-.01,s.time+.01)
 local selected=S.qualifyBody(state,evidence,s,{1,2,3.1},{0,math.deg(.1),0},true);state=selected.state
 if i==3 then assert(selected.linear and math.abs(selected.linear[3]-3.1)<1e-8 and evidence.referencePoint=='COM_TO_POSE') end
end
-- Synthetic reproduction of the first V2 flight's approximate constant
-- vertical bias. No private recording or coordinates are embedded.
s.pivot=nil;s.physics.center=nil;body.position={x=3,y=4,z=5};body.wWorld={x=0,y=0,z=0}
state=nil
local function sample(v,reference,baseline)
 s.time=s.time+.05;s.physics.time=s.time;body.vWorld={x=v[1],y=v[2],z=v[3]}
 local evidence=S.bodyEvidence(body,s,s.time-.01,s.time+.01)
 local out=S.qualifyBody(state,evidence,s,reference,{0,0,0},true,baseline,{0,0,0})
 state=out.state;return out,evidence
end
for _,speed in ipairs({.18,.21,-.18,-.21}) do
 for _=1,5 do
  local out,evidence=sample({0,speed-.13,0},{0,speed,0},{0,speed,0})
  assert(not out.linear and evidence.linearAgreement==false and evidence.reason=='COMPONENT_DISAGREEMENT')
 end
end
-- High forward velocity cannot hide a low-speed vertical disagreement.
for _=1,5 do
 local out=sample({0,.07,8},{0,.2,8},{0,.2,8})
 assert(not out.linear)
end
-- Qualify a genuinely agreeing source, then revoke immediately when the
-- current independent estimate contradicts it even if the window agrees.
for i=1,3 do
 local out=sample({0,.2,0},{0,.2,0},{0,.2,0})
 assert((out.linear~=nil)==(i==3))
end
local lost,evidence=sample({0,.2,0},{0,.2,0},{0,.33,0})
assert(not lost.linear and evidence.linearResidual.selected[2]<-.12)
for i=1,3 do
 local out=sample({0,.2,0},{0,.2,0},{0,.2,0})
 assert((out.linear~=nil)==(i==3))
end
body.mass=100
assert(S.bodyEvidence(body,s,s.time-.01,s.time+.01).reason=='MASS_MISMATCH')
print('PASS: independent body evidence and signed rotor dynamics')
