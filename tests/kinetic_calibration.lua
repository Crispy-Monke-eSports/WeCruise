package.path='./core/?.lua;'..package.path
local K=require('domination_kinetic_calibration')
local C=require('domination_config')
local path='/data/kinetic_calibration.json'
local disk,rows,writes,quota={}, {},0,10000000
local function copy(t)local out={};for k,v in pairs(t) do out[k]=type(v)=='table' and copy(v) or v end;return out end
textutils={
 serializeJSON=function(row)local key='snapshot:'..tostring(#rows+1);rows[#rows+1]=copy(row);return key end,
 unserializeJSON=function(raw)local t=rows[tonumber(raw:match('^snapshot:(%d+)$')) or 0];return t and copy(t) end,
}
local failInstall
fs={
 exists=function(p)return p=='/data' or disk[p]~=nil end,
 makeDir=function()end,
 getFreeSpace=function()return quota end,
 delete=function(p)disk[p]=nil end,
 move=function(a,b) if failInstall and b==path then error('power loss') end;assert(disk[a] and not disk[b]);disk[b]=disk[a];disk[a]=nil end,
 open=function(p,mode)
  if mode=='w' then writes=writes+1;return {write=function(raw)disk[p]=raw end,close=function()end} end
  if disk[p] then return {read=function(n)return disk[p]:sub(1,n) end,close=function()end} end
 end,
}
local limits={lift=C.liftMax,side=C.sideMax,main=C.mainMax}
local motors={}
for n in pairs(C.motors) do motors[n]={network=(n:sub(1,1)=='S' and 'lift-01' or 'drive-02'),anchor='ship'} end
local caps={};local storage=K.new(limits,path)
storage:observe(C,motors,caps,0)
assert(storage.state=='NO_CALIBRATION' and not next(caps))
caps.lift,caps.main=32,100
storage:observe(C,motors,caps,1)
assert(storage:flush(3)==nil and writes==0)
assert(storage:flush(4)==true and writes==1)
for i=5,59 do storage:observe(C,motors,caps,i);storage:flush(i) end
assert(writes==1,'steady data must not rewrite calibration')
local reboot=K.new(limits,path);local reloaded={}
assert(reboot:observe(C,motors,reloaded,0))
assert(reboot.state=='RESTORED' and reloaded.lift==32 and reloaded.main==100 and not reloaded.side)
local data=copy(motors);data.S1.network='new-network'
assert(reboot:observe(C,data,reloaded,1) and reboot.state=='NETWORK_CHANGED')
assert(reloaded.lift==32 and reloaded.main==100 and reloaded.side==math.floor(.75*limits.side))
data.S1.network=nil
reboot:observe(C,data,reloaded,2)
assert(reboot.state=='NETWORK_UNVERIFIED' and reboot:flush(50)==nil)
-- A command transition must not reduce established caps.
local race=K.new(limits,'/data/kinetic_calibration.json.race');local rc={}
race:observe(C,motors,rc,0)
local transition=copy(motors);transition.S2.network=nil;transition.S2.identityCoherent=false;transition.S2.overstress=false
transition.S2.target=-55;transition.S2.speed=64;transition.S2.hasSource=true
local original=copy(rc)
race:observe(C,transition,rc,1)
assert(race.state=='NETWORK_SAMPLE_PENDING' and rc.lift==original.lift and rc.main==original.main and rc.side==original.side and not race.candidate)
race:observe(C,motors,rc,1.6);assert(race.state=='REVALIDATED' and rc.lift==original.lift)
local unchanged=copy(motors);unchanged.S2.identityCoherent=false;unchanged.S2.overstress=false
race:observe(C,unchanged,rc,1.7);assert(not race.networkUnverified,'matching observations do not block cap recovery')
transition.S2.identityCoherent=true;race:observe(C,transition,rc,2)
assert(race.state=='NETWORK_UNVERIFIED' and rc.lift==original.lift and not race.candidate)
transition.S2.network='new-confirmed';race:observe(C,transition,rc,3)
assert(race.state=='NETWORK_CHANGED' and rc.lift<=48)
-- A verified inactive T1 and missing optional anchor are not a topology change.
local idle=copy(motors);idle.T1.network=nil;idle.T1.anchor=nil
idle.T1.target=0;idle.T1.speed=0;idle.T1.hasSource=false;idle.T1.overstress=false
local live=K.new(limits,path);local idleCaps={}
assert(live:observe(C,motors,idleCaps,0))
local priorMain,priorLift=idleCaps.main,idleCaps.lift
live:observe(C,idle,idleCaps,1)
assert(live.state~='NETWORK_UNVERIFIED' and idleCaps.main==priorMain and idleCaps.lift==priorLift)
idle=copy(motors);idle.T1.anchor=nil
live:observe(C,idle,idleCaps,2)
assert(live.state~='NETWORK_CHANGED' and idleCaps.main==priorMain)
local saved=disk[path]
quota=100
caps.main=99;storage:observe(C,motors,caps,61)
local ok,why=storage:flush(64);assert(ok==false and why:match('reserve'))
assert(disk[path]==saved and writes==1)
quota=10000000
failInstall=true;local good=storage:flush(79);assert(good==false and not disk[path] and disk[path..'.bak']==saved)
local crash=K.new(limits,path);local crashCaps={}
assert(crash:observe(C,motors,crashCaps,0) and crash.state=='RESTORED_BACKUP')
assert(crashCaps.main==100)
failInstall=nil
disk[path]='garbage';disk[path..'.bak']=nil
local corrupt=K.new(limits,path);local safe={}
assert(corrupt:observe(C,motors,safe,0) and corrupt.state=='CALIBRATION_INVALID')
assert(safe.main==math.floor(limits.main*.75) and safe.lift==math.floor(limits.lift*.75))
disk[path]=textutils.serializeJSON({version=1,identity=K.identity(C,motors),caps={main=limits.main+1}})
local overflow=K.new(limits,path);assert(overflow:observe(C,motors,{},0) and overflow.state=='CALIBRATION_INVALID')
for name in pairs(disk) do assert(name:match('^/data/kinetic_calibration%.json')) end
-- No previously observed T1 identity: persist known loaded-group caps.
local partialPath='/data/kinetic_calibration.json.partial'
local partial=copy(motors);partial.T1={target=0,speed=0,hasSource=false,overstress=false}
local pcaps={main=111,lift=41};local pk=K.new(limits,partialPath)
pk:observe(C,partial,pcaps,0);assert(pk:flush(4)==true and not pk.networkUnverified and pk.unknownGroups.side)
local pr=K.new(limits,partialPath);local restored={}
assert(pr:observe(C,partial,restored,0) and restored.main==111 and restored.lift==41)
pr:observe(C,motors,restored,1)
assert(restored.main==111 and restored.lift==41 and not restored.side and not pr.unknownGroups.side)
print('Kinetic calibration: persistence, revalidation, debounce, corrupt data and disk isolation OK')
-- Exercise the real Engine handoff, including derating and its slow probe.
disk={};quota=10000000
local clock,overload,peak,unknown=0,true,120,false
os.clock=function()return clock end
parallel={waitForAll=function(...)for _,job in ipairs({...})do job() end end}
local mockHal={
 motor=function(n,m)
  local source=motors[n];m.network=source.network;m.anchor=source.anchor
  if not (unknown and n=='M2') then m.overstress=overload and n=='M1' end
  m.target=n:sub(1,1)=='M' and peak or 0
  m.speed=m.target;m.hasSource=true
 end,
 motorBearing=function()end,
 kineticMeters=function()return {}end,
}
package.loaded.domination_hardware=mockHal
local E=require('domination_engine')
local seen=E.pollHealth()
assert(seen.stressCaps.main==90 and seen.stressCaps.side==nil,'only learn a loaded group')
clock=3;assert(E.flushCalibration(clock)==true)
package.loaded.domination_engine=nil
E=require('domination_engine');clock=0;overload=false;peak=90
assert(E.pollHealth().stressCaps.main==90 and E.health.calibration.state=='RESTORED')
clock=59;assert(E.pollHealth().stressCaps.main==90)
clock=60;assert(E.pollHealth().stressCaps.main==91)
clock=60.5;assert(E.pollHealth().stressCaps.main==91)
clock=61;assert(E.pollHealth().stressCaps.main==92)
assert(E.flushCalibration(clock)==nil,'probing does not cause per-poll writes')
clock=62;unknown=true;assert(E.pollHealth().stressCaps.main==92)
unknown=false;clock=100;assert(E.pollHealth().stressCaps.main==92)
clock=122;assert(E.pollHealth().stressCaps.main==93)
print('Kinetic calibration: real Engine debounce and post-reboot slow probe OK')
