package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.cruiseY=226;C.seaHullOffset=0; -- synthetic fixtures use a hull-level pose reference
local A=require('domination_math');local V=require('domination_vertical');local M=require('domination_mission');local F=require('domination_control');local Z=require('domination_balloons')
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0;local function check(x,msg)assert(x,msg);n=n+1 end
local function near(a,b)return math.abs(a-b)<1e-6 end
local function s(y,heading)
 local h=math.rad(heading or 0)/2
 local s={x=0,z=0,y=y,heading=heading or 0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,dt=.05,time=0,pressure=.6,q={w=math.cos(h),x=0,y=math.sin(h),z=0}}
 s.q=nil;H.pose(s);H.scan(s,80);return s
end
for name,h in pairs({north=180,south=0,west=270,east=90}) do local d=M.validate({x=0,z=0,clearance=1,heading=' '..name:upper()..' '});check(d and d.heading==h,'cardinal '..name) end
check(not M.validate({x=0,z=0,clearance=1,heading='up'}),'invalid heading rejected')
check(M.validate({x=0,z=0,clearance=1,heading=-90}).heading==270,'numeric compatibility')
local a=s(81);local b=s(100);local c=s(160)
local u1=V.limits(a,226,false);local u2=V.limits(b,226,false);local u3=V.limits(c,226,false)
check(near(u1,C.climbSpeed) and u1<u2 and u2<u3 and near(u3,C.climbMax),'climb increases with measured AGL')
local _,d1=V.limits(a,81,true);local _,d2=V.limits(b,81,true);local _,d3=V.limits(c,81,true)
check(near(d1,.08) and d1<d2 and d2<d3 and near(d3,1.5),'descent increases with AGL')
local u=V.limits(c,161,false);check(u<C.climbMax,'climb brakes near target')
local _,d=V.limits(c,155,true);check(near(d,.18),'arrival cushion brakes early')
c.radar=nil;u,d=V.limits(c,226,false);check(near(u,.6),'missing radar cannot enable fast climb')
c.radar={ready=true,kind='NO RETURN',range=100};u=V.limits(c,226,false);check(near(u,C.climbMax),'known radar range is conservative lower bound')
c.radar={ready=true,kind='NO RETURN'};u=V.limits(c,226,false);check(near(u,.6),'unknown radar range stays slow')
check(near(V.ramp(0,1.4,1),C.verticalAccel),'climb acceleration ramp');check(near(V.ramp(0,-1.5,1),-C.verticalAccel),'descent acceleration ramp');check(V.ramp(-1.5,0,.05)==0,'safety braking not delayed');check(V.ramp(1.4,-1.5,.05)>-.02,'reversal starts gently')
local m=M.new();a=s(150,0);check(M.start(m,{x=0,z=0,clearance=1,heading='north'},a),'north mission accepted')
local gas={ready=true};local g=H.step(M,m,a,gas);check(m.phase=='ALIGN' and g.alignTurn and g.heading==180 and not g.travel,'same-position route aligns at existing safe altitude')
check(not g.arrivalAligned and g.transitDescent and g.descentLimit>0 and g.y>=a.radar.surfaceRefY+C.dynamicCruiseBuffer and g.y<a.y,'wrong heading permits only a buffered transit descent while turning')
a.heading=180;a.yawRate=.3;a.time=8;g=H.step(M,m,a,gas);check(m.phase=='ALIGN','yaw rate blocks descent')
a.yawRate=0;a.time=9;g=H.step(M,m,a,gas);check(m.phase=='ALIGN','start alignment dwell');a.time=11.9;g=H.step(M,m,a,gas);check(m.phase=='ALIGN','dwell not completed');a.time=12;g=H.step(M,m,a,gas);check(m.phase=='DESCEND' and g.descentLimit==1.5,'aligned descent enabled')
a.heading=177;a.vyWorld=-1;check(V.goal(a,g)>=0,'fast loop inhibits stale descent goal on heading loss');g=H.step(M,m,a,gas);check(m.phase=='ALIGN' and g.descentLimit==0 and g.y>=a.y,'lost heading pauses descent')
a.heading=180;a.time=13;g=H.step(M,m,a,gas);check(m.phase=='ALIGN','cannot restart while sinking');a.vyWorld=0;a.time=14;H.step(M,m,a,gas);a.time=17;g=H.step(M,m,a,gas);check(m.phase=='DESCEND','fresh dwell before resumed descent');a.radar=nil;g=H.step(M,m,a,gas);check(m.phase=='ALIGN' and g.descentLimit==0,'radar loss inhibits descent')
-- Slow trim: feedforward reduces on braking, actual lag inhibits further integration.
local state={totalTarget=10000,zones={}};local volumes=Z.allocate(10000,0)
for _,k in ipairs(Z.order) do state.zones[k]={commanded=volumes[k],volume=volumes[k]} end
local ss=s(226);local gg={x=0,z=0,y=226,heading=0,vlimit=.6,fullCruise=true};local diag={collective=48,pitchDemand=0,appliedMain=-256}
local _,plan=Z.plan(state,ss,gg,diag,{trim=0,bias=0},1);check(plan.mainFF==250 and near(plan.trim,20),'gas feedforward follows actual main command with bounded rate')
local prior={trim=200,bias=0,mainFF=250,filtered=10};diag.pitchDemand=10;diag.appliedMain=0
_,plan=Z.plan(state,ss,gg,diag,prior,1);check(plan.trim<200 and near(plan.trim,155),'gas trim releases on braking');check(plan.bias==0,'no bias windup during unloading')
diag.appliedMain=-256;prior={trim=250,bias=0,mainFF=250,filtered=10};_,plan=Z.plan(state,ss,gg,diag,prior,1);check(plan.trimLag==250 and plan.bias==0,'actual volume lag inhibits integration')
-- Mild pitch is allowed with spare gyro, hard stop still wins.
local f=F.new();local fs=s(226);local route={x=0,z=10000,y=226,heading=0,vlimit=.6,travel=true,fullCruise=true}
for i=1,900 do F.step(f,fs,route) end
fs.pitch=1.8;fs.tilt=1.8;local q=math.rad(1.8)/2;fs.q={w=math.cos(q),x=math.sin(q),y=0,z=0};local _,dd=F.step(f,fs,route);check(dd.pitchSoft>1.8 and dd.throttleStage=='READY','mild pitch with spare gyro does not cut cruise')
fs.pitch=3;fs.tilt=3;q=math.rad(3)/2;fs.q={w=math.cos(q),x=math.sin(q),y=0,z=0};for i=1,170 do _,dd=F.step(f,fs,route) end;check(dd.limit>0 and dd.learningEvents==1,'moderate disturbance retains temporary drive floor')
fs.pitch=9;fs.tilt=9;q=math.rad(9)/2;fs.q={w=math.cos(q),x=math.sin(q),y=0,z=0};local out=F.step(f,fs,route);check(out.M1==0 and out.M2==0 and out.T1==0,'hard tilt overrides floor')
print('PASS: '..n..' v1.4.0 vertical/arrival/trim/envelope assertions.')
