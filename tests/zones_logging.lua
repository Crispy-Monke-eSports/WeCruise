package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local Z=require('domination_balloons');local n=0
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
local state={totalTarget=13500,zones={}};for _,k in ipairs(Z.order)do state.zones[k]={commanded=Z.zones[k].capacity} end
local s0={y=226,vyWorld=0,pressure=0.52,tilt=0,pitchRate=0};local g0={y=226,vlimit=0.6,fullCruise=true};local d0={collective=48,pitchDemand=5}
local _,plan=Z.plan(state,s0,g0,d0,{trim=100,filtered=5},1);check(plan.reserveCut>0 and plan.reserveCut<=400,'reserve available with vertical margin')
s0.vyWorld=-0.3;local _,unsafe=Z.plan(state,s0,g0,d0,plan,1);check(unsafe.reserveCut==0,'reserve surrendered on descent')
local files,dirs={},{};local disk=100000000;local clock=0;os.clock=function()return clock end
fs={exists=function(p)return files[p]~=nil or dirs[p] end,makeDir=function(p)dirs[p]=true end,getFreeSpace=function()return disk end,getSize=function(p)return #(files[p] or '')end,open=function(p)files[p]=files[p] or '';return {writeLine=function(s)files[p]=files[p]..s..'\n'end,write=function(s)files[p]=files[p]..s end,close=function()end}end}
textutils={serialize=function()return '{test=true}'end};os.getComputerID=function()return 2 end
local T=require('domination_telemetry');local E={cmd={},gas={time=1,rows={},zones={}},health={time=1,motors={}},bearingState={time=1,rows={test={rotation=1,thrust=2}}}};local s={time=1,q={w=1,x=0,y=0,z=0}}
T.metadata();T.event('quote " test, event');T.write(s,{phase='CRUISE'},E,{});T.hardware(E)
local root='domination_logs/session_0001/';check(files[root..'flight_0001.csv']~=nil,'flight log');check(files[root..'metadata_0001.csv']~=nil,'metadata');check(files[root..'events_0001.csv']:find('"" test, event',1,true)~=nil,'event escaped')
local _,rows=files[root..'burners_0001.csv']:gsub('\n','\n');check(rows==43,'all 42 burner rows');check(files[root..'motors_0001.csv'] and files[root..'bearings_0001.csv'],'motor and bearing streams')
check(not files[root..'motors_0001.csv']:match('mismatch') and not files[root..'motors_0001.csv']:match('readback'),'no RPM mismatch/readback stream');check(not files[root..'flight_0001.csv']:match('M1_readback'),'no duplicate controller readbacks');local prior=files[root..'burners_0001.csv'];T.hardware(E);check(files[root..'burners_0001.csv']==prior,'no duplicate hardware snapshot')
C.telemetryMaxBytes=1;T.write(s,{phase='DESCEND'},E,{});check(files[root..'flight_0002.csv']~=nil,'rotation creates new segment');check(files[root..'flight_0001.csv']~=nil,'prior segment preserved')
package.loaded.domination_telemetry=nil;local T2=require('domination_telemetry');T2.write(s,{phase='STANDBY'},E,{});check(files['domination_logs/session_0002/flight_0001.csv']~=nil,'reboot creates new session')
disk=100000;T2.hardware(E);check(not files['domination_logs/session_0002/burners_0001.csv'],'low space pauses detailed logging');T2.write(s,{phase='STANDBY'},E,{});check(files['domination_logs/session_0002/compact_0001.csv']~=nil,'compact flight logging continues in low space')
C.telemetryMaxBytes=2000000;local compactPath='domination_logs/session_0002/compact_0001.csv';local size=#files[compactPath];T2.write(s,{phase='STANDBY'},E,{});check(#files[compactPath]==size,'critical compact throttled');clock=5;T2.write(s,{phase='STANDBY'},E,{});check(#files[compactPath]>size,'critical compact retains periodic samples');size=#files[compactPath];T2.write(s,{phase='DESCEND'},E,{});check(#files[compactPath]>size,'phase transition recorded immediately in compact mode')
disk=50000;T2.event('ARRIVED');check(files['domination_logs/session_0002/events_0001.csv']~=nil,'event retained below flight reserve');T2.write(s,{phase='ARRIVED'},E,{});check(E.telemetryWarning~=nil,'event-only mode');disk=1000;local before=files['domination_logs/session_0002/events_0001.csv'];T2.event('no space');check(files['domination_logs/session_0002/events_0001.csv']==before,'event reserve protected')
print('PASS: '..n..' zone allocation and logging assertions.')
