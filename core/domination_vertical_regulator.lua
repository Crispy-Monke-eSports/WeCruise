-- Vertical velocity ramp and collective integral; lift mixer retains allocation authority.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local V=require('domination_vertical');local Mix=require('domination_mixer');local force=Mix.force;local M={}
function M.step(f,s,g,health,dt,p,r)
 local verticalTarget=V.goal(s,g)
 local desiredV=V.ramp(f.desiredV or 0,verticalTarget,dt);f.desiredV=desiredV
 local eV=desiredV-s.vyWorld
 local collective=force(C.liftNeutral);local trimBefore=f.vTrim;local rampActive=g and g.y~=nil
 if g and g.y then
  collective=clamp(collective+C.verticalKp*eV+f.vTrim,force(C.liftLow),force(C.liftHigh))
 else f.vTrim=0 end
 local out,use,scale,actual=Mix.mix(p,r,collective)
 if g and g.y and not health.gyroFault then
  -- Integrate only if the allocator delivered the requested collective and the integrator can help.
  local raw=force(C.liftNeutral)+C.verticalKp*eV+f.vTrim
  if math.abs(eV)>0.03 and (math.abs(actual-raw)<0.1 or (raw-actual)*eV<0) then
   f.vTrim=clamp(f.vTrim+C.verticalKi*eV*dt,-C.verticalTrimMax,C.verticalTrimMax)
  end
 end
 return verticalTarget,desiredV,eV,collective,out,use,scale,actual,{active=not not rampActive,neutralForce=force(C.liftNeutral),p=rampActive and C.verticalKp*eV or 0,i=rampActive and trimBefore or 0,trimDelta=f.vTrim-trimBefore,requestedForce=collective,initialAllocatedForce=actual,initialScale=scale}
end
return M
