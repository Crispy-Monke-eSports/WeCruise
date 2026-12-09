package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.cruiseY=226;local Z=require('domination_balloons');local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0
local function check(x,msg)assert(x,msg);n=n+1 end
local function sum(t)local v=0;for _,a in pairs(t) do v=v+a end;return v end
check(#Z.zones.FORE.names==12 and #Z.zones.AFT.names==12 and #Z.zones.MID_A.names==9 and #Z.zones.MID_B.names==9,'42 mapped burners')
local count=0;for _ in pairs(Z.lookup)do count=count+1 end;check(count==42,'no duplicate names')
for _,total in ipairs({0,100,6302,12199,13500}) do
 for _,trim in ipairs({-1000,0,1000}) do
  local v,b=Z.allocate(total,trim);check(math.abs(sum(v)-total)<1e-6,'preserve total volume');check(v.MID_A==v.MID_B,'symmetric MID');check(v.FORE>=0 and v.FORE<=5147 and v.AFT>=0 and v.AFT<=5147,'volume bounds')
  for _,key in ipairs(Z.order) do local t=Z.targets(key,v[key]);check(math.abs(sum(t)-v[key])<=0.5,'integer volume allocation');for _,rpm in pairs(t)do assert(rpm>=0 and rpm<=500 and rpm==math.floor(rpm))end end
 end
end
local v,b,cut=Z.allocate(13500,200,200);check(b==200 and cut==400 and sum(v)==13100,'full-balloon differential trim with limited lift sacrifice')
local v0,b0,cut0=Z.allocate(13500,200,0);check(b0==0 and cut0==0 and sum(v0)==13500,'no reserve without vertical margin')
local state={totalTarget=13500,zones={}};for _,k in ipairs(Z.order)do state.zones[k]={commanded=Z.zones[k].capacity,volume=Z.zones[k].capacity} end
local s0={y=226,vyWorld=0,pressure=0.52,tilt=0,pitchRate=0};H.pose(s0);H.scan(s0,80);local g0={y=226,vlimit=0.6,fullCruise=true};local d0={collective=48,pitchDemand=5}
local _,plan=Z.plan(state,s0,g0,d0,{trim=100,filtered=5},1);check(plan.reserveCut>0 and plan.reserveCut<=400,'reserve available with vertical margin')
s0.vyWorld=-0.3;local _,unsafe=Z.plan(state,s0,g0,d0,plan,1);check(unsafe.reserveCut==0,'reserve surrendered on descent')
print('PASS: '..n..' zone allocation assertions.')
