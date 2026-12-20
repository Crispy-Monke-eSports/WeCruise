-- Run from repository root with texlua tests/boot_update.lua.
-- Mock CC:Tweaked filesystem, HTTP, require and cooperative scheduling.
local sourceFile=assert(io.open("boot/wecruise_boot.lua","r"))
local source=sourceFile:read("*a");sourceFile:close()
local count=0
local function check(x,msg)assert(x,msg);count=count+1 end
local A,B,C=string.rep("a",40),string.rep("b",40),string.rep("c",40)
local roleFiles={
 core={'domination_core','domination_avoidance','domination_balloons','domination_blackbox','domination_bus','domination_config','domination_control','domination_engine','domination_math','domination_mission','domination_performance','domination_radar','domination_sensors','domination_vertical'},
 bridge={"domination_bridge","domination_bridge_graphics","domination_bridge_view","domination_bridge_pocket_view","domination_bus"},
 passenger={"domination_display","domination_display_pages","domination_bus","domination_audio_service","domination_audio_events","domination_audio_player"},
 audio={"domination_audio","domination_audio_events","domination_audio_player","domination_bus","wecruise_announcement","domination_audio_service"}
}
local function machine(role)
 local files,dirs={}, {["/"]=true}
 local m={files=files,dirs=dirs,requests={},launches={},role=role,head=A,mode="ok"}
 local function norm(p)
  p="/"..p:gsub("^/+",""):gsub("/+","/")
  if #p>1 then p=p:gsub("/$","") end
  return p
 end
 local fs={}
 function fs.combine(a,b)return norm(a.."/"..b):sub(2) end
 function fs.exists(p)p=norm(p);return files[p]~=nil or dirs[p]~=nil end
 function fs.isDir(p)return not not dirs[norm(p)] end
 function fs.makeDir(p)p=norm(p);assert(not files[p]);dirs[p]=true;local par=p:match("^(.*)/[^/]+$");if par and par~="" then fs.makeDir(par) end end
 function fs.list(p)
  p=norm(p);assert(dirs[p],"not dir "..p);local prefix=p=="/" and "/" or p.."/"
  local result={}
  for k in pairs(files) do local n=k:sub(#prefix+1);if k:sub(1,#prefix)==prefix and n~="" and not n:find("/") then result[#result+1]=n end end
  for k in pairs(dirs) do local n=k:sub(#prefix+1);if k:sub(1,#prefix)==prefix and n~="" and not n:find("/") then result[#result+1]=n end end
  table.sort(result);return result
 end
 function fs.getSize(p)return #assert(files[norm(p)]) end
 function fs.getFreeSpace() return m.freeSpace or "unlimited" end
 function fs.delete(p)
  p=norm(p);for k in pairs(files) do if k==p or k:sub(1,#p+1)==p.."/" then files[k]=nil end end
  for k in pairs(dirs) do if k==p or k:sub(1,#p+1)==p.."/" then dirs[k]=nil end end
 end
 function fs.move(a,b)
  a,b=norm(a),norm(b);assert(fs.exists(a) and not fs.exists(b),"move collision")
  if files[a] then files[b]=files[a];files[a]=nil;return end
  local ff,dd={},{}
  for k,v in pairs(files) do if k:sub(1,#a+1)==a.."/" then ff[b..k:sub(#a+1)]=v end end
  for k,v in pairs(dirs) do if k==a or k:sub(1,#a+1)==a.."/" then dd[b..k:sub(#a+1)]=v end end
  fs.delete(a);for k,v in pairs(ff) do files[k]=v end;for k,v in pairs(dd) do dirs[k]=v end
 end
 function fs.open(p,mode)
  p=norm(p)
  if mode=="rb" then if not files[p] then return nil end;return {readAll=function()return files[p]end,close=function()end} end
  if mode=="wb" then
   if m.mode=="disk" and p:find("/.partial/",1,true) then return nil end
   if m.mode=="startup-disk" and p=="/startup.lua.wecruise.tmp" then return nil end
   return {write=function(s)files[p]=s end,close=function()end}
  end
  error("unexpected mode "..mode)
 end
 m.fs=fs
 local roleRoot="/.wecruise/versions/"..role
 m.root=roleRoot
 local function program(label)
  return (m.modern and '-- wecruise-auto-discovery\n' or '')..(m.useBus and 'assert(require("domination_bus").fixtureRole=="'..role..'")\n' or '')..'onLaunch("'..label..'", ...); if not crash then wecruise_boot_ready(); if syncRun then for i=1,12 do sleep(1) end else sleep(1) end else error("startup crash") end\n'
 end
 for i,n in ipairs(roleFiles[role]) do files["/"..n..".lua"]=i==1 and program("root") or "return {}\n" end
 files["/blackbox.txt"]="saved flight";files["/domination_preflight.txt"]="report"
 fs.makeDir("/domination_logs");files["/domination_logs/log.csv"]="history";files["/unrelated.lua"]="user code"
 if role=="audio" then
  files["/music.dfpwm"]="music";fs.makeDir("/announcments");files["/announcments/arrival.dfpwm"]="voice"
 end
 local function runAny(...)
  local tasks={...};for i,f in ipairs(tasks) do tasks[i]=coroutine.create(f) end
  for turn=1,30 do
   for _,co in ipairs(tasks) do
    local ok,e=coroutine.resume(co);if not ok then error(e,0) end
    if coroutine.status(co)=="dead" then return end
   end
  end
  error("test scheduler hung")
 end
 function m.boot(mode,head)
  m.mode=mode or "ok";m.head=head or m.head;m.requests={};m.launches={};m.rebooted=false
  local contents,list={},{}
  for i,n in ipairs(roleFiles[role]) do
   local name=n..".lua";local body=i==1 and program(m.head) or "return {}\n"
   if n=='domination_blackbox' and m.readable then body='-- wecruise-checkpoint-readable: '..m.readable..'\nreturn {}\n' end
   if m.mode=="syntax" and i==1 then body="!!" end
   if m.mode=="dependency" and i==1 then body="require('domination_missing'); "..body end
   if m.pad and n~='domination_bus' then body=body..string.rep(' ',m.pad-#body) end
   contents[name]=body
   list[#list+1]={name=name,path=role.."/"..name,type="file",size=#body,sha=A}
  end
  if m.mode=="missing" then table.remove(list,1) end
  if m.mode=="unsafe" then list[1].path="../startup.lua" end
  local env=setmetatable({}, {__index=_G})
  local clock=0
  env.fs=fs;env.os={getComputerID=function()return 99 end,clock=function()clock=clock+.1;return clock end,
   reboot=function()m.rebooted=true;error(m.syncTarget and "Terminated" or "mock reboot",0)end}
  if m.syncTarget then
   env.syncRun=true;m.syncMessages={}
   local announced=false
   env.rednet={
    receive=function(protocol)
     if protocol=="wecruise.lz01.fcs.2" then return nil end
     local id=m.syncSender or 2
     coroutine.yield()
     if m.advertise and not announced then
      announced=true
      return id,{system="LZ01_DOMINATION",kind="status",version=2,body={coreId=id,gitCommit=m.syncTarget,commandVersion=3}},"wecruise.lz01.fcs.2"
     end
     return id,{system="LZ01_DOMINATION",kind="target",role="core",state="confirmed",commit=m.syncTarget},"wecruise.lz01.update.1"
    end,
    send=function(id,packet,protocol)assert(id==2 and protocol=="wecruise.lz01.update.1");m.syncMessages[#m.syncMessages+1]=packet;return true end
   }
  end
  m.settings=m.settings or {}
  env.settings={get=function(key,default)
   if key=='wecruise.rollback_commit' then return m.rollback end
   if key=='wecruise.autoupdate' then return m.mode~='disabled' end
   if m.settings[key]~=nil then return m.settings[key] end
   return default
  end,set=function(key,value)m.settings[key]=value end,save=function()return true end}
  if m.discover then
   local sent=false
   env.peripheral={getType=function(side)return side=='back' and 'modem' or nil end,wrap=function()return {isWireless=function()return true end}end}
   env.rednet={open=function()end,receive=function(protocol)
    if protocol=='wecruise.lz01.fcs.2' then
     if not sent then sent=true;return m.discover,{system='LZ01_DOMINATION',version=2,kind='presence',body={coreId=m.discover}} end
     return nil
    end
    coroutine.yield()
   end}
  end
  env.print=function()end;env.sleep=function()local _,main=coroutine.running();if not main and coroutine.running() then coroutine.yield() end end
  env.shell={dir=function()return ""end,setDir=function()end}
  env.parallel={waitForAny=runAny,waitForAll=function(...)for _,f in ipairs({...}) do f() end end}
  env.require=function(n)assert(n=="cc.require");return {make=function(context,dir)
   return function(module)
    if m.useBus and module=="domination_bus" then return assert(load(files[norm(dir.."/domination_bus.lua")],"@bus","t",context))() end
    return {}
   end,{}
  end}end
  env.loadfile=function(p,mode,e)local b=files[norm(p)];if b then return load(b,p,mode,e) end end
  env.crash=m.mode=="crash"
  env.onLaunch=function(label,...)
   m.launches[#m.launches+1]={label,...}
   if label==B and m.requirePrevious and not fs.exists(roleRoot.."/"..B.."/.ready") then check(fs.exists(roleRoot.."/"..A.."/.ready"),"previous remains when new starts") end
   if role=="audio" then check(fs.exists("/audio/music.dfpwm") and fs.exists("/audio/announcements/arrival.dfpwm"),"audio migrated before launch") end
  end
  local common=m.common or 'return function(role) return {fixtureRole=role} end\n'
  local shared={{name="domination_bus.lua",path="src/shared/domination_bus.lua",type="file",size=#common,sha=B}}
  local sharedBodies={["domination_bus.lua"]=common}
  if role=="audio" or role=="passenger" then
   for _,name in ipairs({"domination_audio_service.lua","domination_audio_events.lua","domination_audio_player.lua"}) do
    sharedBodies[name]="return {}\n";shared[#shared+1]={name=name,path="src/shared/"..name,type="file",size=#sharedBodies[name],sha=B}
   end
  end
  env.textutils={unserialize=function(s)if s=='checkpoint' then return m.checkpoint end end,unserializeJSON=function(s)if s=="ref" then return {object={type="commit",sha=m.remoteMain or m.head}} elseif s=="list" then return list elseif s=="shared" then return shared end end}
  env.http={get=function(opts)
   m.requests[#m.requests+1]=opts.url
   if m.mode=="offline" then return nil,"offline" end
   if m.mode=="timeout" then while true do coroutine.yield()end end
   local s
   if opts.url:match("/git/ref/heads/main$") then s="ref"
   elseif opts.url:find('/boot/wecruise_boot.lua',1,true) then
    assert(opts.url:find('/'..m.head..'/boot/',1,true),'bootloader not commit pinned')
    s=m.bootstrapBody or source
   elseif opts.url:find("/contents/src/shared",1,true) then assert(opts.url:sub(-40)==m.head);s="shared"
   elseif opts.url:find("/contents/",1,true) then assert(opts.url:sub(-40)==m.head);s="list"
   elseif opts.url:find("/src/shared/",1,true) then assert(opts.url:find("/"..m.head.."/src/shared/",1,true));s=assert(sharedBodies[opts.url:match("/([^/]+)$")])
   else
    assert(opts.url:find("/"..m.head.."/"..role.."/",1,true),"not pinned")
    if m.mode=="partial" then return nil,"404" end
    s=assert(contents[opts.url:match("/([^/]+)$")])
   end
   local offset=1
   return {getResponseCode=function()return 200 end,read=function(n)if offset>#s then return nil end;local part=s:sub(offset,offset+n-1);offset=offset+#part;return part end,close=function()end}
  end}
  local chunk=assert(load(m.loader or source,"@boot","t",env))
  if m.noArgs then return pcall(chunk) end
  if m.discover then return pcall(chunk,role) end
  if role=="audio" then return pcall(chunk,role,"2","speaker name") end
  return pcall(chunk,role,"2")
 end

 return m
end
do
 local large=machine('core')
 large.pad=80000 -- 13 role files plus the shared bus, just below 1 MiB.
 local ok,why=large.boot('ok',A);check(ok,tostring(why))
 check(large.launches[1][1]==A,'larger package installed')
 large.pad=81000
 ok,why=large.boot('ok',B);check(ok,tostring(why))
 check(large.launches[1][1]==A and not large.fs.exists(large.root..'/'..B..'/.ready'),'oversize update keeps confirmed package')
 ok,why=large.boot('offline');check(ok and large.launches[1][1]==A,'large package validates offline')
end
local m=machine("audio");m.requirePrevious=true
local function boot(mode,head,expected)
 local ok,err=m.boot(mode,head);check(ok,tostring(err))
 check(#m.launches==1 and m.launches[1][1]==expected,"selected version "..mode)
 check(m.launches[1][2]=="2" and m.launches[1][3]=="speaker name","arguments preserved")
end
boot("offline",A,"root")
check(m.files["/data/blackbox.txt"]=="saved flight" and not m.files["/blackbox.txt"],"blackbox migrated")
check(m.files["/data/domination_logs/log.csv"]=="history" and m.files["/data/domination_preflight.txt"]=="report","diagnostics migrated")
check(m.files["/domination_audio.lua"]~=nil,"root not removed before confirmation")
boot("ok",A,A)
check(m.fs.exists(m.root.."/"..A.."/.ready") and m.files["/startup.lua"]=='shell.execute("/wecruise_boot.lua")\n',"first confirmed SHA writes final startup")
check(m.files["/unrelated.lua"]=="user code","unrelated code retained")
boot("offline",B,A)
boot("missing",B,A)
boot("unsafe",B,A)
boot("partial",B,A)
boot("syntax",B,A)
boot("disk",B,A)
m.freeSpace=100
boot("ok",B,A)
check(m.files["/.wecruise/update-status.txt"]:find("Insufficient disk space",1,true),"free-space failure is explicit")
m.freeSpace=nil
boot("timeout",B,A)
check(m.files["/.wecruise/update-status.txt"]:find("state=deferred",1,true) and m.files["/.wecruise/update-status.txt"]:find("120 seconds",1,true),"timeout survives application clearing terminal")
check(m.fs.exists(m.root.."/"..A.."/.ready"),"all failures retain A")
boot("ok",B,B)
check(m.files["/.wecruise/update-status.txt"]:find("state=confirmed",1,true) and m.files["/.wecruise/update-status.txt"]:find("running="..B,1,true),"successful installation status persisted")
check(m.fs.exists(m.root.."/"..A.."/.ready") and m.fs.exists(m.root.."/"..B.."/.ready"),"A retained as confirmed reserve after B confirmed")
boot("offline",C,B)
local ok=m.boot("crash",C);check(not ok and m.rebooted,"candidate crash requests a reboot into previous version")
check(m.fs.exists(m.root.."/"..B.."/.ready") and m.fs.exists(m.root.."/"..C.."/.trying"),"crash preserves previous")
boot("ok",C,B)
boot("ok",C,B)
check(m.fs.exists(m.root.."/"..C.."/.trying"),"fallback preserves rejection latch")
check(m.files["/audio/music.dfpwm"]=="music" and m.files["/audio/announcements/arrival.dfpwm"]=="voice","audio retained across versions")
check(m.files["/data/blackbox.txt"]=="saved flight","checkpoint retained across versions")
-- A package that compiles but cannot initialize due to a missing module
-- fails before readiness, then uses its retained version without retry.
local broken=machine("audio")
local ok,why=broken.boot("ok",A);check(ok,tostring(why))
ok,why=broken.boot("dependency",B);check(not ok and broken.rebooted,"runtime module closure protects trial")
ok,why=broken.boot("ok",B);check(ok and broken.launches[1][1]==A,"bad module trial not repeated")

-- A live synchronization request is staged before reboot and must start
-- that exact commit even when HTTP is unavailable or main has advanced.
local sync=machine("audio")
local ok,why=sync.boot("ok",A);check(ok,tostring(why))
-- Reuse an independently validated staged installation as a fixture.
local other=machine("audio");ok,why=other.boot("ok",A);check(ok,tostring(why))
ok,why=other.boot("ok",B);check(ok,tostring(why))
local dir=sync.root.."/"..B
sync.fs.makeDir(dir)
for path,body in pairs(other.files) do
 if path:sub(1,#dir+1)==dir.."/" and not path:match("/%.ready$") and not path:match("/%.trying$") then sync.files[path]=body end
end
sync.files[sync.root.."/.requested"]=B
ok,why=sync.boot("offline",C);check(ok,tostring(why))
check(#sync.requests==0 and sync.launches[1][1]==B,"staged Core commit starts without main lookup")
check(sync.fs.exists(dir.."/.ready") and sync.fs.exists(sync.root.."/"..A.."/.ready"),"confirmed Core target promoted; reserve retained")
check(not sync.fs.exists(sync.root.."/.requested"),"request consumed once")
-- Exercise the running client, not just the staged request reader.
local live=machine("audio");live.modern=true
ok,why=live.boot("ok",A);check(ok,tostring(why))
live.remoteMain=A;live.syncTarget=B;live.syncSender=77
ok,why=live.boot("ok",B);check(ok and not live.rebooted and #live.requests==1,"foreign Core request ignored")
live.syncSender=2
ok,why=live.boot("offline",B)
check(ok and not live.rebooted and live.fs.exists(live.root.."/"..A.."/.ready"),"live network failure retains running commit")
check(#live.requests<=2,"failed live sync backed off")
ok,why=live.boot("ok",B)
check(not ok and live.rebooted and live.files[live.root.."/.requested"]==B,"validated Core request stages then reboots")
check(live.fs.exists(live.root.."/"..A.."/.ready"),"previous commit remains until candidate ready")
live.syncTarget=nil;live.remoteMain=C
ok,why=live.boot("offline",C)
check(ok and #live.requests==0 and live.launches[1][1]==B,"live request pins target across reboot")
-- A new client also updates to an older/incompatible Core without
-- treating its status as valid flight state or saving its ID as authority.
local newcomer=machine("audio");newcomer.modern=true;newcomer.noArgs=true
newcomer.settings={['wecruise.role']='audio'}
ok,why=newcomer.boot("ok",A);check(ok,tostring(why))
newcomer.remoteMain=A;newcomer.syncTarget=B;newcomer.syncSender=77
ok,why=newcomer.boot("ok",B);check(ok and not newcomer.rebooted,"first client does not act on an unobserved update target")
newcomer.advertise=true
ok,why=newcomer.boot("ok",B)
check(not ok and newcomer.rebooted and newcomer.files[newcomer.root.."/.requested"]==B,"observed incompatible Core can supply its software")
check(newcomer.settings['wecruise.last_core']==nil,"incompatible discovery does not grant remembered authority")
-- A retained confirmed package can be selected by the configured Core
-- without HTTP and without rewriting its immutable readiness marker.
local reserve=machine("audio");reserve.modern=true
ok,why=reserve.boot("ok",A);check(ok,tostring(why))
ok,why=reserve.boot("ok",B);check(ok,tostring(why))
local marker=reserve.files[reserve.root.."/"..A.."/.ready"]
reserve.remoteMain=B;reserve.syncTarget=A;reserve.syncSender=2
ok,why=reserve.boot("offline",B)
check(not ok and reserve.rebooted and reserve.files[reserve.root.."/.requested"]==A,"cached Core target can stage offline")
reserve.syncTarget=nil
ok,why=reserve.boot("offline",B)
check(ok and #reserve.requests==0 and reserve.launches[1][1]==A,"retained confirmed target starts without network")
check(reserve.files[reserve.root.."/"..A.."/.ready"]==marker and reserve.fs.exists(reserve.root.."/"..B.."/.ready"),"ready markers and newer reserve retained")
-- Core keeps the same checkpoint through installation and refuses a reserve
-- that cannot read the current checkpoint schema.
local core=machine('core')
core.files['/blackbox.txt']='checkpoint'
core.checkpoint={schema=1,phase='HOLD',authorized=false}
core.readable='1'
ok,why=core.boot('ok',A);check(ok,tostring(why))
core.readable='1,2';core.checkpoint.schema=2
ok,why=core.boot('crash',B);check(not ok and not core.rebooted,'schema-incompatible reserve stays stopped')
check(core.files['/data/blackbox.txt']=='checkpoint','checkpoint never overwritten')
ok,why=core.boot('offline',B);check(not ok and #core.launches==0,'no compatible package starts with a known incompatible checkpoint')
core.readable='1,2'
ok,why=core.boot('ok',C);check(ok,tostring(why))
check(core.files['/data/blackbox.txt']=='checkpoint','same authority data retained when compatible software starts')

-- The installed package must advertise the current schema in its actual
-- source header. A mocked header alone misses comment-stripping regressions.
local actualFile=assert(io.open('core/domination_blackbox.lua','r'))
local actualBlackbox=actualFile:read('*a');actualFile:close()
local declared=assert(actualBlackbox:match('%-%- wecruise%-checkpoint%-readable: ([%d,]+)'),'missing shipped checkpoint metadata')
local upgrade=machine('core')
upgrade.files['/blackbox.txt']='checkpoint'
upgrade.checkpoint={schema=2,phase='HOLD',authorized=false}
upgrade.readable='1,2'
ok,why=upgrade.boot('ok',A);check(ok,tostring(why))
upgrade.readable=declared
ok,why=upgrade.boot('ok',B);check(ok,tostring(why))
check(upgrade.launches[1][1]==B and upgrade.fs.exists(upgrade.root..'/'..B..'/.ready'),'shipped schema metadata permits upgrading a schema-2 saved flight')
check(upgrade.files['/data/blackbox.txt']=='checkpoint','schema-2 checkpoint retained across upgrade')

-- Use the actual historical root loaders, not a mock reimplementation.
for i,rev in ipairs({'e4bc0e5','1b028af'}) do
 local old=arg and arg[i] and io.open(arg[i],"r") or io.popen('git show '..rev..':boot/wecruise_boot.lua','r')
 assert(old,"Missing historical bootstrap fixture: "..rev)
 local oldSource=old:read('*a');assert(old:close())
 check(oldSource:find('wecruise%-bootstrap%-revision:'),'historical A/B root available')
 local installed=machine('audio')
 installed.loader=oldSource
 installed.files['/wecruise_boot.lua']=oldSource
 installed.files['/startup.lua']='shell.execute("/wecruise_boot.lua","audio","2","speaker name")\n'
 installed.files['/announcments/custom.dfpwm']='custom'
 ok,why=installed.boot('ok',A);check(ok,tostring(why))
 check(installed.fs.exists('/.wecruise/bootstrap/A.pending'),'historical loader staged v4')
 -- Power fails during the first attempted root/startup replacement. A
 -- working old startup or the temporary CraftOS recovery remains.
 ok,why=installed.boot('startup-disk',A);check(ok,tostring(why))
 check(installed.fs.exists('/startup.lua') and installed.fs.exists('/startup/99-wecruise-recovery.lua'),'failed replacement leaves startup and recovery')
 ok,why=installed.boot('offline',A);check(ok,tostring(why))
 check(installed.files['/startup.lua']=='shell.execute("/wecruise_boot.lua")\n','actual legacy loader installed final argument-free startup')
 check(installed.files['/wecruise_boot.lua']==source,'root boot file replaced')
 check(not installed.fs.exists('/.wecruise/bootstrap') and not installed.fs.exists('/.wecruise/launch.lua'),'A/B and launcher retired')
 check(not installed.fs.exists('/startup/99-wecruise-recovery.lua'),'temporary migration recovery removed')
 check(installed.settings['wecruise.role']=='audio' and installed.settings['wecruise.peripheral']=='speaker name','role and peripheral persisted')
 check(installed.files['/audio/announcements/custom.dfpwm']=='custom','user sound migrated unchanged')
 installed.noArgs=true;installed.loader=nil;installed.modern=true
 ok,why=installed.boot('disabled',A);check(ok,tostring(why));check(#installed.requests==0,'autoupdate=false performs no HTTP')
end
-- Current entrypoints have no required ID. Legacy clients with no saved
-- ID still discover before launch; known local installs can boot offline.
for _,role in ipairs({'core','bridge','passenger','audio'}) do
 local fresh=machine(role);fresh.modern=true;fresh.noArgs=true;fresh.useBus=true
 fresh.settings={['wecruise.role']=role}
 ok,why=fresh.boot('ok',A);check(ok,tostring(why))
 check(#fresh.launches==1 and fresh.launches[1][1]==A and fresh.launches[1][2]==nil,'role launches without any ID: '..role)
 local have=false
 for _,url in ipairs(fresh.requests) do
  if url:find('/'..A..'/src/shared/domination_bus.lua',1,true) then have=true end
 end
 check(have,'shared bus downloaded from exact role commit')
 if role=='audio' or role=='passenger' then
  for _,name in ipairs({'domination_audio_service.lua','domination_audio_events.lua','domination_audio_player.lua'}) do
   local found=false;for _,url in ipairs(fresh.requests) do if url:find('/'..A..'/src/shared/'..name,1,true) then found=true end end
   check(found and fresh.fs.exists(fresh.root..'/'..A..'/'..name),'shared audio dependency installed: '..role..'/'..name)
  end
 end
end
local discovered=machine('bridge');discovered.discover=17
ok,why=discovered.boot('ok',A);check(ok,tostring(why))
check(discovered.settings['wecruise.role']=='bridge' and discovered.settings['wecruise.last_core']==17 and discovered.launches[1][2]=='17','legacy reserve uses actual discovered Core')
discovered.noArgs=true;discovered.discover=18
ok,why=discovered.boot('offline',A);check(ok,tostring(why))
check(discovered.launches[1][2]=='18','legacy reserve follows replacement Core')
print("PASS: "..count.." boot updater assertions")
