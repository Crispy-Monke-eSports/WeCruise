-- Bounded-curvature, forward-only terminal path in X/Z. Pure geometry:
-- no radar authority, no writes, and no assertion that unsensed space is free.
local A=require('domination_math');local C=require('domination_config');local B={}
local pi=math.pi;local tau=2*pi
local function mod(x)return x%tau end
local function atan(y,x)return math.atan2(y,x) end
local function norm(x,z)return A.norm(x,z) end
local function add(t,k,a,b,c)
 if a and b and c then t[#t+1]={kinds=k,amount={a,b,c},length=a+b+c} end
end
-- All six Dubins words. Angles use ordinary mathematical orientation,
-- converted at the API boundary to Minecraft heading (+Z zero, +X 90).
function B.plan(s,d,r)
 if not A.finite(r) or r<=0 then return nil end
 local dx,dz=d.x-s.x,d.z-s.z
 local distance=norm(dx,dz);if distance<1 then return nil end
 local theta=atan(dz,dx);local alpha=mod(pi/2-math.rad(s.heading)-theta)
 local beta=mod(pi/2-math.rad(d.heading)-theta);local q=distance/r
 local sa,sb,ca,cb=math.sin(alpha),math.sin(beta),math.cos(alpha),math.cos(beta)
 local c=math.cos(alpha-beta);local candidates={}
 local p2=2+q*q-2*c+2*q*(sa-sb)
 if p2>=0 then local t=atan(cb-ca,q+sa-sb);add(candidates,'LSL',mod(-alpha+t),math.sqrt(p2),mod(beta-t)) end
 p2=2+q*q-2*c+2*q*(sb-sa)
 if p2>=0 then local t=atan(ca-cb,q-sa+sb);add(candidates,'RSR',mod(alpha-t),math.sqrt(p2),mod(-beta+t)) end
 p2=-2+q*q+2*c+2*q*(sa+sb)
 if p2>=0 then local p=math.sqrt(p2);local t=atan(-ca-cb,q+sa+sb)-atan(-2,p);add(candidates,'LSR',mod(-alpha+t),p,mod(-beta+t)) end
 p2=q*q-2+2*c-2*q*(sa+sb)
 if p2>=0 then local p=math.sqrt(p2);local t=atan(ca+cb,q-sa-sb)-atan(2,p);add(candidates,'RSL',mod(alpha-t),p,mod(beta-t)) end
 local v=(6-q*q+2*c+2*q*(sa-sb))/8
 if math.abs(v)<=1 then local p=mod(tau-math.acos(v));local t=mod(alpha-atan(ca-cb,q-sa+sb)+p/2);add(candidates,'RLR',t,p,mod(alpha-beta-t+p)) end
 v=(6-q*q+2*c+2*q*(-sa+sb))/8
 if math.abs(v)<=1 then local p=mod(tau-math.acos(v));local t=mod(-alpha-atan(ca-cb,q+sa-sb)+p/2);add(candidates,'LRL',t,p,mod(beta-alpha-t+p)) end
 table.sort(candidates,function(a,b)return a.length<b.length end)
 for _,v in ipairs(candidates) do
  local p={x=s.x,z=s.z,heading=s.heading,endX=d.x,endZ=d.z,endHeading=d.heading,radius=r,
   kinds=v.kinds,segments={v.amount[1]*r,v.amount[2]*r,v.amount[3]*r},length=v.length*r,progress=0}
  local e=B.sample(p,p.length)
  -- Endpoint verification catches degenerate or numerically unstable words.
  if norm(e.x-d.x,e.z-d.z)<.001 and math.abs(A.angle(e.heading,d.heading))<.001 then return p end
 end
end
function B.sample(p,distance)
 local x,z=p.x,p.z;local theta=pi/2-math.rad(p.heading)
 local left=A.clamp(distance,0,p.length);local curvature=0
 for i=1,3 do
  local k=p.kinds:sub(i,i);local length=p.segments[i];local n=math.min(left,length)
  local sign=k=='L' and 1 or k=='R' and -1 or 0
  if sign==0 then x=x+n*math.cos(theta);z=z+n*math.sin(theta)
  else
   local r=sign*p.radius;local nextTheta=theta+n/r
   x=x+r*(math.sin(nextTheta)-math.sin(theta));z=z+r*(math.cos(theta)-math.cos(nextTheta));theta=nextTheta
  end
  left=left-n
  curvature=-sign/p.radius
  if left<1e-8 and n<length-1e-8 then break end
 end
 if distance>=p.length-1e-6 then curvature=0 end
 return {x=x,z=z,heading=math.deg(pi/2-theta),curvature=curvature}
end
function B.track(p,s)
 -- Local, monotonic path projection: do not jump to a later segment at a
 -- self-near loop or when the ship drifts past the terminal point.
 local first=math.max(0,p.progress-2)
 local last=math.min(p.length,p.progress+math.max(8,(s.speed or 0)*3+5))
 local closest,score=p.progress,math.huge
 local function consider(v)
  local a=B.sample(p,v);local d=norm(a.x-s.x,a.z-s.z)
  if d<score then score=d;closest=v end
 end
 for v=first,last,.5 do consider(v) end;consider(last)
 p.progress=math.max(p.progress,closest)
 local here=B.sample(p,p.progress);local remain=p.length-p.progress
 local ahead=B.sample(p,math.min(p.length,p.progress+C.approachCurveLookahead))
 local dx,dz=ahead.x-s.x,ahead.z-s.z
 local chordX,chordZ=ahead.x-here.x,ahead.z-here.z
 local heading=here.heading
 if norm(dx,dz)>.1 and norm(chordX,chordZ)>.1 then
  local correction=A.angle(math.deg(atan(dx,dz)),math.deg(atan(chordX,chordZ)))
  heading=heading+A.clamp(correction,-20,20)
 end
 if remain<2 then heading=p.endHeading end
 return {x=ahead.x,z=ahead.z,heading=heading,remaining=remain,crossTrack=score,curvature=here.curvature}
end
return B
