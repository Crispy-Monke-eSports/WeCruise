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

local function coefficient(n,rpm)
 local effect=C.motorEffect[n]
 local k=effect and effect[rpm<0 and 'negative' or 'positive']
 return A.finite(k) and k>=.75 and k<=1.25 and k or 1
end
local function signedForce(n,rpm,limit,nominal)
 local k=nominal and 1 or coefficient(n,rpm)
 return (rpm<0 and -1 or 1)*(math.abs(rpm)/limit)^C.thrustExponent*k
end
function M.wrench(out,nominal)
 local f1=signedForce('M1',out.M1,C.mainMax,nominal)
 local f2=signedForce('M2',out.M2,C.mainMax,nominal)
 local side=signedForce('T1',out.T1,C.sideMax,nominal)
 return {forward=(f1+f2)*.5*C.forwardSign,side=side*C.sideSign,yaw=(f1-f2)*.5*C.yawSign+side*C.alignAssistYaw}
end
-- Analytical saturated allocation in the calibrated common/differential
-- command basis. Hold differential authority before spending the remaining
-- common headroom; T1 serves side motion unless a separate protected turn
-- goal specifically allows a small assist. Signed wrench reporting uses
-- the nonlinear RPM model and is not an SI thrust/moment measurement.
function M.horizontal(main,yaw,side,driveCap,precisionCap,strongSide,caps,available,assist,emergencyBrake)
 local wantYaw=round(yaw);local targetYaw=wantYaw
 local req={M1=main+wantYaw,M2=main-wantYaw,T1=round(side)}
 local mainCap=math.min(C.mainMax,caps and caps.main or C.mainMax)
 local sideCap=math.min(C.sideMax,caps and caps.side or C.sideMax)
 local limits=math.min(mainCap,strongSide and driveCap+math.abs(wantYaw) or math.max(driveCap,math.abs(wantYaw)))
 if precisionCap then limits=math.min(limits,strongSide and precisionCap+math.abs(wantYaw) or precisionCap) end
 if assist and sideCap>0 and (not available or available.T1~=false) then
  side=(wantYaw*C.yawSign<0 and -1 or 1)*math.min(sideCap,assist,math.abs(wantYaw))
  local yawShare=math.abs(signedForce('T1',side,C.sideMax))*C.alignAssistYaw
  local yawProxy=(math.abs(wantYaw)/C.mainMax)^C.thrustExponent
  targetYaw=round((wantYaw<0 and -1 or 1)*C.mainMax*math.max(0,yawProxy-yawShare)^(1/C.thrustExponent))
 end
 local yawRoom=emergencyBrake and math.max(0,limits-math.min(limits,math.abs(main))) or limits
 targetYaw=clamp(targetYaw,-yawRoom,yawRoom)
 local room=math.max(0,limits-math.abs(targetYaw))
 local drive=round(clamp(main,-room,room))
 local out={M1=drive+targetYaw,M2=drive-targetYaw,T1=round(clamp(side,-sideCap,sideCap))}
 -- Reasonable configured directional coefficients are an explicit
 -- offline calibration; never override the same physical RPM cap.
 for _,n in ipairs({'M1','M2','T1'}) do
  local cap=n=='T1' and sideCap or limits
  local command=out[n]
  local k=coefficient(n,command)
  if k~=1 then command=command/k^(1/C.thrustExponent) end
  out[n]=available and available[n]==false and 0 or round(clamp(command,-cap,cap))
 end
 return out,req,room,limits,sideCap
end
function M.allocation(request,out,mainCap,sideCap,available,limited,partialLift)
 local requested,achieved=M.wrench(request,true),M.wrench(out)
 local residual={}
 for _,k in ipairs({'forward','side','yaw'}) do residual[k]=requested[k]-achieved[k] end
 local unavailable={}
 for _,n in ipairs({'M1','M2','T1','S1','S2','S3','S4'}) do if available and available[n]==false then unavailable[#unavailable+1]=n end end
 return {version=1,units='normalized-force-proxy',priority='yaw-then-drive',requested=requested,achieved=achieved,residual=residual,
  limits={main=mainCap,side=sideCap,kinetic=limited or nil},infeasible=math.abs(residual.forward)+math.abs(residual.side)+math.abs(residual.yaw)>.01 or #unavailable>0,
  motors={M1=out.M1,M2=out.M2,T1=out.T1,S1=out.S1,S2=out.S2,S3=out.S3,S4=out.S4},unavailable=unavailable,lift=partialLift}
end
return M
