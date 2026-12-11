-- Attitude demand and trim; mutable state belongs to the controller instance.
local A=require('domination_math');local C=require('domination_config')
local clamp,round,slew=A.clamp,A.round,A.slew
local Mix=require('domination_mixer');local M={}
local function headingTo(s,g,f)
 if not g then return f.holdHeading end
 if g.curvedApproach then f.precision=false;return g.heading end
 local dx,dz=g.x-s.x,g.z-s.z
 local d=A.norm(dx,dz)
 if d<10 then f.precision=true elseif d>18 then f.precision=false end
 return g.travel and not g.avoidance and not f.precision and d>0.1 and math.deg(math.atan2(dx,dz)) or g.heading
end
local function trim(old,error,rate,output,capacity,k,dt)
 -- Retain learned bias at zero error. Integrate only toward available authority.
 if math.abs(error)<0.04 and math.abs(rate)<0.08 then return old end
 if math.abs(output)<capacity or output*error>0 then return clamp(old-k*error*dt,-C.trimMax,C.trimMax) end
 return old
end
function M.step(f,s,g,health,dt)
 local heading=headingTo(s,g,f) or s.heading
 -- q^-1 * desired level heading: local shortest-path quaternion error.
 local h=math.rad(heading)/2
 local qGoal={w=math.cos(h),x=0,y=math.sin(h),z=0}
 -- Tilt error independent of heading: align body up to world up. Avoid coupling yaw error into pitch/roll.
 local ux,uy,uz=A.rot(A.conj(s.q),0,1,0)
 local n=A.norm(ux,uz);local tilt=math.deg(math.atan2(n,uy))
 local pe,re=0,0
 if n>1e-8 then pe=-uz/n*tilt;re=ux/n*tilt elseif uy<0 then pe=180 end
 local _,ye,_=A.rotation(A.mul(A.conj(s.q),qGoal))
 -- Near level ye is signed desired yaw; at large tilt use heading error and limit yaw.
 local err=s.tilt<15 and ye or A.angle(heading,s.heading)
 -- At the ambiguous +/-180 boundary keep the chosen turn direction rather than chatter.
 if g and g.alignTurn and math.abs(err)>170 then
  f.turnDirection=f.turnDirection or (err<0 and -1 or 1)
  if err*f.turnDirection<0 then err=f.turnDirection*(360-math.abs(err)) end
 else f.turnDirection=nil end
 local pressure=s.pressure and clamp(C.pressureReference/math.max(s.pressure,C.pressureMin),0.7,2) or 1
 local kp,kd=C.pitch.kp,C.pitch.kd
 local rp,rd=C.roll.kp,C.roll.kd
 local forward=(f.appliedMain or f.main)*C.forwardSign/C.mainMax;local side=f.side*C.sideSign/C.sideMax
 local ff=C.feedforward
 local pitchTrim,rollTrim=f.pTrim,f.rTrim
 local p=(-kp*pe-kd*s.pitchRate+f.pTrim+ff.pitchMain*forward+ff.pitchSide*side)*pressure
 local r=(-rp*re-rd*s.rollRate+f.rTrim+ff.rollMain*forward+ff.rollSide*side)*pressure
 local capacity=Mix.capacity
 local spare=math.max(0,capacity-math.abs(r));local spareR=math.max(0,capacity-math.abs(p))
 if not health.gyroFault then
  f.pTrim=trim(f.pTrim,pe,s.pitchRate,p,spare,C.pitch.ki,dt)
  f.rTrim=trim(f.rTrim,re,s.rollRate,r,spareR,C.roll.ki,dt)
 end
 return heading,err,pressure,forward,side,p,r,{pitchError=pe,rollError=re,pitchP=-kp*pe,pitchD=-kd*s.pitchRate,pitchI=pitchTrim,rollP=-rp*re,rollD=-rd*s.rollRate,rollI=rollTrim,pitchFF=ff.pitchMain*forward+ff.pitchSide*side,rollFF=ff.rollMain*forward+ff.rollSide*side,pitchTrimDelta=f.pTrim-pitchTrim,rollTrimDelta=f.rTrim-rollTrim}
end
return M
