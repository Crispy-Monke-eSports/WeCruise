package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.cruiseY=226;local Z=require('domination_balloons');local A=require('domination_math')
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0
local function check(x,msg)assert(x,msg);n=n+1 end
local function near(a,b,tol)return math.abs(a-b)<(tol or 1e-6) end
local function sum(v)local t=0;for _,k in ipairs(Z.order)do t=t+v[k] end;return t end
local function stateFor(total,trim,reserve)
 local v=Z.allocateIndependent(total,trim or 0,reserve or 0);local st={totalTarget=sum(v),zones={}}
 for _,k in ipairs(Z.order)do st.zones[k]={commanded=v[k],volume=v[k]} end;return st
end
local function checkAllocation(total,request,reserve)
 local v,t,cut,e,m,ce,cm=Z.allocateIndependent(total,request,reserve)
 local clamped=A.clamp(total,0,Z.capacity);local demanded=math.min(math.abs(request),C.gasPitchMax)
 check(near(sum(v),clamped-cut,1e-5),'volume conserved minus explicitly authorized cut')
 check(cut>=-1e-7 and cut<=2*math.min(reserve,C.gasReservePerEnd)+1e-6,'single shared reserve budget')
 check(near(t,e+C.gasMidLever*m) and near(e,(v.AFT-v.FORE)/2) and near(m,(v.MID_B-v.MID_A)/2),'equivalent pitch matches four-zone volumes')
 check(math.abs(t)<=demanded+1e-6 and request*t>=-1e-6 and request*e>=-1e-6 and request*m>=-1e-6,'trim bound and polarity')
 check(math.abs(m)<=C.gasMidTrimMax+1e-6,'middle trim limit')
 check(near(ce+cm,cut/2),'reserve allocation balances')
 local base=Z.allocateIndependent(total,request,0)
 if reserve>0 then
  local _,free=Z.allocateIndependent(total,request,0)
  if near(math.abs(free),demanded,1e-5) then check(cut<1e-5,'no reserve if ordinary headroom sufficient') end
  check(math.abs(t)+1e-5>=math.abs(free),'reserve cannot reduce authority')
 end
 local rounded=Z.roundZones(v)
 check(sum(rounded)==A.round(sum(v)),'coordinated rounding preserves collective exactly')
 local actual=0
 for _,k in ipairs(Z.order)do
  check(v[k]>=-1e-6 and v[k]<=Z.zones[k].capacity+1e-6,'capacity bounds '..k)
  local tv=Z.targets(k,v[k]);local s=0;local min,max=math.huge,-math.huge
  for _,x in pairs(tv)do assert(x>=0 and x<=C.gasMax and x==math.floor(x),'burner bounds');min=math.min(min,x);max=math.max(max,x);s=s+x end
  check(math.abs(s-v[k])<=.500001 and max-min<=1,'integer distribution '..k);actual=actual+s
 end
 check(math.abs(actual-(clamped-cut))<=2.00001,'integer total rounding bounded')
 local inverse=Z.allocateIndependent(total,-request,reserve)
 check(near(v.FORE,inverse.AFT) and near(v.MID_A,inverse.MID_B),'sign-reversal symmetry')
end
for _,total in ipairs({-1,0,1,100,1000,4000,6750,10000,12000,12800,13200,13499,13500,14000})do
 for _,request in ipairs({-1000,-850,-250,-100,-1,0,1,100,250,850,1000})do
  for _,reserve in ipairs({0,50,200,500})do checkAllocation(total,request,reserve) end
 end
end
local v,t,cut,e,m=Z.allocateIndependent(10000,250,0)
check(near(t,250) and near(m,75) and near(e,225),'middle pair contributes to same equivalent pitch trim')
check(v.FORE<v.AFT and v.MID_A<v.MID_B and cut==0,'all four independently allocated')
local vv=Z.allocateIndependent(10000,-250,0);check(vv.FORE>vv.AFT and vv.MID_A>vv.MID_B,'negative pitch reverses both pairs')
local _,full,fullCut=Z.allocateIndependent(13500,250,0);check(near(full,0) and near(fullCut,0),'no trim and no lift loss at full saturation without reserve')
local _,full2,fullCut2,_,mid2=Z.allocateIndependent(13500,100,200);check(near(full2,100) and fullCut2<=400 and mid2>0,'safe reserve allows mid trim at full fill')
local _,full3,fullCut3=Z.allocateIndependent(13500,850,200);check(near(full3,200,1e-5) and near(fullCut3,400,1e-5),'at max demand prioritize efficient end lever within old reserve budget')
local _,lim=Z.allocateIndependent(13000,850,0);local _,old=Z.allocate(13000,850,0);check(lim>old,'mid pair uses otherwise unused headroom')
local st=stateFor(10000);local s={y=226,vyWorld=0,pressure=.52,tilt=0,pitchRate=0};H.pose(s);H.scan(s,80);local g={y=226,vlimit=.6,fullCruise=true};local d={collective=48,pitchDemand=0,appliedMain=-256}
local targets,p=Z.plan(st,s,g,d,{},1)
check(p.independent and p.midTrim>0 and p.endTrim>0 and p.wanted.MID_A<p.wanted.MID_B,'plan uses independent mid commands')
local ma,mb=0,0;local count=0;for name,x in pairs(targets)do count=count+1;if Z.lookup[name]=='MID_A' then ma=ma+x elseif Z.lookup[name]=='MID_B' then mb=mb+x end end
check(count==42 and ma<mb,'separate per-burner output reaches each chamber')
check(near(sum(p.applied),10000),'coordinated slew preserves total for pitch-only change')
-- Slow middle chamber must block pitch integral even when overall estimated trim lag cancels.
local measured=stateFor(10000)
for _,key in ipairs(Z.order) do measured.zones[key].lift=1.5*measured.zones[key].volume end
local ratio,quality=Z.effectiveLever(measured,{effectiveLever=Z.geometricLever},1)
check(near(ratio,Z.geometricLever,1e-8) and quality=='MEASURED_LIFT_GEOMETRY','equal lift per m3 uses surveyed moment arm')
measured.zones.MID_B.lift=nil
local fallback,why=Z.effectiveLever(measured,{effectiveLever=Z.geometricLever},1)
check(why=='FALLBACK' and fallback>Z.geometricLever and fallback-Z.geometricLever<=.020001,'missing chamber data slews toward configured fallback')
local st2=stateFor(10000);local prior={trim=100,bias=0,mainFF=250,filtered=10,endTrim=100,midTrim=90}
st2.zones.FORE.volume=st2.zones.FORE.volume-100;st2.zones.AFT.volume=st2.zones.AFT.volume+100
-- Weighted overall error is small, but the missing 90 m3 middle trim must freeze bias.
d.pitchDemand=10;_,p=Z.plan(st2,s,g,d,prior,1);check(not p.trackingReady and p.bias==0,'mid tracking gate independently freezes integral')
st2.zones.MID_A.volume=nil;_,p=Z.plan(st2,s,g,d,prior,1);check(not p.trackingReady and p.reserveAllowed==0,'missing chamber feedback disables integral and reserve')
st2=stateFor(10000);d.saturated=true;_,p=Z.plan(st2,s,g,d,prior,1);check(not p.trackingReady and p.bias==0 and p.reserveAllowed==0,'saturated fast mixer disables extra integral and reserve');d.saturated=false
-- Release reserved volume on descent / low lift margin and do not request new reserve.
local sf=stateFor(13500);d.pitchDemand=5;d.appliedMain=0
_,p=Z.plan(sf,s,g,d,{trim=100,bias=100,filtered=5},1);check(p.reserveCut>0 and p.reserveCut<=400,'reserve available in steady cruise')
s.vyWorld=-.3;_,p=Z.plan(sf,s,g,d,p,1);check(p.reserveCut==0 and p.reserveAllowed==0,'sink rate immediately revokes reserve');s.vyWorld=0
-- Independent slew from asymmetric manually set commands: each cap is honored.
local asymmetric=stateFor(10000);asymmetric.zones.MID_A.commanded=100;asymmetric.zones.MID_B.commanded=1500
asymmetric.totalTarget=0;for _,k in ipairs(Z.order) do asymmetric.totalTarget=asymmetric.totalTarget+asymmetric.zones[k].commanded end
d.pitchDemand=0;d.appliedMain=-256;local dt=.75
_,p=Z.plan(asymmetric,s,g,d,{},dt)
for _,k in ipairs(Z.order) do local old=asymmetric.zones[k].commanded;local delta=p.applied[k]-old;local lim=(delta>=0 and C.gasRise or C.gasFall)*dt*Z.zones[k].capacity/Z.capacity+C.gasPitchSlew*dt;check(math.abs(delta)<=lim+1e-6,'asymmetric per-zone slew cap '..k) end
check(near(sum(p.applied),asymmetric.totalTarget),'asymmetric recovery does not introduce collective loss')
-- Simulated slow actuator: fixed pitch request, independent commands converge without drift in requested total.
local sim=stateFor(10000);local prev={};d.pitchDemand=0;d.appliedMain=-256
for i=1,240 do
 local ts;ts,prev=Z.plan(sim,s,g,d,prev,.75)
 for _,k in ipairs(Z.order)do local x=0;for _,name in ipairs(Z.zones[k].names)do x=x+ts[name] end;sim.zones[k].commanded=x;sim.zones[k].volume=sim.zones[k].volume+.12*(x-sim.zones[k].volume) end
 sim.totalTarget=0;for _,k in ipairs(Z.order)do sim.totalTarget=sim.totalTarget+sim.zones[k].commanded end
 check(sim.totalTarget==10000,'no collective drift in slow actuator model')
end
check(math.abs(prev.trim-250)<1e-6 and math.abs(prev.actualTrim-250)<2,'slow actuator tracks equivalent trim')
check(sim.zones.MID_B.volume>sim.zones.MID_A.volume+100,'mid chambers reach different measured volumes')
-- Old mode available on next Core restart; hardware map remains unchanged.
C.gasIndependentZones=false;_,p=Z.plan(stateFor(10000),s,g,d,{},1);check(not p.independent and p.wanted.MID_A==p.wanted.MID_B and p.applied.MID_A==p.applied.MID_B,'legacy config restores shared middle commands')
C.gasIndependentZones=true
-- Exercise the real engine boundary, not just the allocation helper. Each burner
-- reports its own target and shared chamber volume. Mock volume follows commands.
local E=require('domination_engine');local devices,values,names={},{},{};local now=0
os.clock=function()return now end
local initial=Z.allocateIndependent(10000,0,0)
local function groupSum(key)local total=0;for _,name in ipairs(Z.zones[key].names)do total=total+values[name] end;return total end
for _,k in ipairs(Z.order)do
 local key=k;local tv=Z.targets(key,initial[key]);for name,x in pairs(tv)do
  local id=name;values[id]=x;names[#names+1]=id
  devices[id]={getTargetAmount=function()return values[id]end,setTargetAmount=function(v)assert(v>=0 and v<=C.gasMax and v==math.floor(v));values[id]=v end,
   getBalloonCapacity=function()return Z.zones[key].capacity end,isActive=function()return true end,hasBalloon=function()return true end,getSignalStrength=function()return 15 end,
   getBalloonFilledVolume=function()return groupSum(key)end,getBalloonTargetVolume=function()return groupSum(key)end,getBalloonLift=function()return groupSum(key)*1.5 end}
 end
end
peripheral={getNames=function()return names end,wrap=function(id)return devices[id]end}
parallel={waitForAll=function(...)for _,job in ipairs({...})do job()end end}
E.diag=d
for i=1,100 do now=now+.75;s.time=now;H.refresh(s);d.controlTime=now;d.goalY=g.y;d.verticalMode='OTHER';local gas=E.setGas(g,s,function()return true end);check(gas.ready and not gas.fault,'engine polls all 42 burners with independent command readbacks') end
check(groupSum('MID_B')>groupSum('MID_A')+100,'real engine sends different middle zone commands')
check(math.abs(E.gas.totalTarget-10000)<=4,'engine preserves collective within integer quantization')
local held=groupSum('MID_B');now=now+.75;E.setGas(g,s,function()return false end);check(groupSum('MID_B')==held,'invalidated goal blocks burner writes')
local refreshed=0
local oldPlan=E.gasPlan
now=now+.75
E.setGas(g,s,function()return true end,function()refreshed=refreshed+1;return nil,s end)
check(refreshed==1 and E.gasPlan==oldPlan and groupSum('MID_B')==held,'post-acquisition refresh can revoke old gas goal')
now=now+.75
local freshPose=s;local newGoal={x=s.x,z=s.z,y=s.y+10,heading=s.heading,vlimit=.6}
E.setGas(nil,s,function()return true end,function()refreshed=refreshed+1;return newGoal,freshPose end)
check(refreshed==2 and E.gasPlan~=oldPlan,'regulator uses refreshed goal after hardware acquisition')
local removed=names[#names];devices[removed]=nil;now=now+.75;local faulty=E.setGas(g,s,function()return true end);check(faulty.fault and not faulty.ready,'missing burner still blocks regulator')
print('PASS: '..n..' v1.5.2 independent-zone allocation, saturation, reserve, feedback and slew assertions.')
