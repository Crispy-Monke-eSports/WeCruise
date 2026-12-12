-- Pure lift force conversion and actuator allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp,round=A.clamp,A.round
local M={}
function M.force(r) return C.liftMax*(r/C.liftMax)^C.thrustExponent end
function M.rpm(f) return C.liftMax*(math.max(0,f)/C.liftMax)^(1/C.thrustExponent) end
M.capacity=(M.force(C.liftMax)-M.force(C.liftMin))/2
local K=require('domination_kinetic')
local lift={'S1','S2','S3','S4'}
local rotorProfile=require('domination_rotor_profile').rotors
-- Controller units are normalized by the surveyed moment arms. Derive
-- the four lift columns from the actual bearing positions, not RSC order.
local liftAxes={}
for i,n in ipairs(lift) do
 local x,z=0,0;local group=C.bearingGroups[n]
 for _,suffix in ipairs(group) do local p=rotorProfile[suffix].mount;x=x+p[1];z=z+p[3] end
 liftAxes[i]={-z/(#group*120),x/(#group*100)}
end
local names={'M1','M2','T1','S1','S2','S3','S4'}
local exponent=C.thrustExponent
local function sign(v) return v<0 and -1 or 1 end
local function coefficient(n,rpm)
 local effect=C.motorEffect[n]
 local k=effect and effect[rpm<0 and 'negative' or 'positive']
 return A.finite(k) and k>=.75 and k<=1.25 and k or 1
end
local function limitOf(n) return n=='T1' and C.sideMax or C.mainMax end
local function signedForce(n,rpm,nominal)
 return sign(rpm)*(math.abs(rpm)/limitOf(n))^exponent*(nominal and 1 or coefficient(n,rpm))
end
local function fromForce(n,v)
 return sign(v)*limitOf(n)*(math.abs(v)/coefficient(n,v))^(1/exponent)
end
function M.wrench(out,nominal,yawSide)
 local f1=signedForce('M1',out.M1 or 0,nominal)
 local f2=signedForce('M2',out.M2 or 0,nominal)
 local side=signedForce('T1',out.T1 or 0,nominal)
 local w={forward=(f1+f2)*.5*C.forwardSign,side=side*C.sideSign,yaw=(f1-f2)*.5*C.yawSign+side*(yawSide or C.alignAssistYaw),
  pitch=0,roll=0,collective=0}
 for i,n in ipairs(lift) do
  local rpm=(out[n] or 0)*C.liftSign[n]
  local f=sign(rpm)*M.force(math.abs(rpm))
  w.pitch=w.pitch+f*liftAxes[i][1]
  w.roll=w.roll+f*liftAxes[i][2]
  w.collective=w.collective+f*.25
 end
 return w
end
-- Current regulators are calibrated in RPM-equivalent setpoints. Convert
function M.demand(main,yaw,side,pitch,roll,collective)
 local d=M.wrench({M1=main+yaw,M2=main-yaw,T1=side},true)
 d.pitch,d.roll,d.collective=pitch,roll,collective
 return d
end

-- Surveyed physical wrench in plot-local coordinates. Predicted and observed
local function localCOM(s)
 local p=s and s.physics;local c=p and p.center
 if not c or not A.finite(p.time) or s.time<p.time or s.time-p.time>C.physicsMaxAge then return nil end
 local out={};for i=1,3 do if not A.finite(c[i]) then return nil end;out[i]=c[i]-C.radarOrigin[i] end
 if math.abs(out[1])>80 or math.abs(out[2])>80 or math.abs(out[3])>100 then return nil end
 return out
end
M.localCOM=localCOM
-- Normalize the physical T1 yaw arm to the calibrated main differential
function M.sideYawCoefficient(s)
 local com=localCOM(s);if not com then return C.alignAssistYaw end
 local main1,main2=rotorProfile.aft_port_1.mount,rotorProfile.aft_starboard_2.mount
 local side1,side2=rotorProfile.aft_port_0.mount,rotorProfile.aft_starboard_3.mount
 local arm=(main1[1]-main2[1])*.5
 local sideArm=math.abs((side1[3]+side2[3])*.5+.5-com[3])
 local k=sideArm*C.rotorForcePerDegree.side*C.sideMax/(arm*C.rotorForcePerDegree.main*C.mainMax)
 return A.clamp(k,C.alignAssistYaw*.75,C.alignAssistYaw*1.25)
end
function M.physicalWrench(out,s,rows,observedAt,now)
 local com=localCOM(s);if not com then return nil end
 local result={quality=rows and 'OBSERVED' or 'MODEL',units='API-thrust, API-thrust*block',force={0,0,0},moment={0,0,0},center=com,time=observedAt or s.time,groups={},missing={},rejected={}}
 for _,n in ipairs(names) do
  local group={force={0,0,0},moment={0,0,0},count=0};result.groups[n]=group
  local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local rotor=rotorProfile[suffix];local axis=rotor.axis;local mount=rotor.mount
   local thrust
   if rows then
    local row=rows['ship_propeller_bearing_'..suffix]
    local pair,why
    if now~=nil then pair,why=M.rotorPair(row,kind,now,C.bearingMaxAge) end
    if row and A.finite(row.thrust) and A.finite(row.rotation) and (now==nil or pair) then
     -- Native thrust is opposite the mounted bearing's outward normal.
     local normal=rotor.axialMin>0 and 1 or -1
     thrust=-normal*row.thrust
     if pair then result.time=math.min(result.time,pair.first) end
    else result.rejected[suffix]=why or 'MISSING_PAIR' end
   elseif A.finite(out and out[n]) then
    local signFor=kind=='lift' and C.liftSign[n] or kind=='main' and C.forwardSign or C.sideSign
    thrust=out[n]*signFor*C.bearingRotationPerRPM*C.rotorForcePerDegree[kind]
   end
   if thrust then
    local f={0,0,0};f[axis]=thrust
    local x,y,z=mount[1]+.5-com[1],mount[2]+.5-com[2],mount[3]+.5-com[3]
    local t={y*f[3]-z*f[2],z*f[1]-x*f[3],x*f[2]-y*f[1]}
    for i=1,3 do result.force[i]=result.force[i]+f[i];result.moment[i]=result.moment[i]+t[i];group.force[i]=group.force[i]+f[i];group.moment[i]=group.moment[i]+t[i] end
    group.count=group.count+1
   else result.missing[#result.missing+1]=suffix end
  end
 end
 if #result.missing>0 then result.quality='PARTIAL' end
 return result
end

-- Independent rotor dynamics model. The observed thrust is signed in the
function M.rotorResponse(kind,initial,target,ticks)
 local sails=C.rotorSailPower[kind]
 if not sails or not A.finite(initial) or not A.finite(target) or not A.finite(ticks) or ticks<0 then return nil end
 local retention=(1-.4/math.sqrt(sails))^ticks
 return target+(initial-target)*retention
end
-- Time-qualified raw rotor pair. The two API calls are independently
-- acquired, so neither the outer worker timestamp nor a matching target
-- revision alone establishes a simultaneous observation.
function M.rotorPair(row,kind,now,maxAge)
 if not A.finite(now) or not row or not A.finite(row.rotation) or not A.finite(row.thrust) then return nil,'MISSING_PAIR' end
 local a,b,c,d=row.rotationStarted,row.rotationFinished,row.thrustStarted,row.thrustFinished
 if not A.finite(a) or not A.finite(b) or not A.finite(c) or not A.finite(d)
  or a>b or c>d or math.max(b,d)>now then return nil,'PAIR_TIME_UNKNOWN' end
 local first,last=math.min(a,c),math.max(b,d)
 if last-first>C.rotorPairMaxSkew+1e-8 or now-first>(maxAge or C.rotorPredictionMaxAge) then return nil,'PAIR_TIME_SKEW' end
 local gain=C.rotorForcePerDegree[kind]
 if math.abs(math.abs(row.thrust)-math.abs(row.rotation)*gain)>math.max(.25,math.abs(row.thrust)*.02) then return nil,'FORCE_RATE_MISMATCH' end
 return {first=first,last=last}
end
-- Propagate the observed force interval through every acknowledged command
-- since acquisition. The exact write application tick is unknown, so use
-- both old and new steady targets during the write window, never pretend
-- that the most recent target held since the bearing was read.
function M.rotorObservation(b,history,revisions,now)
 local result={quality='UNKNOWN',reason='EVIDENCE_UNAVAILABLE',rows={},sourceAt=b and b.time}
 if not b or not A.finite(now) or not A.finite(b.time) or now<b.time or now-b.time>C.rotorPredictionMaxAge
  or not b.commands or not b.revisions or not history or not revisions then return result end
 local function reject(reason)result.reason=reason;return result end
 for _,n in ipairs(names) do
  local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
  local gain=C.rotorForcePerDegree[kind];local sg=C.liftSign[n] or (kind=='main' and C.forwardSign or C.sideSign)
  local per=sg*C.bearingRotationPerRPM*gain
  local cap=C.liftSign[n] and C.liftMax or limitOf(n)
  local function valid(v)return A.finite(v) and math.abs(v)<=cap and (not C.liftSign[n] or v*sg>=0) end
  local startRev,rev=b.revisions[n] or 0,revisions[n] or 0
  local command=b.commands[n]
  if b.inFlight and b.inFlight[n] or not valid(command) or rev<startRev or rev-startRev>C.capabilityJournalSize then return reject('COMMAND_HISTORY_UNKNOWN') end
  local changes={};local prev=command
  for i=startRev+1,rev do
   local e=history[n] and history[n][i%C.capabilityJournalSize]
   if not e or e.revision~=i or e.pending or not A.finite(e.started) or not A.finite(e.finished) or e.finished<e.started or e.finished>now
    or e.started<b.time or e.attempted~=false and (e.ok~=true or not valid(e.target) or e.prior~=prev) then return reject('COMMAND_HISTORY_UNCERTAIN') end
   if e.attempted~=false then changes[#changes+1]=e;prev=e.target end
  end
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local spec=rotorProfile[suffix];local row=b.rows and b.rows['ship_propeller_bearing_'..suffix]
   local pair,why=M.rotorPair(row,kind,now);if not pair then return reject(why) end
   if pair.first<b.time-1e-8 then return reject('PAIR_BEFORE_BATCH') end
   local normal=spec.axialMin>0 and 1 or -1;local actual=-normal*row.thrust
   local low,high=actual,actual;local cursor=pair.last;local target=command*per
   local function advance(to,lo,hi)
    if to<cursor-1e-8 then return false end
    -- Tick quantization: either adjacent tick count is possible. Include
    -- both endpoints for every segment of the response interval.
    local ticks=math.max(0,(to-cursor)*C.rotorTickHz)
    local l,h=math.floor(ticks+1e-8),math.ceil(ticks-1e-8)
    local a,b,c,d=M.rotorResponse(kind,low,lo,l),M.rotorResponse(kind,low,lo,h),M.rotorResponse(kind,high,hi,l),M.rotorResponse(kind,high,hi,h)
    low,high=math.min(a,b),math.max(c,d);cursor=to;return true
   end
   local future={}
   for _,e in ipairs(changes) do
    if e.finished<=pair.first then target=e.target*per
    elseif e.started<pair.last then return reject('WRITE_DURING_ROTOR_PAIR')
    else future[#future+1]=e end
   end
   local early=M.rotorResponse(kind,actual,target,math.ceil((pair.last-pair.first)*C.rotorTickHz-1e-8))
   low,high=math.min(actual,early),math.max(actual,early)
   for _,e in ipairs(future) do
    if not advance(e.started,target,target) then return reject('WRITE_ORDER') end
    local nextTarget=e.target*per
    if not advance(e.finished,math.min(target,nextTarget),math.max(target,nextTarget)) then return reject('WRITE_ORDER') end
    target=nextTarget
   end
   if not advance(now,target,target) then return reject('PAIR_FUTURE') end
   local width=(high-low)/math.abs(per)
   if width>C.rotorPredictionMaxUncertaintyRPM then return reject('ROTOR_INTERVAL_WIDE') end
   result.rows[suffix]={actual=(low+high)*.5,lower=low,upper=high,measured=actual,sourceAt=pair.first,uncertaintyRPM=width,group=n}
  end
 end
 result.quality='MODEL';result.reason=nil;result.estimatedAt=now
 return result
end
function M.rotorForecast(rows,commands,ticks,pose,sourceAt,now)
 local result={version=C.rotorModelVersion,quality='UNKNOWN',usableForMotion=false,sourceAt=sourceAt,predictionTicks=ticks,rows={},missing={}}
 if not A.finite(sourceAt) or not A.finite(now) or now<sourceAt or now-sourceAt>=C.bearingMaxAge or not A.finite(ticks) or ticks<0 then return result end
 local forecast={}
 for _,n in ipairs(names) do
  local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
  local gain=C.rotorForcePerDegree[kind]
  local motorSign=C.liftSign[n] or (kind=='main' and C.forwardSign or C.sideSign)
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local spec=rotorProfile[suffix];local key='ship_propeller_bearing_'..suffix;local row=rows and rows[key]
   local normal=spec.axialMin>0 and 1 or -1
   local target=commands and commands[n]
   -- Reject missing/contradictory samples instead of inventing a rotor.
   if not row or not A.finite(row.rotation) or not A.finite(row.thrust) or not A.finite(target)
    or math.abs(math.abs(row.thrust)-math.abs(row.rotation)*gain)>math.max(.25,math.abs(row.thrust)*.02)
    or math.abs(target)>(kind=='lift' and C.liftMax or kind=='main' and C.mainMax or C.sideMax)
    or (kind=='lift' and target*motorSign<0) then
    result.missing[#result.missing+1]=suffix
   else
    local actual=-normal*row.thrust
    local steady=target*motorSign*C.bearingRotationPerRPM*gain
    local predicted=M.rotorResponse(kind,actual,steady,ticks)
    result.rows[suffix]={group=n,kind=kind,actual=actual,steady=steady,predicted=predicted,rotation=row.rotation}
    forecast[key]={thrust=-normal*predicted,rotation=predicted/gain}
   end
  end
 end
 result.quality=#result.missing==0 and 'MODEL' or 'PARTIAL'
 if pose then result.wrench=M.physicalWrench(nil,pose,forecast,sourceAt) end
 return result
end

-- V2 sole allocation path. All seven commands share the same wrench
-- basis, bounds, and kinetic reservation; the old mixers are not retained.
local function copy(t) local o={};for k,v in pairs(t or {}) do o[k]=v end;return o end
local function available(n,op)return not op.available or op.available[n]~=false end
local function limit(n,op)
 if not available(n,op) then return 0 end
 if C.liftSign[n] then return math.floor(math.max(0,math.min(C.liftMax,op.liftCap or C.liftMax))) end
 if op.driveDisabled then return 0 end
 return math.floor(math.max(0,math.min(limitOf(n),n=='T1' and (op.sideCap or C.sideMax) or (op.mainCap or C.mainMax))))
end
local function bounds(n,op,out)
 if op.override[n]~=nil then return op.override[n],op.override[n] end
 local reservation=K.reservation(op.kinetic,out,n)
 local cap=math.min(limit(n,op),reservation[n] or math.huge)
 if C.liftSign[n] then return C.liftSign[n]<0 and -cap or 0,C.liftSign[n]<0 and 0 or cap end
 if op.curveDrive and n~='T1' then return C.forwardSign<0 and -cap or 0,C.forwardSign<0 and 0 or cap end
 return -cap,cap
end
local function feasible(out,op)return K.feasible(out,op.kinetic,op.override) end
local function set(out,n,v,op)
 local lo,hi=bounds(n,op,out);out[n]=clamp(round(v),lo,hi)
end
local function liftError(d,out)
 local w=M.wrench(out)
 return (w.collective-d.collective)^2+16*((w.pitch-d.pitch)^2+(w.roll-d.roll)^2)
end
-- Project the inverse wrench onto the common lift feasible set. A
-- collective shift preserves the requested moments when they fit. This
-- is a seed for the unified constrained solver, not a second allocator.
local function liftProjection(d,op,held)
 local out=copy(held);local delta,lo,hi={},{},{}
 for i,n in ipairs(lift) do
  local max=limit(n,op);lo[i]=M.force(math.min(C.liftMin,max));hi[i]=M.force(max)
  delta[i]=4*(d.pitch*liftAxes[i][1]+d.roll*liftAxes[i][2])
  if op.override[n]~=nil then lo[i]=M.force(math.abs(op.override[n]));hi[i]=lo[i] end
 end
 local function range(factor)
  local lower,upper=-math.huge,math.huge
  for i=1,4 do lower=math.max(lower,lo[i]-delta[i]*factor);upper=math.min(upper,hi[i]-delta[i]*factor) end
  return lower,upper
 end
 local lower,upper=range(1);local scale=1
 if lower>upper then
  local l,h=0,1;local zl,zh=range(0)
  if zl<=zh then
   for _=1,14 do local mid=(l+h)/2;local x,y=range(mid);if x<=y then l=mid else h=mid end end
   scale=l;lower,upper=range(scale)
  else scale=0;lower,upper=0,C.liftMax end
 end
 local collective=clamp(d.collective,lower,math.max(lower,upper))
 for i,n in ipairs(lift) do
  out[n]=op.override[n] or C.liftSign[n]*clamp(round(M.rpm(collective+delta[i]*scale)),0,limit(n,op))
 end
 local limited=not feasible(out,op)
 local missing=false
 for _,n in ipairs(lift) do if not available(n,op) then missing=true end end
 if not limited and not missing and not next(op.liftOverrides) then
  return out,scale,false
 end
 -- Start from a balanced projection, then optimize actual wrench error
 -- along the common, attitude, null-space and individual motor directions.
 -- Every accepted integer step fits ALL networks, including pending writes.
 local seed=copy(out)
 local function project(factor)
  for _,n in ipairs(lift) do out[n]=op.override[n] or round(seed[n]*factor) end
 end
 if limited then
  local low,high=0,1;project(0)
  for _=1,10 do local mid=(low+high)/2;project(mid);if feasible(out,op) then low=mid else high=mid end end
  project(low)
 end
 local directions={{1,1,1,1},{-1,-1,1,1},{1,-1,1,-1},{1,-1,-1,1},{1,0,0,0},{0,1,0,0},{0,0,1,0},{0,0,0,1}}
 for i=1,4 do for j=i+1,4 do local row={0,0,0,0};row[i]=1;row[j]=-1;directions[#directions+1]=row end end
 for _=1,4 do
  local improved=false
  for _,dir in ipairs(directions) do
   local prior=copy(out);local minStep,maxStep=-math.huge,math.huge;local active=false
   local dp,dr,dc=0,0,0
   for i,n in ipairs(lift) do
    local v=not op.override[n] and available(n,op) and dir[i] or 0
    if v~=0 then
     active=true
     local rpm=prior[n]*C.liftSign[n];local cap=limit(n,op)
     local x,y=(0-rpm)/v,(cap-rpm)/v
     minStep=math.max(minStep,math.ceil(math.min(x,y)));maxStep=math.min(maxStep,math.floor(math.max(x,y)))
     dc=dc+v*.25;dp=dp+v*liftAxes[i][1];dr=dr+v*liftAxes[i][2]
    end
   end
   if active and minStep<=0 and maxStep>=0 then
    local function step(k)
     for i,n in ipairs(lift) do
      out[n]=prior[n]+(not op.override[n] and available(n,op) and C.liftSign[n]*dir[i]*k or 0)
     end
     return feasible(out,op)
    end
    local function edge(k)
     if step(k) then return k end
     local l,h=0,math.abs(k);local sg=sign(k)
     while h-l>1 do local m=math.floor((l+h)/2);if step(sg*m) then l=m else h=m end end
     return sg*l
    end
    minStep=edge(minStep);maxStep=edge(maxStep);step(0)
    local w=M.wrench(prior);local denom=dc*dc+16*(dp*dp+dr*dr)
    if denom>0 then
     local desired=(dc*(d.collective-w.collective)+16*(dp*(d.pitch-w.pitch)+dr*(d.roll-w.roll)))/denom
     local k=clamp(round(desired),minStep,maxStep);local initial=liftError(d,prior)
     if k~=0 and step(k) and liftError(d,out)<initial-1e-8 then improved=true else step(0) end
    end
   end
  end
  if not improved then break end
 end
 return out,missing and 0 or limited and 0 or scale,limited or missing
end
-- The two main columns have a two-dimensional signed feasible polygon.
-- Examine its projected boundaries, not independent clipped motor demands.
-- Priorities are explicit: emergency force, or qualified forward floor then
-- yaw, or ordinary yaw; remaining force is optimized second.
local function solveMainPolygon(d,op,out)
 local side=signedForce('T1',out.T1 or 0)
 local yaw=(op.initialYaw or d.yaw)-side*op.yawSide
 local common=d.forward*C.forwardSign;local diff=yaw*C.yawSign
 local l1,h1=bounds('M1',op,out);local l2,h2=bounds('M2',op,out)
 local best,bestScore,seen=nil,nil,{}
 local function better(a,b)
  if not b then return true end
  for i=1,#a do if math.abs(a[i]-b[i])>1e-8 then return a[i]<b[i] end end
  return false
 end
 local function trial(x)
  x=clamp(round(x),l1,h1);if seen[x] then return end;seen[x]=true
  out.M1=x;out.M2=op.override.M2
  local low,high=bounds('M2',op,out)
  local f1=signedForce('M1',x)
  local targets={2*common-f1,f1-2*diff}
  if op.curveDrive then targets[#targets+1]=2*.55*common-f1 end
  local candidates={low,high,clamp(0,low,high)}
  for _,f in ipairs(targets) do
   local v=fromForce('M2',f);candidates[#candidates+1]=clamp(math.floor(v),low,high);candidates[#candidates+1]=clamp(math.ceil(v),low,high)
  end
  for _,y in ipairs(candidates) do
   out.M2=y
   if feasible(out,op) then
    local f2=signedForce('M2',y)
    local cf=(f1+f2)*.5*C.forwardSign;local yf=(f1-f2)*.5*C.yawSign
    local ef,ey=math.abs(cf-d.forward),math.abs(yf-yaw)
    local floor=op.curveDrive and math.max(0,.55*d.forward-cf) or 0
    local score={floor,op.brakeFirst and ef or ey,op.brakeFirst and ey or ef,math.abs(x)+math.abs(y)}
    if better(score,bestScore) then bestScore=score;best={x,y} end
   end
  end
 end
 out.M1,out.M2=op.override.M1,op.override.M2
 l1,h1=bounds('M1',op,out);l2,h2=bounds('M2',op,out)
 trial(l1);trial(h1);trial(0);trial(fromForce('M1',common+diff))
 for _,y in ipairs({l2,h2,0}) do
  local f2=signedForce('M2',y);trial(fromForce('M1',2*common-f2));trial(fromForce('M1',2*diff+f2))
  if op.curveDrive then trial(fromForce('M1',2*.55*common-f2)) end
 end
 if op.kinetic and next(op.kinetic) then
  for i=0,12 do trial(l1+(h1-l1)*i/12) end
  for _,step in ipairs({16,8,4,2,1}) do if best then local x=best[1];trial(x-step);trial(x+step) end end
 end
 out.M1,out.M2=best and best[1] or op.override.M1 or 0,best and best[2] or op.override.M2 or 0
end
local function mainProjection(d,op,out)
 -- Most healthy allocations fit the measured budget without another
 -- search. Distinguish an ordinary command cap from actual kinetic loss.
 local unconstrained=copy(op);unconstrained.kinetic=nil
 solveMainPolygon(d,unconstrained,out)
 if feasible(out,op) then return false end
 solveMainPolygon(d,op,out);return true
end
local function utilization(d,op,scale,out)
 local room=math.max(1e-8,(M.force(op.liftCap or C.liftMax)-M.force(math.min(C.liftMin,op.liftCap or C.liftMax)))*.5)
 return clamp((math.abs(d.pitch)+math.abs(d.roll))/room,0,1),scale
end
-- One-step bounded lag correction within the SAME command feasible set.
-- Use actual signed bearing forces and COM-relative moments. A correction
-- may not create a new command direction, consume a new axis, or degrade
-- the steady attitude/translation request beyond quantization margins.
local function predictive(d,op,out)
 local result={mode='STEADY_MODEL',version=2,applied=false}
 if not op.predictive or not (op.bearing or op.rotorState) or op.bearing and op.bearing.limited or not op.kinetic or not next(op.kinetic) or next(op.override) then return out,result end
 local now=op.now or (op.pose and op.pose.time)
 local forecast=op.rotorState or M.rotorObservation(op.bearing,op.rotorJournal,op.rotorRevisions,now)
 result.evidence=forecast
 local com=localCOM(op.pose)
 if not com or forecast.quality~='MODEL' then result.reason=not com and 'COM_UNQUALIFIED' or forecast.reason;return out,result end
 if not A.finite(now) or not A.finite(forecast.sourceAt) or not A.finite(forecast.estimatedAt)
  or math.abs(forecast.estimatedAt-now)>1e-8 or now<forecast.sourceAt or now-forecast.sourceAt>C.rotorPredictionMaxAge then
  result.reason='PREDICTION_STATE_STALE';return out,result
 end
 for _,n in ipairs(names) do for _,suffix in ipairs(C.bearingGroups[n]) do
  local row=forecast.rows and forecast.rows[suffix]
  if not row or row.group~=n or not A.finite(row.actual) or not A.finite(row.lower) or not A.finite(row.upper)
   or row.actual<row.lower or row.actual>row.upper or not A.finite(row.uncertaintyRPM)
   or row.uncertaintyRPM<0 or row.uncertaintyRPM>C.rotorPredictionMaxUncertaintyRPM then
   result.reason='PREDICTION_STATE_INVALID';return out,result
  end
 end end
 local target=M.physicalWrench(out,op.pose);local baseline=M.wrench(out,false,op.yawSide)
 if not target then return out,result end
 local function vec(f,t)return {f[1],f[2],f[3],t[1],t[2],t[3]} end
 local goal=vec(target.force,target.moment)
 local offset,columns,normalizer,uncertainty={0,0,0,0,0,0},{},{1,1,1,1,1,1},{0,0,0,0,0,0}
 local function contribution(axis,r,f)
  local v={0,0,0};v[axis]=f
  return {v[1],v[2],v[3],r[2]*v[3]-r[3]*v[2],r[3]*v[1]-r[1]*v[3],r[1]*v[2]-r[2]*v[1]}
 end
 for _,n in ipairs(names) do
  local col={0,0,0,0,0,0};columns[n]=col
  local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
  local sg=C.liftSign[n] or (kind=='main' and C.forwardSign or C.sideSign)
  local retain=M.rotorResponse(kind,1,0,C.rotorTickHz)
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local spec=rotorProfile[suffix];local m=spec.mount;local arm={m[1]+.5-com[1],m[2]+.5-com[2],m[3]+.5-com[3]}
   local per=contribution(spec.axis,arm,sg*C.bearingRotationPerRPM*C.rotorForcePerDegree[kind])
   local observed=forecast.rows[suffix];local raw=contribution(spec.axis,arm,observed.actual)
   local radius=math.max(observed.upper-observed.actual,observed.actual-observed.lower)
   local spread=contribution(spec.axis,arm,radius)
   for i=1,6 do
    col[i]=col[i]+per[i]*(1-retain);offset[i]=offset[i]+raw[i]*retain
    normalizer[i]=normalizer[i]+math.abs(per[i])*limit(n,op);uncertainty[i]=uncertainty[i]+math.abs(spread[i])*retain
   end
  end
 end
 local function predict(cmd)
  local v={table.unpack(offset)}
  for _,n in ipairs(names) do for i=1,6 do v[i]=v[i]+columns[n][i]*cmd[n] end end
  return v
 end
 local weights={2,12,3,24,4,24}
 local function cost(v)
  local error=0;for i=1,6 do error=error+weights[i]*((v[i]-goal[i])/normalizer[i])^2 end;return error
 end
 -- For a shared uncertain offset, the difference of two squared
 -- costs is affine in that offset. Maximize the difference over a box
 -- enclosing all rotor intervals. Do not accept merely nominal gains.
 local function worstDelta(before,after)
  local delta=cost(after)-cost(before)
  for i=1,6 do delta=delta+2*weights[i]*math.abs(after[i]-before[i])*uncertainty[i]/normalizer[i]^2 end
  return delta
 end
 local candidate=copy(out);local v=predict(out);local baselineVector=v;local initial=cost(v);local robustImprovement=0
 local function steadyOK(cmd)
  local w=M.wrench(cmd,false,op.yawSide)
  local tolerances={forward=.025,side=.015,yaw=.02,pitch=.5,roll=.5,collective=1}
  for k,t in pairs(tolerances) do if math.abs(w[k]-d[k])>math.abs(baseline[k]-d[k])+t then return false end end
  return not op.curveDrive or w.forward>=math.min(baseline.forward,.55*d.forward)-1e-8
 end
 for _,n in ipairs(names) do
  local original=out[n]
  -- No new axis, reversal or unsupported actuator. Near a guard limit
  -- predictive mode is disabled by the control boundary.
  if original~=0 and available(n,op) then
   local delta=C.liftSign[n] and 2 or 4
   local lo,hi=bounds(n,op,candidate)
   lo=math.max(lo,original-delta,original>0 and 0 or -math.huge)
   hi=math.min(hi,original+delta,original<0 and 0 or math.huge)
   local prev=candidate[n];local chosen=prev;local bestV=v;local bestDelta=0
   if lo<=hi then
    for rpm=lo,hi do
     candidate[n]=rpm
     if feasible(candidate,op) and steadyOK(candidate) then
      local nextV=predict(candidate);local delta=worstDelta(v,nextV)
      if delta<bestDelta-1e-12 then bestDelta=delta;chosen=rpm;bestV=nextV end
     end
    end
   end
   candidate[n]=chosen;v=bestV;robustImprovement=robustImprovement-bestDelta
  end
 end
 result.mode='MEASURED_ROTOR_PREDICTION';result.horizonTicks=C.rotorTickHz;result.sourceAt=forecast.sourceAt
 result.requestedWrench=goal;result.predictedWrench=v;result.baselineWrench=baselineVector;result.baselineCost=initial;result.cost=cost(v);result.applied=robustImprovement>1e-12
 result.worstCaseImprovement=robustImprovement;result.wrenchUncertainty=uncertainty;result.normalizer=normalizer
 result.estimatedAt=forecast.estimatedAt;result.maxUncertaintyRPM=0
 for _,row in pairs(forecast.rows) do result.maxUncertaintyRPM=math.max(result.maxUncertaintyRPM,row.uncertaintyRPM) end
 return candidate,result
end
function M.allocate(d,op)
 op=op or {};local fixed={}
 for _,n in ipairs(names) do if op.override and op.override[n]~=nil and available(n,op) and (C.liftSign[n] or not op.driveDisabled) then fixed[n]=op.override[n] end end
 op.override=fixed;op.liftOverrides={}
 for _,n in ipairs(lift) do if fixed[n]~=nil then op.liftOverrides[n]=fixed[n] end end
 op.yawSide=M.sideYawCoefficient(op.pose)
 op.curveDrive=not not (op.curveDrive and not op.brakeFirst and not next(fixed) and d.forward>0 and available('M1',op) and available('M2',op))
 local out,scale,limited=liftProjection(d,op,fixed)
 set(out,'T1',fromForce('T1',d.side*C.sideSign),op)
 local sideLimited=math.abs(out.T1)<math.min(limit('T1',op),math.abs(round(fromForce('T1',d.side*C.sideSign))))
 local mainLimited=mainProjection(d,op,out)
 local assistRPM
 if op.assistRPM and fixed.T1==nil and out.T1==0 and math.abs(d.side)<1e-8 and not op.driveDisabled then
  local w=M.wrench(out,false,op.yawSide);local residual=d.yaw-w.yaw
  if residual*d.yaw>0 and residual*w.yaw>=0 then
   local cap=math.floor(math.min(op.assistRPM,math.abs(fromForce('T1',residual/op.yawSide))))
   set(out,'T1',sign(residual)*cap,op);if out.T1~=0 then assistRPM=out.T1 end
  end
 end
 local requested=copy(d)
 if op.liftFeedforward then
  local held=copy(fixed);held.M1,held.M2,held.T1=out.M1,out.M2,out.T1
  requested.pitch,requested.roll=op.liftFeedforward(held)
  local candidate,sc,cut=liftProjection(requested,op,held)
  out,scale=candidate,sc;limited=limited or cut
  -- Under shared pressure, reduce ordinary drive to retain the requested
  -- stabilizing moment rather than clip the lift motors independently.
  if cut and not op.brakeFirst then
   local best=liftError(requested,out)
   for _,fraction in ipairs({.75,.5,.25,0}) do
    local trial=copy(fixed)
    for _,n in ipairs({'M1','M2','T1'}) do trial[n]=fixed[n] or round(held[n]*fraction) end
    local target=copy(d);target.pitch,target.roll=op.liftFeedforward(trial)
    local v,s,wasCut=liftProjection(target,op,trial);local score=liftError(target,v)
    if score<best-1e-8 then best=score;out,scale,requested=v,s,target end
    if not wasCut then break end
   end
  end
  if out.T1~=held.T1 then assistRPM=nil end
 end
 local model;out,model=predictive(requested,op,out)
 if op.liftFeedforward then requested.pitch,requested.roll=op.liftFeedforward(out) end
 local actual=M.wrench(out,false,op.yawSide)
 local residual,unavailable={},{}
 for _,k in ipairs({'forward','side','yaw','pitch','roll','collective'}) do residual[k]=requested[k]-actual[k] end
 for _,n in ipairs(names) do if not available(n,op) then unavailable[#unavailable+1]=n end end
 local liftInfeasible=math.abs(residual.pitch)+math.abs(residual.roll)+math.abs(residual.collective)>1
 local use;use,scale=utilization(requested,op,scale,out)
 local diag={version=2,units='normalized-surveyed-wrench',priority=op.brakeFirst and 'emergency-braking-then-yaw' or op.curveDrive and 'qualified-curve-forward-reserve' or 'yaw-then-drive',
  requested=requested,achieved=actual,residual=residual,limits={main=op.mainCap,side=op.sideCap,kinetic=op.kinetic and (limited or mainLimited or sideLimited) or nil},
  infeasible=#unavailable>0 or liftInfeasible or math.abs(residual.forward)+math.abs(residual.side)+math.abs(residual.yaw)>.01,
  motors=copy(out),unavailable=unavailable,assistRPM=assistRPM,model=model,
  lift={pitchResidual=residual.pitch,rollResidual=residual.roll,collectiveResidual=residual.collective,infeasible=liftInfeasible},utilization=use,liftScale=scale,
  physicalModelVersion=2}
 if op.pose then diag.physical=M.physicalWrench(out,op.pose);diag.observedPhysical=op.observedPhysical;diag.sideYawCoefficient=op.yawSide end
 return out,diag
end
-- The fast vertical regulator queries the very same lift projection for
-- anti-windup/load preview. No alternate motor-output implementation.
function M.mix(p,r,collective,availableMap,liftCap)
 local op={available=availableMap,liftCap=liftCap,override={},liftOverrides={}}
 local d={pitch=p,roll=r,collective=collective}
 local out,scale,limited=liftProjection(d,op,{})
 local use=utilization(d,op,scale,out)
 local w=M.wrench(out)
 local detail=limited and {infeasible=true,pitchResidual=p-w.pitch,rollResidual=r-w.roll,collectiveResidual=collective-w.collective} or nil
 return out,use,scale,w.collective,detail
end
return M
