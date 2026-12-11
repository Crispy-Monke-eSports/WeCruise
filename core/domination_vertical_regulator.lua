-- Vertical velocity ramp and collective integral; lift mixer retains allocation authority.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local P=require('domination_performance');local V=require('domination_vertical');local Mix=require('domination_mixer');local force=Mix.force;local M={}
function M.step(f,s,g,health,dt,p,r)
 local verticalTarget=V.goal(s,g)
 local desiredV,acceleration=V.reference(f.desiredV,f.desiredAccel,verticalTarget,dt,g and (g.transitDescent or g.curveClimb or g.verticalCoordinated and not g.recovery and not g.seaRecovery))
 f.desiredV=desiredV;f.desiredAccel=acceleration
 local eV=desiredV-s.vyWorld
 local collective=force(C.liftNeutral);local trimBefore=f.vTrim;local rampActive=g and g.y~=nil
 local liftCeiling=C.liftHigh;local recovery=0
 -- The ten-second power cut produced 5.276 b/s sink; FULL_LIFT showed
 -- additional authority above the 56-RPM ordinary collective limit.
 -- Use the reserve only to arrest an excessive sink, never for normal
 -- climb/cruise. The mixer still prioritizes attitude and motor bounds.
 if g and g.y and not health.gyroFault and not g.radarClimbBlocked and
   s.vyWorld<=-C.liftRecoverySink and eV>C.liftRecoveryError then
  recovery=clamp((eV-C.liftRecoveryError)/(C.liftRecoveryFullError-C.liftRecoveryError),0,1)
  liftCeiling=C.liftHigh+(C.liftMax-C.liftHigh)*recovery
 end
 local raw=collective+C.verticalKp*eV+f.vTrim
 local compensation=0
 local up=P.upProjection(s)
 -- Keep calibrated level/cruise behavior; at extreme angles allocate
 -- attitude first and never divide by an almost-horizontal lift axis.
 if g and g.y and not health.gyroFault and not g.radarClimbBlocked and up and up>=.72 and up<.999
  and raw>=force(C.liftNeutral) then
  local reserve=P.lift(s)
  if reserve and reserve.headroom>0 then
   compensation=math.min(raw*(1/up-1),force(C.liftHigh)*.12)
  end
 end
 local attitudeCritical=up and up<.72
 if g and g.y then
  local forceLimit=force(liftCeiling)
  if attitudeCritical then forceLimit=force(up<=.10 and C.liftLow or C.liftNeutral) end
  collective=clamp(raw+compensation,force(C.liftLow),forceLimit)
 else f.vTrim=0 end
 local out,use,scale,actual=Mix.mix(p,r,collective)
 if g and g.y and not health.gyroFault and not attitudeCritical then
  -- Integrate only if the allocator delivered the requested collective and the integrator can help.
  raw=raw+compensation
  if math.abs(eV)>0.03 and (math.abs(actual-raw)<0.1 or (raw-actual)*eV<0) then
   f.vTrim=clamp(f.vTrim+C.verticalKi*eV*dt,-C.verticalTrimMax,C.verticalTrimMax)
  end
 end
 return verticalTarget,desiredV,eV,collective,out,use,scale,actual,{active=not not rampActive,referenceAcceleration=acceleration,neutralForce=force(C.liftNeutral),p=rampActive and C.verticalKp*eV or 0,i=rampActive and trimBefore or 0,trimDelta=f.vTrim-trimBefore,requestedForce=collective,liftCeiling=liftCeiling,liftRecovery=recovery,tiltCompensation=compensation>0 and compensation or nil,initialAllocatedForce=actual,initialScale=scale}
end
return M
