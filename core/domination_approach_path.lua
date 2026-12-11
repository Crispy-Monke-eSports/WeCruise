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
function B.candidates(s,d,r)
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
 local valid={}
 for _,v in ipairs(candidates) do
  local p={x=s.x,z=s.z,heading=s.heading,endX=d.x,endZ=d.z,endHeading=d.heading,radius=r,
   kinds=v.kinds,segments={v.amount[1]*r,v.amount[2]*r,v.amount[3]*r},length=v.length*r,progress=0}
  local e=B.sample(p,p.length)
  -- Endpoint verification catches degenerate or numerically unstable words.
  if norm(e.x-d.x,e.z-d.z)<.001 and math.abs(A.angle(e.heading,d.heading))<.001 then valid[#valid+1]=p end
 end
 return valid
end
function B.plan(s,d,r) local paths=B.candidates(s,d,r);return paths and paths[1] end
local function rawSample(p,distance)
 local x,z=p.x,p.z;local theta=pi/2-math.rad(p.heading)
 local left=A.clamp(distance,0,p.length);local curvature=0
 for i=1,#p.segments do
  local k=p.kinds:sub(i,i);local length=p.segments[i];local n=math.min(left,length)
  local sign=k=='L' and 1 or k=='R' and -1 or 0
  if sign==0 then x=x+n*math.cos(theta);z=z+n*math.sin(theta)
  else
   local r=sign*(p.geometryRadius or p.radius);local nextTheta=theta+n/r
   x=x+r*(math.sin(nextTheta)-math.sin(theta));z=z+r*(math.cos(theta)-math.cos(nextTheta));theta=nextTheta
  end
  left=left-n
  curvature=-sign/(p.geometryRadius or p.radius)
  if left<1e-8 and n<length-1e-8 then break end
 end
 if distance>=p.length-1e-6 then curvature=0 end
 return {x=x,z=z,heading=math.deg(pi/2-theta),curvature=curvature}
end
-- Quintic Hermite transitions match position, tangent AND curvature
-- at both ends. The parameter is nominal arc length; a sampled lower
-- metric bound is retained for conservative stopping distances.
local function coefficients(p0,p1,d0,d1,a0,a1)
 local a=a0/2;local u=p1-p0-d0-a;local v=d1-d0-2*a;local w=a1-2*a
 return {p0,d0,a,10*u-4*v+.5*w,-15*u+7*v-w,6*u-3*v+.5*w}
end
local function evaluate(c,t)
 local x=c[1]+t*(c[2]+t*(c[3]+t*(c[4]+t*(c[5]+t*c[6]))))
 local d=c[2]+t*(2*c[3]+t*(3*c[4]+t*(4*c[5]+t*5*c[6])))
 local a=2*c[3]+t*(6*c[4]+t*(12*c[5]+t*20*c[6]))
 return x,d,a
end
local function blended(v,distance)
 local t=A.clamp((distance-v.first)/(v.last-v.first),0,1)
 local x,dx,ax=evaluate(v.x,t);local z,dz,az=evaluate(v.z,t)
 local speed=norm(dx,dz)
 return {x=x,z=z,heading=math.deg(atan(dx,dz)),curvature=(dz*ax-dx*az)/math.max(1e-9,speed^3),metric=speed/(v.last-v.first)}
end
function B.sample(p,distance)
 for _,v in ipairs(p.blends or {}) do if distance>=v.first and distance<=v.last then return blended(v,distance) end end
 return rawSample(p,distance)
end
function B.smooth(p)
 local blends={};local at=0;local maxCurvature=1/p.radius;local metric=1
 for i=1,#p.segments-1 do
  at=at+p.segments[i]
  local left,right=p.kinds:sub(i,i),p.kinds:sub(i+1,i+1)
  if left~=right then
   local span=math.min(12,p.segments[i]/3,p.segments[i+1]/3)
   if span<.15 then return nil end
   local first,last=at-span,at+span
   local a,b=rawSample(p,first),rawSample(p,last)
   local h,j=math.rad(a.heading),math.rad(b.heading);local w=last-first
   local v={first=first,last=last,
    x=coefficients(a.x,b.x,w*math.sin(h),w*math.sin(j),w*w*a.curvature*math.cos(h),w*w*b.curvature*math.cos(j)),
    z=coefficients(a.z,b.z,w*math.cos(h),w*math.cos(j),-w*w*a.curvature*math.sin(h),-w*w*b.curvature*math.sin(j))}
   for n=0,32 do
    local q=blended(v,first+w*n/32)
    if not A.finite(q.curvature) or q.metric<.85 or q.metric>1.15 then return nil end
    maxCurvature=math.max(maxCurvature,math.abs(q.curvature)*1.03)
    metric=math.min(metric,q.metric*.99)
   end
   blends[#blends+1]=v
  end
 end
 local radius=1/maxCurvature
 if radius<C.approachCurveRadius-1e-6 then return nil end
 p.geometryRadius=p.radius;p.radius=radius;p.blends=blends;p.distanceScale=metric
 return p
end
-- Speed planning shares the live yaw and horizontal braking envelope.
function B.arcSpeed(radius,yawRate,maximum,mainRPM)
 -- Provisional simultaneous main demand from logged straight and turning
 -- runs. The sum reserves differential headroom; it cannot raise the
 -- established geometric/radar speed ceiling.
 local shared=.8*(mainRPM or C.mainMax)/(C.approachForwardRPMPerSpeed+math.deg(1/radius)*C.approachYawRPMPerRate)
 return math.min(maximum,C.approachCurveMaxSpeed,shared,5*(math.sqrt(1+.4*radius*yawRate)-1))
end
local function limitAt(distance,target,brake,delay)
 return math.max(target,math.sqrt((brake*delay)^2+target^2+2*brake*math.max(0,distance))-brake*delay)
end
function B.speedAt(p,distance,maximum,yawRate,brake,delay,mainRPM)
 local arc=B.arcSpeed(p.radius,yawRate,maximum,mainRPM)
 local comfort=math.min(brake,C.approachComfortDecel)
 local metric=p.distanceScale or 1
 local cap=math.min(maximum,limitAt((p.length-distance)*metric,0,comfort,delay))
 local start=0
 for i=1,#p.segments do
  local finish=start+p.segments[i]
  if finish>distance+1e-8 and p.segments[i]>1e-8 then
   local target=p.kinds:sub(i,i)=='S' and maximum or arc
   cap=math.min(cap,limitAt((start-distance)*metric,target,comfort,delay))
  end
  start=finish
 end
 for _,v in ipairs(p.blends or {}) do
  if distance<v.last then cap=math.min(cap,limitAt((v.first-distance)*metric,arc,comfort,delay)) end
 end
 return math.max(0,cap)
end
-- Estimate by forward integration over short arc-length steps, respecting
-- the backward speed envelope. No new acceleration coefficient is assumed.
function B.seconds(p,distance,speed,maximum,yawRate,brake,delay,mainRPM)
 local at=A.clamp(distance,0,p.length);local v=math.max(0,speed);local seconds=0
 while at<p.length-1e-8 do
  local ds=math.min(6,p.length-at);local cap=B.speedAt(p,at+ds,maximum,yawRate,brake,delay,mainRPM)
  local nextV=math.min(cap,math.sqrt(v*v+2*math.min(brake,C.approachComfortDecel)*ds))
  if v>cap then nextV=math.max(nextV,math.sqrt(math.max(0,v*v-2*math.min(brake,C.approachComfortDecel)*ds))) end
  seconds=seconds+2*ds/math.max(.05,v+nextV);v=nextV;at=at+ds
 end
 return seconds+v/brake
end
-- Finish the turn before the destination. A straight final leg provides
-- time to unwind yaw and correct cross-track drift before capture.
function B.terminalCandidates(s,d,r,straight,lead)
 lead=math.max(8,lead or 0)
 local startHeading=math.rad(s.heading)
 local start={x=s.x+lead*math.sin(startHeading),z=s.z+lead*math.cos(startHeading),heading=s.heading}
 local h=math.rad(d.heading)
 local entry={x=d.x-straight*math.sin(h),z=d.z-straight*math.cos(h),heading=d.heading}
 local paths=B.candidates(start,entry,r) or {};local valid={}
 for _,p in ipairs(paths) do
  p.turnEnd=p.length;p.finalStraight=straight;p.kinds=p.kinds..'S';p.segments[4]=straight;p.length=p.length+straight
  p.endX,p.endZ=d.x,d.z
  if lead>0 then
   p.kinds='S'..p.kinds;table.insert(p.segments,1,lead);p.length=p.length+lead;p.turnEnd=p.turnEnd+lead;p.x,p.z=s.x,s.z;p.entryStraight=lead
  end
  -- Remove zero-length words and merge adjacent straights before smoothing.
  local kinds,segments='',{}
  for i,len in ipairs(p.segments) do if len>1e-6 then
   local kind=p.kinds:sub(i,i)
   if kinds:sub(-1)==kind then segments[#segments]=segments[#segments]+len else kinds=kinds..kind;segments[#segments+1]=len end
  end end
  p.kinds,p.segments=kinds,segments
  local smooth=B.smooth(p)
  if smooth then valid[#valid+1]=smooth end
 end
 return valid
end
function B.choose(s,d,options)
 local distance=norm(d.x-s.x,d.z-s.z);local best
 if options.brake<=.01 or options.yawRate<=.005 then return nil end
 for _,radius in ipairs(options.radii) do
  for _,lead in ipairs(options.leads or {0}) do
  for _,p in ipairs(B.terminalCandidates(s,d,radius,options.finalStraight or C.approachFinalStraight,lead)) do
   if p.length<=distance*C.approachCurveMaxRatio then
    local horizontal=B.seconds(p,0,s.speed,options.maximum,options.yawRate,options.brake,options.delay,options.mainRPM)
    -- A tight arc spends shared main motor authority on yaw. Penalize
    -- prolonged high yaw demand and short transitions rather than assuming
    -- independent longitudinal and rotational actuators.
    local arc=0;for i,k in ipairs(p.segments) do if p.kinds:sub(i,i)~='S' then arc=arc+k end end
    local turnSpeed=B.arcSpeed(p.radius,options.yawRate,options.maximum,options.mainRPM)
    local share=math.min(1,math.deg(turnSpeed/p.radius)*C.yawKd/C.mainMax)
    local coupling=arc/math.max(.1,turnSpeed)*share*.7
    local estimate=math.max(horizontal+coupling,options.verticalSeconds or 0)+options.finalSeconds
    local entryCap=B.speedAt(p,0,options.maximum,options.yawRate,options.brake,options.delay,options.mainRPM)
    local lostEntry=math.max(0,s.speed-entryCap)
    -- Explicit comfort preference: avoid a tight turn which throws away
    -- existing momentum, even if its geometric length is shorter.
    local score=estimate+lostEntry*12+math.max(0,math.min(3.2,options.maximum)-turnSpeed)*22
    p.couplingSeconds=coupling;p.arcSpeed=turnSpeed;p.entrySpeed=entryCap;p.selectionScore=score
    if not best or score<best.selectionScore-1e-6 or math.abs(score-best.selectionScore)<=1e-6 and horizontal<best.horizontalSeconds then
     p.estimatedSeconds=estimate;p.horizontalSeconds=horizontal;p.directSeconds=options.directSeconds;best=p
    end
   end
  end
  end
 end
 return best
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
 local lookahead=math.max(C.approachCurveLookahead,(s.speed or 0)*5)
 local ahead=B.sample(p,math.min(p.length,p.progress+lookahead))
 local dx,dz=ahead.x-s.x,ahead.z-s.z
 local chordX,chordZ=ahead.x-here.x,ahead.z-here.z
 local heading=here.heading
 if norm(dx,dz)>.1 and norm(chordX,chordZ)>.1 then
  -- Fixed spatial denominator avoids singular bearing near the endpoint.
  local h=math.rad(here.heading)
  local cross=(here.x-s.x)*math.cos(h)-(here.z-s.z)*math.sin(h)
  local correction=math.deg(atan(cross,lookahead))
  heading=heading+A.clamp(correction,-12,12)
 end
 local weight=A.clamp(remain/math.max(8,lookahead),0,1)
 if p.finalStraight and p.progress>=p.turnEnd then heading=p.endHeading+A.angle(heading,p.endHeading)*weight end
 -- Blend the rate feedforward across each geometric junction. The path
 -- itself remains exact Dubins geometry; this is a bounded command blend.
 local span=math.max(3,(s.speed or 0)*3);local curvature=here.curvature
 if not p.blends then
  curvature=0;for i=-2,2 do curvature=curvature+B.sample(p,p.progress+i*span/2).curvature/5 end
 end
 if p.turnEnd and p.progress>=p.turnEnd+span then curvature=0 end
 return {x=ahead.x,z=ahead.z,heading=heading,remaining=remain*(p.distanceScale or 1),crossTrack=score,curvature=curvature,finalStraight=p.turnEnd and p.progress>=p.turnEnd or nil}
end
-- Persistent route contract. Geometry lives in the two compatibility slots
-- (never duplicate a spline in the recorder). This is their sole owner
-- for ordinary planned legs. Phases become a projection, not plan identity.
local slot={DEPARTURE='departCurve',TERMINAL='approachCurve'}
function B.route(m,s)
 if not m.dest then m.routeV2=nil;return nil end
 local d=m.dest;local route=m.routeV2
 if not route or route.destination.x~=d.x or route.destination.z~=d.z
  or route.destination.heading~=m.arrivalHeading or route.destination.clearance~=d.clearance then
  local dx,dz=d.x-s.x,d.z-s.z
  local length=norm(dx,dz);local bearing=length>.1 and math.deg(atan(dx,dz)) or s.heading
  local leg=math.min(length*.75,400,math.max(240,length*.4))
  local h=math.rad(bearing)
  local revision=route and route.revision+1 or 1
  if route then m.departCurve=nil;m.approachCurve=nil;m.approachExecution=nil;m.departCurveStarted=nil end
  route={version=2,id=tostring(m.flightId or m.started or s.time)..':'..revision,revision=revision,legRevision=0,
   origin={x=s.x,y=s.y,z=s.z},destination={x=d.x,z=d.z,heading=m.arrivalHeading,clearance=d.clearance},
   bearing=bearing,directLength=length,joining={x=s.x+leg*math.sin(h),z=s.z+leg*math.cos(h),heading=bearing},
   stage='CLEARANCE',execution='PLANNED'}
  m.routeV2=route
 end
 return route
end
function B.joinTarget(m,s,course,dist)
 local route=B.route(m,s)
 local join=route.joining;local remaining=norm(join.x-s.x,join.z-s.z)
 if remaining>=C.approachFinalStraight+20 and math.abs(A.angle(course,join.heading))<=5
  and math.abs(A.angle(math.deg(atan(join.x-s.x,join.z-s.z)),course))<=20 then return join end
 local h=math.rad(course);local leg=math.min(dist*.75,400,math.max(240,dist*.4))
 route.joining={x=s.x+leg*math.sin(h),z=s.z+leg*math.cos(h),heading=course}
 return route.joining
end
function B.installLeg(m,s,kind,plan)
 local route=B.route(m,s)
 assert(slot[kind] and route and plan,'Invalid route leg')
 for k,n in pairs(slot) do if k~=kind then m[n]=nil end end
 route.legRevision=route.legRevision+1;route.legKind=kind;route.execution='PLANNED';route.legReason=nil
 plan.routeLegRevision=route.legRevision;plan.routeId=route.id
 m[slot[kind]]=plan
 return plan
end
function B.releaseLeg(m,kind,reason)
 m[slot[kind]]=nil
 local route=m.routeV2
 if route and route.legKind==kind then route.legKind=nil;route.legReason=reason;route.execution='TRANSITION' end
end
function B.reference(p,q,s,cap,yaw,brake,delay,main)
 local speed=B.speedAt(p,p.progress,cap,yaw,brake,delay,main)
 speed=speed*A.clamp(1-math.max(0,q.crossTrack-2)/C.approachCurveMaxError,.4,1)
 return {speed=speed,heading=q.heading,yawRate=math.deg(q.curvature*speed),remaining=q.remaining,progress=p.progress}
end
function B.describeRoute(m,s,g)
 local route=B.route(m,s);if not route then return nil end
 local active=m.departCurve or m.approachCurve
 if active and active.routeId==route.id then
  route.legKind=m.departCurve and 'DEPARTURE' or 'TERMINAL'
  route.legProgress=active.progress;route.legLength=active.length
  route.remaining=math.max(0,active.length-active.progress)+norm(active.endX-m.dest.x,active.endZ-m.dest.z)
 else
  route.legKind=nil;route.legProgress=nil;route.legLength=nil
  route.remaining=norm(m.dest.x-s.x,m.dest.z-s.z)
 end
 route.stage=route.legKind or (m.phase=='DEPART' and 'CLEARANCE' or m.phase=='ALIGN' and 'CAPTURE'
  or m.phase=='DESCEND' and 'LANDING' or m.phase=='ARRIVED' and 'ARRIVED' or 'TRANSIT')
 route.execution=g and (g.radarHold and 'SAFETY_RESTRICTED' or g.brakeOnly and 'SERVICE_STOP' or g.travel and 'TRACKING' or 'SETTLING') or 'IDLE'
 if g then g.routeId=route.id;g.routeLegRevision=route.legRevision;g.routeStage=route.stage end
 return route
end

return B
