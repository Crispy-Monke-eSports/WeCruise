-- Pure lift force conversion and actuator allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp,round=A.clamp,A.round
local M={}
function M.force(r) return C.liftMax*(r/C.liftMax)^C.thrustExponent end
function M.rpm(f) return C.liftMax*(math.max(0,f)/C.liftMax)^(1/C.thrustExponent) end
M.capacity=(M.force(C.liftMax)-M.force(C.liftMin))/2
-- Allocate attitude first. Shift collective before sacrificing pitch/roll authority.
function M.mix(p,r,collective,available,liftCap)
 local missing=false
 for i=1,4 do if available and available['S'..i]==false then missing=true end end
 local cap=liftCap and clamp(liftCap,0,C.liftMax) or C.liftMax
 if missing then
  -- Same surveyed lift geometry, without writing the missing actuator.
  -- Bounded least squares in the original (collective,pitch,roll) basis;
  -- pitch/roll errors have priority over collective.
  local names={'S1','S2','S3','S4'}
  local axes={{-.25,.25},{-.25,-.25},{.25,.25},{.25,-.25}}
  local values,out={},{}
  local c,ap,ar=0,0,0
  local lower,upper=M.force(math.min(C.liftMin,cap)),M.force(cap)
  for i,n in ipairs(names) do
   local q=available[n]==false and 0 or clamp(collective,lower,upper)
   values[i]=q;c=c+q/4;ap=ap+axes[i][1]*q;ar=ar+axes[i][2]*q
  end
  for _=1,12 do
   for i,n in ipairs(names) do if available[n]~=false then
    local x,y=axes[i][1],axes[i][2]
    local q=clamp(values[i]+((collective-c)/4+4*(p-ap)*x+4*(r-ar)*y)/.5625,lower,upper)
    local d=q-values[i];values[i]=q;c=c+d/4;ap=ap+d*x;ar=ar+d*y
   end end
  end
  for i,n in ipairs(names) do
   out[n]=C.liftSign[n]*clamp(round(M.rpm(values[i])),0,cap)
  end
  return out,1,0,c,{infeasible=true,pitchResidual=p-ap,rollResidual=r-ar,collectiveResidual=collective-c}
 end
 local hi=M.force(cap)
 local lo=M.force(math.min(C.liftMin,cap))
 if hi==lo then
  local out={}
  for n,sign in pairs(C.liftSign) do out[n]=sign*cap end
  return out,1,0,hi
 end
 local demand=math.abs(p)+math.abs(r)
 local maxDemand=(hi-lo)/2
 local scale=demand>maxDemand and maxDemand/demand or 1
 p,r=p*scale,r*scale;local span=math.abs(p)+math.abs(r)
 local c=clamp(collective,lo+span,hi-span)
 local vals={S1=c-p+r,S2=c-p-r,S3=c+p+r,S4=c+p-r}
 local out={};for name,v in pairs(vals) do out[name]=C.liftSign[name]*clamp(round(M.rpm(v)),math.min(C.liftMin,cap),cap) end
 return out,span/maxDemand,scale,c
end

local K=require('domination_kinetic')
local lift={'S1','S2','S3','S4'}
local liftAxes={{-.25,.25},{-.25,-.25},{.25,.25},{.25,-.25}}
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
-- those setpoints to nominal force targets once at the regulator boundary;
-- below this function nothing optimizes common/differential RPM.
function M.demand(main,yaw,side,pitch,roll,collective)
 local d=M.wrench({M1=main+yaw,M2=main-yaw,T1=side},true)
 d.pitch,d.roll,d.collective=pitch,roll,collective
 return d
end

-- Surveyed physical wrench in plot-local coordinates. Predicted and observed
-- API thrust are separate; neither is an acceleration or a new safety lease.
local rotorProfile=require('domination_rotor_profile').rotors
local function localCOM(s)
 local p=s and s.physics;local c=p and p.center
 if not c or not A.finite(p.time) or s.time<p.time or s.time-p.time>C.physicsMaxAge then return nil end
 local out={};for i=1,3 do if not A.finite(c[i]) then return nil end;out[i]=c[i]-C.radarOrigin[i] end
 if math.abs(out[1])>80 or math.abs(out[2])>80 or math.abs(out[3])>100 then return nil end
 return out
end
M.localCOM=localCOM
-- Normalize the physical T1 yaw arm to the calibrated main differential
-- basis. Bound its effect; unknown COM keeps the established controller.
function M.sideYawCoefficient(s)
 local com=localCOM(s);if not com then return C.alignAssistYaw end
 local main1,main2=rotorProfile.aft_port_1.mount,rotorProfile.aft_starboard_2.mount
 local side1,side2=rotorProfile.aft_port_0.mount,rotorProfile.aft_starboard_3.mount
 local arm=(main1[1]-main2[1])*.5
 local sideArm=math.abs((side1[3]+side2[3])*.5+.5-com[3])
 local k=sideArm*C.rotorForcePerDegree.side*C.sideMax/(arm*C.rotorForcePerDegree.main*C.mainMax)
 return A.clamp(k,C.alignAssistYaw*.75,C.alignAssistYaw*1.25)
end
function M.physicalWrench(out,s,rows,observedAt)
 local com=localCOM(s);if not com then return nil end
 local result={quality=rows and 'OBSERVED' or 'MODEL',units='API-thrust, API-thrust*block',force={0,0,0},moment={0,0,0},center=com,time=observedAt or s.time,groups={},missing={}}
 for _,n in ipairs(names) do
  local group={force={0,0,0},moment={0,0,0},count=0};result.groups[n]=group
  local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
  for _,suffix in ipairs(C.bearingGroups[n]) do
   local rotor=rotorProfile[suffix];local axis=rotor.axis;local mount=rotor.mount
   local thrust
   if rows then
    local row=rows['ship_propeller_bearing_'..suffix]
    if row and A.finite(row.thrust) and A.finite(row.rotation) then
     -- Native thrust is opposite the mounted bearing's outward normal.
     local normal=axis==2 and (mount[2]>13 and 1 or -1) or axis==1 and (mount[1]>0 and 1 or -1) or -1
     thrust=-normal*row.thrust
    end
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
-- actual bearing frame; conversion to body axes uses the surveyed mount.
-- Predict raw API force, not pressure/airflow-adjusted applied force.
-- The input ticks are simulation ticks, never a wall-clock duration.
function M.rotorResponse(kind,initial,target,ticks)
 local sails=C.rotorSailPower[kind]
 if not sails or not A.finite(initial) or not A.finite(target) or not A.finite(ticks) or ticks<0 then return nil end
 local retention=(1-.4/math.sqrt(sails))^ticks
 return target+(initial-target)*retention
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
 result.quality=#result.missing==0 and 'MODEL_SHADOW' or 'PARTIAL'
 if pose then result.wrench=M.physicalWrench(nil,pose,forecast,sourceAt) end
 return result
end

local function cap(n,op)
 if op.available and op.available[n]==false then return 0 end
 if n=='T1' then return op.sideCap or C.sideMax end
 if C.liftSign[n] then return op.liftCap or C.liftMax end
 return op.mainCap or C.mainMax
end
local function exists(n,op) return not op.available or op.available[n]~=false end
local function copy(t)
 local out={}
 for k,v in pairs(t or {}) do out[k]=v end
 return out
end
local function fitLift(d,op,reserved)
 local baseline,use,scale=M.mix(d.pitch,d.roll,d.collective,op.available,op.liftCap)
 local out=copy(reserved)
 for _,n in ipairs(lift) do if op.override[n]==nil then out[n]=baseline[n] end end
 if K.feasible(out,op.kinetic,op.override) then return out,use,scale,false end
 -- Re-solve the wrench within the shared RPM budget; do not scale the
 -- finished lift commands. Begin at a feasible point and spend remaining
 -- room by reducing weighted attitude and collective error.
 out=copy(reserved)
 for _,n in ipairs(lift) do if op.override[n]==nil then out[n]=0 end end
 local function solveWrench()
  local wc,wp,wr=0,0,0
  for i,n in ipairs(lift) do
   local asNormal=op.override[n]~=nil and baseline[n] or out[n]
   local f=M.force(math.abs(asNormal or 0))
   wc=wc+f*.25;wp=wp+f*liftAxes[i][1];wr=wr+f*liftAxes[i][2]
  end
  return wc,wp,wr
 end
 local function errorCost()
  local c,p,r=solveWrench()
  -- Allocating attitude against the actual rotor basis is deliberately
  -- more valuable than meeting the collective request during a shortfall.
  return (d.collective-c)^2+16*((d.pitch-p)^2+(d.roll-r)^2)
 end
 for _=1,5 do
  for i,n in ipairs(lift) do if exists(n,op) and op.override[n]==nil then
   local reservation=K.reservation(op.kinetic,out,n)
   local upper=math.min(cap(n,op),reservation[n] or C.liftMax)
   local c,p,r=solveWrench()
   local x,y=liftAxes[i][1],liftAxes[i][2]
   local prior=M.force(math.abs(out[n]))
   local target=prior+((d.collective-c)/4+16*((d.pitch-p)*x+(d.roll-r)*y))/2.0625
   out[n]=C.liftSign[n]*clamp(round(M.rpm(target)),0,upper)
  end end
 end
 -- Transfer budget between a pair when a coordinate is stuck against
 -- the shared ceiling. Coarse-to-fine, fixed order and bounded work.
 for _,step in ipairs({8,4,2,1}) do
  for _,from in ipairs(lift) do for _,to in ipairs(lift) do
   if from~=to and exists(from,op) and exists(to,op) and op.override[from]==nil and op.override[to]==nil
     and math.abs(out[from])>=step and math.abs(out[to])<cap(to,op) then
    local before,af,at=errorCost(),out[from],out[to]
    out[from]=af-step*C.liftSign[from]
    local affordable=K.reservation(op.kinetic,out,to)
    local upper=math.min(cap(to,op),affordable[to] or C.liftMax)
    out[to]=C.liftSign[to]*clamp(math.abs(at)+step,0,upper)
    if errorCost()>=before then out[from],out[to]=af,at end
   end
  end end
 end
 return out,use,0,true
end

local function rpmFor(n,force,low,high)
 return clamp(round(fromForce(n,force)),low,high)
end
local function mainBounds(n,op,targets)
 if op.override[n]~=nil and exists(n,op) then return op.override[n],op.override[n] end
 local r=K.reservation(op.kinetic,targets,n)
 local max=math.min(cap(n,op),r[n] or C.mainMax)
 if op.curveDrive then return C.forwardSign<0 and -max or 0,C.forwardSign<0 and 0 or max end
 return -max,max
end
local function fitMains(d,op,out)
 local yaw=(op.initialYaw or d.yaw)-signedForce('T1',out.T1)*(op.yawSide or C.alignAssistYaw)
 local common=d.forward*C.forwardSign;local diff=yaw*C.yawSign
 local lo1,hi1=mainBounds('M1',op,out);local lo2,hi2=mainBounds('M2',op,out)
 local l1,h1=signedForce('M1',lo1),signedForce('M1',hi1)
 local l2,h2=signedForce('M2',lo2),signedForce('M2',hi2)
 -- For q1=c+d and q2=c-d, choose the priority axis first, then
 -- intersect the two signed motor-force intervals for the other axis.
 if op.curveDrive then
  -- In a qualified moving curve reserve a portion of the common forward
  -- force, then satisfy differential yaw with the remaining signed budget.
  -- Both mains stay in their forward quadrant; ordinary yaw feedback may
  -- not consume all the translation authority. Large tracking errors and
  -- emergency braking use the existing unrestricted priority branches.
  local minCommon=clamp(common*.55,(l1+l2)*.5,(h1+h2)*.5)
  if C.forwardSign<0 then h1=math.min(h1,0);h2=math.min(h2,0)
   diff=clamp(diff,math.max((l1-h2)*.5,minCommon-h2,l1-minCommon),math.min((h1-l2)*.5,h1-minCommon,minCommon-l2))
   common=clamp(common,math.max(l1-diff,l2+diff),math.min(h1-diff,h2+diff,minCommon))
  else
   diff=clamp(diff,math.max((l1-h2)*.5,l1-minCommon,minCommon-h2),math.min((h1-l2)*.5,h1-minCommon,minCommon-l2))
   common=clamp(common,math.max(l1-diff,l2+diff,minCommon),math.min(h1-diff,h2+diff))
  end
 elseif op.brakeFirst then
  common=clamp(common,(l1+l2)*.5,(h1+h2)*.5)
  diff=clamp(diff,math.max(l1-common,common-h2),math.min(h1-common,common-l2))
 else
  diff=clamp(diff,(l1-h2)*.5,(h1-l2)*.5)
  common=clamp(common,math.max(l1-diff,l2+diff),math.min(h1-diff,h2+diff))
 end
 local want1,want2=rpmFor('M1',common+diff,lo1,hi1),rpmFor('M2',common-diff,lo2,hi2)
 out.M1,out.M2=want1,want2
 if K.feasible(out,op.kinetic,op.override) then return false end
 -- Both mains may have separately fitted inside the same remaining
 -- network room. Optimize against a joint reservation, not late clipping.
 out.M1,out.M2=op.override.M1,op.override.M2
 local best1,best2,bestPrimary,bestSecond=0,0,math.huge,math.huge
 local bestFloor=math.huge
 local seen={}
 local function trial(x)
  if seen[x] then return end
  seen[x]=true
  out.M1=x;out.M2=op.override.M2
  local l,h=mainBounds('M2',op,out)
  local a=signedForce('M1',x)
  local targetSecond=op.brakeFirst and (2*d.forward*C.forwardSign-a) or (a-2*yaw*C.yawSign)
  if op.curveDrive then
   local floor=2*.55*d.forward-a*C.forwardSign
   if C.forwardSign<0 then targetSecond=math.min(targetSecond,-floor)
   else targetSecond=math.max(targetSecond,floor) end
  end
  local y=rpmFor('M2',targetSecond,l,h)
  out.M2=y
  if not K.feasible(out,op.kinetic,op.override) then return end
  local b=signedForce('M2',y);local ec=math.abs((a+b)*.5*C.forwardSign-d.forward)
  local ey=math.abs((a-b)*.5*C.yawSign-yaw)
  local p,q=ey,ec
  if op.brakeFirst then p,q=ec,ey end
  local floor=op.curveDrive and math.max(0,.55*d.forward-(a+b)*.5*C.forwardSign) or 0
  if floor<bestFloor-1e-8 or math.abs(floor-bestFloor)<1e-8 and
    (p<bestPrimary-1e-8 or math.abs(p-bestPrimary)<1e-8 and q<bestSecond) then
   best1,best2,bestPrimary,bestSecond,bestFloor=x,y,p,q,floor
  end
 end
 for j=0,16 do trial(round(lo1+(hi1-lo1)*j/16)) end
 trial(want1);trial(clamp(0,lo1,hi1))
 for _,step in ipairs({8,4,2,1}) do
  local center=best1
  trial(clamp(center-step,lo1,hi1));trial(clamp(center+step,lo1,hi1))
 end
 out.M1,out.M2=best1,best2
 return true
end

function M.allocate(d,op)
 op.override=op.override or {};op.yawSide=M.sideYawCoefficient(op.pose)
 local fixed={}
 for _,n in ipairs(names) do if op.override[n]~=nil and exists(n,op) then fixed[n]=op.override[n] end end
 op.override=fixed
 op.curveDrive=op.curveDrive and not op.brakeFirst and not next(fixed) and d.forward>0 and exists('M1',op) and exists('M2',op) or false
 local out,use,scale,limited
 if op.liftFeedforward and (not op.kinetic or not next(op.kinetic)) then out=copy(fixed)
 else out,use,scale,limited=fitLift(d,op,fixed) end
 local predicted=K.reservation(op.kinetic,out,'T1')
 local sideMax=math.min(cap('T1',op),predicted.T1 or C.sideMax)
 local wantSide=round(fromForce('T1',d.side*C.sideSign))
 out.T1=fixed.T1 or clamp(wantSide,-sideMax,sideMax)
 limited=limited or (predicted.T1 and math.abs(wantSide)>predicted.T1) or false
 local mainsLimited=fitMains(d,op,out)
 limited=limited or mainsLimited
 local assistRPM
 if op.assistRPM and fixed.T1==nil and wantSide==0 and out.T1==0 then
  local w=M.wrench(out,false,op.yawSide)
  local remaining=d.yaw-w.yaw
  if remaining*d.yaw>0 and remaining*w.yaw>=0 then
   local room=K.reservation(op.kinetic,out,'T1')
   local upper=math.min(cap('T1',op),room.T1 or C.sideMax,math.floor(op.assistRPM))
   -- Supplemental T1 fills an outstanding yaw demand. It never replaces
   -- differential main moment, drives against a side request, or overshoots.
   assistRPM=sign(remaining)*math.min(upper,math.floor(math.abs(fromForce('T1',remaining/op.yawSide))))
   if assistRPM~=0 then out.T1=assistRPM end
  end
 end
 local requested=copy(d)
 if op.liftFeedforward then
  local p,r=op.liftFeedforward(out)
  requested.pitch,requested.roll=p,r
  local held=copy(fixed)
  held.M1,held.M2,held.T1=out.M1,out.M2,out.T1
  local liftLimited
  out,use,scale,liftLimited=fitLift(requested,op,held)
  -- The second lift allocation must not sacrifice its attitude authority
  -- for a previously reserved normal-drive command. Retry only on budget
  -- pressure; the ordinary unconstrained calibrated path is unchanged.
  if liftLimited and op.kinetic then
   local desired=copy(held);local best,bestUse,bestScale=out,use,scale
   local function score(candidate,pitch,roll)
    local w=M.wrench(candidate);return 16*((pitch-w.pitch)^2+(roll-w.roll)^2)+(op.brakeFirst and 0 or (d.collective-w.collective)^2)
   end
   local cost=score(out,p,r)
   for _,fraction in ipairs({.75,.5,.25,0}) do
    local reduced=copy(fixed)
    for _,n in ipairs({'M1','M2','T1'}) do if fixed[n]==nil then reduced[n]=round(desired[n]*fraction) end end
    local rp,rr=op.liftFeedforward(reduced)
    local request=copy(d);request.pitch,request.roll=rp,rr
    local nextOut,u,sc,cut=fitLift(request,op,reduced)
    local nextCost=score(nextOut,rp,rr)
    if nextCost<cost-1e-8 then best,bestUse,bestScale,cost=nextOut,u,sc,nextCost end
    if not cut and nextCost<=cost+1e-8 then break end
   end
   out,use,scale=best,bestUse,bestScale
   requested.pitch,requested.roll=op.liftFeedforward(out)
   if out.T1~=desired.T1 then assistRPM=nil end
  end
  limited=limited or liftLimited
 end
 local actual=M.wrench(out,false,op.yawSide)
 local residual,unavailable={},{}
 for _,k in ipairs({'forward','side','yaw','pitch','roll','collective'}) do residual[k]=requested[k]-actual[k] end
 for _,n in ipairs(names) do if not exists(n,op) then unavailable[#unavailable+1]=n end end
 local liftInfeasible=math.abs(residual.pitch)+math.abs(residual.roll)+math.abs(residual.collective)>1
 local infeasible=#unavailable>0 or liftInfeasible or math.abs(residual.forward)+math.abs(residual.side)+math.abs(residual.yaw)>.01
 local diag={version=1,units='normalized-force-proxy',priority=op.brakeFirst and 'emergency-braking-then-yaw' or op.curveDrive and 'qualified-curve-forward-reserve' or 'yaw-then-drive',
  requested=requested,achieved=actual,residual=residual,limits={main=op.mainCap,side=op.sideCap,kinetic=limited or nil},
  infeasible=infeasible,motors=copy(out),unavailable=unavailable,assistRPM=assistRPM and assistRPM~=0 and assistRPM or nil,
  lift={pitchResidual=residual.pitch,rollResidual=residual.roll,collectiveResidual=residual.collective,infeasible=liftInfeasible},utilization=use,liftScale=scale}
 if op.pose then diag.physical=M.physicalWrench(out,op.pose);diag.observedPhysical=op.observedPhysical;diag.sideYawCoefficient=op.yawSide;diag.physicalModelVersion=1 end
 return out,diag
end
return M
