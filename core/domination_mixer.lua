-- Pure lift force conversion and actuator allocation.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local M={}
function M.force(r) return C.liftMax*(r/C.liftMax)^C.thrustExponent end
function M.rpm(f) return C.liftMax*(math.max(0,f)/C.liftMax)^(1/C.thrustExponent) end
local lo,hi=M.force(C.liftMin),M.force(C.liftMax)
M.capacity=(hi-lo)/2
-- Allocate attitude first. Shift collective before sacrificing pitch/roll authority.
function M.mix(p,r,collective)
 local demand=math.abs(p)+math.abs(r)
 local maxDemand=(hi-lo)/2
 local scale=demand>maxDemand and maxDemand/demand or 1
 p,r=p*scale,r*scale;local span=math.abs(p)+math.abs(r)
 local c=clamp(collective,lo+span,hi-span)
 local vals={S1=c-p+r,S2=c-p-r,S3=c+p+r,S4=c+p-r}
 local out={};for name,v in pairs(vals) do out[name]=C.liftSign[name]*clamp(round(M.rpm(v)),C.liftMin,C.liftMax) end
 return out,span/maxDemand,scale,c
end
return M
