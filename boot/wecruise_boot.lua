-- wecruise-bootstrap-api: 1
-- wecruise-bootstrap-revision: 8
-- The revision header is only for the old A/B loader to reach this migration.
local API="https://api.github.com/repos/Crispy-Monke-eSports/WeCruise"
local RAW="https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/"
local roleByteLimit=1048576
local roles={
 core={"domination_core","domination_config","domination_blackbox","domination_bus"},
 bridge={"domination_bridge","domination_bus"},
 passenger={"domination_display","domination_bus"},
 audio={"domination_audio","domination_bus"}
}
local inner=rawget(_ENV,"wecruise_boot_inner")==true
local slot=rawget(_ENV,"wecruise_boot_slot")
local supplied={...}
local role=(settings and settings.get("wecruise.role")) or supplied[1]
local required=assert(roles[role],"Set once: set wecruise.role core|bridge|passenger|audio")
local function validId(id)
 return type(id)=="number" and id>=0 and id<=9007199254740991 and id%1==0 and id~=os.getComputerID()
end
local function remember(key,value)
 if settings and settings.get(key)~=value then
  settings.set(key,value);assert(settings.save(),"Cannot save WeCruise settings")
 end
end
remember("wecruise.role",role)
if role~="core" and validId(tonumber(supplied[2])) and not validId(settings.get("wecruise.last_core")) then
 remember("wecruise.last_core",tonumber(supplied[2]))
end
if (role=="passenger" or role=="audio") and supplied[3] and not settings.get("wecruise.peripheral") then
 remember("wecruise.peripheral",supplied[3])
end
local root="/.wecruise/versions/"..role
local entry=required[1]..".lua"
local syncProtocol="wecruise.lz01.update.1"
local function log(message) print("[BOOT "..role.."] "..tostring(message)) end
local function autoEnabled() return not settings or settings.get("wecruise.autoupdate",true)~=false end
local function join(a,b)return a.."/"..b end
local function hash(s)return type(s)=="string" and #s==40 and s:match("^[0-9a-f]+$")~=nil end
local function close(h)if h then pcall(h.close) end end
local function read(p)
 local h=assert(fs.open(p,"rb"),"Cannot read "..p)
 local ok,s=pcall(h.readAll);close(h);assert(ok and type(s)=="string","Read failed "..p);return s
end
local function write(p,s)
 local h=assert(fs.open(p,"wb"),"Cannot write "..p)
 local ok,e=pcall(h.write,s);local closed,why=pcall(h.close)
 assert(ok,e);assert(closed,why);assert(read(p)==s,"Write verification failed "..p)
end

local function manifest(dir)
 if not fs.isDir(dir) or not fs.exists(join(dir,".manifest")) then return false end
 local names,count,total={},0,0
 for line in read(join(dir,".manifest")):gmatch("[^\n]+") do
  local n,h,size=line:match("^([%w_]+%.lua) ([0-9a-f]+) (%d+)$");size=tonumber(size)
  if not n or not hash(h) or not size or size<=0 or size>131072 or names[n] then return false end
  names[n]=true;count=count+1;total=total+size
  local p=join(dir,n)
  if not fs.exists(p) or fs.isDir(p) or fs.getSize(p)~=size or not loadfile(p,"t",{}) then return false end
 end
 if count>48 or total>roleByteLimit then return false end
 for _,n in ipairs(required) do if not names[n..".lua"] then return false end end
 return true
end
-- Ready markers are generation-numbered and never removed before promotion.
local function readyGeneration(commit)
 if not hash(commit) then return nil end
 local dir=join(root,commit)
 local ok,g=pcall(function()
  if not fs.exists(join(dir,".ready")) or not manifest(dir) then return nil end
  local h,num=read(join(dir,".ready")):match("^([0-9a-f]+) (%d+)\n$");num=tonumber(num)
  if h==commit and num and num>0 and num<9007199254740991 then return num end
 end)
 return ok and g or nil
end
local function confirmed(exclude)
 local best,gen=nil,0
 if not fs.isDir(root) then return best,gen end
 for _,n in ipairs(fs.list(root)) do
  if hash(n) and n~=exclude then
   local g=readyGeneration(n)
   if g and (g>gen or (g==gen and n>(best or ""))) then best,gen=n,g end
  end
 end
 return best,gen
end
local function get(url,limit)
 local h,why,failed=http.get({url=url,binary=true,redirect=false,timeout=8,
  headers={["User-Agent"]="WeCruise-boot",["Accept"]="application/vnd.github+json",["Cache-Control"]="no-cache"}})
 if not h then
  local code;if failed then local ok,value=pcall(failed.getResponseCode);if ok then code=value end end
  close(failed);error("HTTP "..(code and tostring(code).." " or "")..tostring(why).." ("..url..")",0)
 end
 local ok,s=pcall(function()
  assert(h.getResponseCode()==200,"Unexpected HTTP status")
  local chunks,size={},0
  while true do
   local p=h.read(math.min(8192,limit+1-size))
   if not p or p=="" then break end
   assert(type(p)=="string","Invalid response")
   size=size+#p;assert(size<=limit,"Response too large");chunks[#chunks+1]=p
  end
  return table.concat(chunks)
 end)
 close(h);if not ok then error(s,0) end;return s
end
local function json(url)
 local t=textutils.unserializeJSON(get(url,262144));assert(type(t)=="table","Invalid GitHub JSON");return t
end

local function rejected(commit)
 local dir=join(root,commit)
 return fs.exists(join(dir,".trying")) and not readyGeneration(commit)
end
local function syntax(body,path)
 assert(load(body,"@"..path,"t",{}),"Invalid Lua: "..path)
 return body
end
local function getMain()
 local ref=json(API.."/git/ref/heads/main")
 assert(ref.object and ref.object.type=="commit" and hash(ref.object.sha),"Invalid main reference")
 return ref.object.sha
end
local function validBootstrap(body)
 -- Old commits can still be requested by an old running Core, but must
 -- never replace the argument-free root loader with an A/B loader.
 return type(body)=="string" and
  body:match("^%-%- wecruise%-bootstrap%-api: 1\n") and
  (tonumber(body:match("\n%-%- wecruise%-bootstrap%-revision: (%d+)\n")) or 0)>=4
end
local targetCommit
local function prepare(commit)
 targetCommit=commit;commit=commit or getMain();assert(hash(commit),"Invalid commit");targetCommit=commit
 if readyGeneration(commit) then return commit end
 assert(not rejected(commit),"Previous start failed for "..commit)
 local dest=join(root,commit)
 if manifest(dest) then return commit end
 local list=json(API.."/contents/"..role.."?ref="..commit)
 assert(#list>0 and #list<=48,"Invalid role listing")
 local loader=get(RAW..commit.."/boot/wecruise_boot.lua",131072)
 local currentLayout=validBootstrap(loader)
 local files,names,total={}, {},0
 local function add(f,dir)
  assert(f.type=="file" and f.name:match("^[%w_]+%.lua$") and f.path==dir.."/"..f.name,"Unexpected Lua path")
  assert(not names[f.name] and hash(f.sha),"Duplicate or invalid blob")
  assert(type(f.size)=="number" and f.size%1==0 and f.size>0 and f.size<=131072,"Invalid size")
  total=total+f.size;assert(total<=roleByteLimit,"Role too large")
  names[f.name]=true;files[#files+1]=f
 end
 local shared,sharedNames={},{}
 if currentLayout then
  local audioClient=role=="audio" or role=="passenger"
  for _,f in ipairs(json(API.."/contents/src/shared?ref="..commit)) do
   if f.name=="domination_bus.lua" or (audioClient and
    (f.name=="domination_audio_service.lua" or f.name=="domination_audio_events.lua" or f.name=="domination_audio_player.lua")) then
    shared[#shared+1]=f;sharedNames[f.name]=true
   end
  end
 end
 for _,f in ipairs(list) do
  assert(type(f)=="table" and type(f.name)=="string","Invalid directory entry")
  local shim=currentLayout and (sharedNames[f.name] or f.name=="domination_bridge_view.lua")
  if f.name:match("%.lua$") and not shim then add(f,role) end
 end
 for _,f in ipairs(shared) do add(f,"src/shared") end
 for _,name in ipairs(required) do assert(names[name..".lua"],"Missing required file "..name) end
 local stage=join(root,".partial");local lines={}
 fs.makeDir(root)
 if fs.exists(stage) then fs.delete(stage) end
 fs.makeDir(stage)
 if fs.getFreeSpace then
  local free=fs.getFreeSpace(stage);local needed=total+#loader+8192
  assert(type(free)~="number" or free>=needed,"Insufficient disk space: "..tostring(free).." free, "..needed.." needed for update; retained package and flight data untouched")
 end
 for first=1,#files,4 do
  local jobs={}
  for i=first,math.min(first+3,#files) do
   local f=files[i]
   jobs[#jobs+1]=function()
    local body=get(RAW..commit.."/"..f.path,f.size)
    assert(#body==f.size,"Incomplete "..f.name)
    write(join(stage,f.name),syntax(body,f.name))
    lines[#lines+1]=f.name.." "..f.sha.." "..f.size
   end
  end
  parallel.waitForAll(table.unpack(jobs))
 end
 table.sort(lines);write(join(stage,".manifest"),table.concat(lines,"\n").."\n")
 if validBootstrap(loader) then write(join(stage,".boot.lua"),syntax(loader,"bootloader")) end
 assert(manifest(stage),"Incomplete installation")
 if fs.exists(dest) then fs.delete(dest) end
 fs.move(stage,dest)
 return commit
end
local function boundedPrepare(commit)
 local selected,why
 local ok,e=pcall(function()
  parallel.waitForAny(function() selected=prepare(commit) end,function()sleep(120);why="update deadline (120 seconds)" end)
 end)
 if not ok and e=="Terminated" then error(e,0) end
 return selected,ok and why or e
end
local data="/data";local audio="/audio";local ann=audio.."/announcements"
local function normalized(p)return "/"..fs.combine("",p):gsub("^/+","") end
local function blackbox(n)
 return n=="blackbox.txt" or n=="blackbox.txt.pending" or n=="blackbox.txt.tmp" or n=="blackbox.txt.bak" or n=="blackbox.txt.invalid"
end
local function legacyDataName(n)
 return n=="domination_preflight.txt" or n=="domination_logs" or
  n:match("^domination_[%w_%-]+%.log$") or n:match("^domination_[%w_%-]+%.csv$")
end
local function move(from,to,strict)
 if not fs.exists(from) then return end
 if fs.exists(to) then
  if strict then error("Persistent data conflict; reconcile "..from.." and "..to,0) end
  print("WeCruise: keeping conflicting "..from);return
 end
 log("Migrating "..from.." -> "..to)
 fs.move(from,to);assert(fs.exists(to),"Migration failed "..from)
end
local function migrate()
 fs.makeDir(data)
 -- Detect conflicts before moving any checkpoint transaction files.
 for _,n in ipairs({"blackbox.txt","blackbox.txt.pending","blackbox.txt.tmp","blackbox.txt.bak","blackbox.txt.invalid"}) do
  if fs.exists("/"..n) and fs.exists(join(data,n)) then error("Blackbox conflict: "..n,0) end
 end
 for _,n in ipairs({"blackbox.txt.pending","blackbox.txt.tmp","blackbox.txt.bak","blackbox.txt.invalid","blackbox.txt"}) do move("/"..n,join(data,n),true) end
 for _,n in ipairs(fs.list("/")) do
  if legacyDataName(n) then move("/"..n,join(data,n),false) end
 end
 if role=="audio" then
  fs.makeDir(audio);fs.makeDir(ann)
  local events={before_departure=true,departure=true,before_arrival=true,descent=true,arrival=true}
  for _,n in ipairs(fs.list("/")) do
   local p="/"..n
   if n:lower():match("%.dfpwm$") and not fs.isDir(p) then move(p,join(events[n:sub(1,-7)] and ann or audio,n),false) end
  end
  for _,dir in ipairs({"/announcments","/announcements","/anouncment","/audio/announcments","/audio/anouncment"}) do
   if fs.isDir(dir) then
    for _,n in ipairs(fs.list(dir)) do
     local p=join(dir,n)
     if n:lower():match("%.dfpwm$") and not fs.isDir(p) then move(p,join(ann,n),false) end
    end
    if #fs.list(dir)==0 then fs.delete(dir) end
   end
  end
 end
end

local migrated="/.wecruise/.data-migrated"
if not fs.exists(migrated) then
 migrate()
 fs.makeDir("/.wecruise")
 write(migrated,"1\n")
end
local function oldCheckpointFS()
 local function path(p)
  local q=normalized(p);return blackbox(q:sub(2)) and data..q or p
 end
 local proxy=setmetatable({}, {__index=fs})
 for _,k in ipairs({"exists","getSize","open","delete"}) do
  local fn=fs[k];proxy[k]=function(p,...)return fn(path(p),...) end
 end
 proxy.move=function(a,b)return fs.move(path(a),path(b)) end
 return proxy
end
-- Read only metadata, never execute a target package to inspect its data
-- compatibility. The application's own checkpoint validator remains authoritative.
local function checkpointInfo()
 if role~="core" then return nil end
 for _,suffix in ipairs({".pending",".tmp",".bak",".invalid"}) do
  if fs.exists(data.."/blackbox.txt"..suffix) then return nil,"Interrupted checkpoint transaction" end
 end
 local p=data.."/blackbox.txt"
 if not fs.exists(p) then return nil,nil,true end
 local ok,d=pcall(function()
  assert(fs.getSize(p)<=32768,"Checkpoint too large")
  return textutils.unserialize(read(p))
 end)
 if not ok or type(d)~="table" or type(d.schema)~="number" or d.schema%1~=0 then return nil,"Unreadable checkpoint" end
 return d
end
local function supportsCheckpoint(commit,schema)
 local dir=commit and join(root,commit) or ""
 local path=dir.."/domination_blackbox.lua"
 if not fs.exists(path) then return false end
 local ok,body=pcall(read,path)
 if not ok then return false end
 local declared=body:match("%-%- wecruise%-checkpoint%-readable: ([%d,]+)")
 if not declared then return schema==1 end
 for v in declared:gmatch("%d+") do if tonumber(v)==schema then return true end end
 return false
end
local function compatible(commit)
 local d=checkpointInfo()
 -- Corrupt data is handled by the current Core fault path, not by guessing
 -- another version. Only a known incompatible schema prevents launch.
 if not d then return true end
 return supportsCheckpoint(commit,d.schema)
end

local startup="/startup.lua"
local rootBoot="/wecruise_boot.lua"
local recovery="/startup/99-wecruise-recovery.lua"
local startupBody='shell.execute("/wecruise_boot.lua")\n'
local function installStartup(commit)
 if not autoEnabled() or not commit then return end
 local dir=join(root,commit)
 local new=join(dir,".boot.lua")
 local body
 if fs.exists(new) then body=read(new)
 elseif inner and (slot=="A" or slot=="B") then body=read("/.wecruise/bootstrap/"..slot..".lua")
 elseif fs.exists(rootBoot) then body=read(rootBoot) end
 if not validBootstrap(body) then return end
 syntax(body,"root loader")
 if fs.exists(rootBoot) and read(rootBoot)==body and fs.exists(startup) and read(startup)==startupBody and not fs.exists(recovery) and not fs.exists("/.wecruise/launch.lua") and not fs.exists("/.wecruise/bootstrap") then return end
 assert(settings and settings.get("wecruise.role")==role,"Role not saved")
 -- CraftOS also runs programs in /startup/. Install that recovery path
 -- before removing either old file. The recovery uses the already ready
 -- package, not the network or old selector.
 fs.makeDir("/startup")
 local backupBoot=join(dir,".boot.lua")
 if not fs.exists(backupBoot) then write(backupBoot,body) end
 if not fs.exists(recovery) then
  local fallback='if not fs.exists("/startup.lua") or not fs.exists("/wecruise_boot.lua") then shell.execute("'..backupBoot..'") end\n'
  local tmp="/.wecruise/.startup-recovery.tmp"
  write(tmp,fallback)
  fs.move(tmp,recovery)
 end
 local function replace(path,content)
  local tmp=path..".wecruise.tmp"
  write(tmp,content)
  if fs.exists(path) then fs.delete(path) end
  fs.move(tmp,path)
  assert(read(path)==content,"Cannot install "..path)
 end
 if not fs.exists(rootBoot) or read(rootBoot)~=body then replace(rootBoot,body) end
 if not fs.exists(startup) or read(startup)~=startupBody then replace(startup,startupBody) end
 fs.delete(recovery)
 for _,path in ipairs({"/.wecruise/bootstrap","/.wecruise/launch.lua","/startup.lua.wecruise.bak"}) do
  if fs.exists(path) then fs.delete(path) end
 end
end
local function cleanup(active)
 local reserve=confirmed(active)
 for _,name in ipairs(fs.list(root)) do
  if hash(name) and name~=active and name~=reserve then fs.delete(join(root,name)) end
 end
end
local function activate(commit,generation)
 local dir=join(root,commit)
 local tmp=join(dir,".ready.tmp")
 local marker=commit.." "..string.format("%.0f",generation+1).."\n"
 write(tmp,marker);fs.move(tmp,join(dir,".ready"))
 assert(readyGeneration(commit),"Cannot confirm installation")
 if fs.exists(join(dir,".trying")) then fs.delete(join(dir,".trying")) end
end
local function discoverCore()
 local cached=settings.get("wecruise.last_core")
 if not rednet or not peripheral then
  assert(validId(cached),"Attach a modem to discover Core")
  return cached
 end
 local function openModems()
  local wireless,wired={},{}
  for _,side in ipairs({"left","right","top","bottom","front","back"}) do
   if peripheral.getType(side)=="modem" then
    local ok,m=pcall(peripheral.wrap,side)
    if ok and m then
     local good,isWireless=pcall(m.isWireless)
     if good then local group=isWireless and wireless or wired;group[#group+1]=side end
    end
   end
  end
  for _,side in ipairs(#wireless>0 and wireless or wired) do pcall(rednet.open,side) end
 end
 while true do
  openModems()
  local found;local untilTime=os.clock()+2
  repeat
   local id,p=rednet.receive("wecruise.lz01.fcs.2",math.max(0,untilTime-os.clock()))
   if not id then break end
   if validId(id) and type(p)=="table" and p.system=="LZ01_DOMINATION" and p.version==2 and p.to==nil
    and (p.kind=="status" or p.kind=="presence") and type(p.body)=="table" and p.body.coreId==id then
    assert(not found or found==id,"Multiple Core computers detected; stop duplicate Core")
    found=id
   end
  until os.clock()>=untilTime
  if found then remember("wecruise.last_core",found);return found end
  -- Offline restart of a previously connected client: never issue orders
  -- before fresh status/session from that Core. Do not select an arbitrary ID.
  if validId(cached) then return cached end
  print("Inväntar Core");sleep(2)
 end
end

local request=join(root,".requested")
local previous,generation=confirmed()
local function updateStatus(running,state,detail)
 local message=table.concat({"role="..role,"target="..tostring(targetCommit or "unknown"),"previous="..tostring(previous or "root"),"running="..tostring(running or "root"),"state="..state,"detail="..tostring(detail or "")},"\n").."\n"
 local ok,e=pcall(function()fs.makeDir("/.wecruise");write("/.wecruise/update-status.txt",message)end)
 if not ok then log("Cannot save update status: "..tostring(e)) end
end
local selected,why
if autoEnabled() then
 if fs.exists(request) then
  local ok,commit=pcall(function()
   local target=read(request);fs.delete(request)
   if hash(target) and not rejected(target) and manifest(join(root,target)) then return target end
  end)
  if ok then selected=commit;targetCommit=commit else log("Ignoring invalid staged request: "..tostring(commit)) end
 end
 if not selected then selected,why=boundedPrepare() end
end
local chosen=selected or previous
if not selected and why then log("Update deferred: "..tostring(why)) end
local function oldDataPaths(dir)
 local box=join(dir,"domination_blackbox.lua")
 return fs.exists(box) and read(box):find("'/blackbox.txt'",1,true)~=nil
end
local function workingVersion(commit)
 if commit then return compatible(commit) end
 local d,err=checkpointInfo()
 return not d and not err
end
if role=="core" and not workingVersion(chosen) then
 if not previous or not compatible(previous) then updateStatus(nil,"blocked","No compatible Core package; checkpoint untouched") end
 assert(previous and compatible(previous),"No compatible Core package; checkpoint untouched")
 why="Selected package cannot read current checkpoint schema";chosen=previous
end
local candidate=chosen and not readyGeneration(chosen)
if candidate then
 local marked,e=pcall(write,join(join(root,chosen),".trying"),chosen.."\n")
 if not marked then
  assert(previous and (role~="core" or compatible(previous)),e)
  log("Cannot record trial; retaining confirmed version")
  why=tostring(e);chosen,candidate=previous,false
 end
end
updateStatus(chosen,not autoEnabled() and "disabled" or why and "deferred" or candidate and "trial" or "confirmed",why)
local dir=chosen and join(root,chosen) or ""
local path=join(dir,entry)
local modern=role=="core" or read(path):find("-- wecruise-auto-discovery",1,true)
local peer=settings.get("wecruise.last_core")
if role~="core" and not modern then peer=discoverCore() end
local env=setmetatable({}, {__index=_ENV});env._G=env
-- Only a still-installed old package requires root-path translation.
env.fs=oldDataPaths(dir) and oldCheckpointFS() or fs
env.wecruise_program_commit=chosen
env.wecruise_core_id=peer
env.wecruise_peripheral=settings.get("wecruise.peripheral")
env.require,env.package=require("cc.require").make(env,dir~="" and dir or "/")
local normal=env.require
local bus
env.require=function(n)
 if n:match("^domination_") or n:match("^wecruise_") then
  assert(fs.exists(join(dir,n..".lua")),"Missing local module "..n)
 end
 if n=="domination_bus" then
  if not bus then local module=normal(n);bus=type(module)=="function" and module(role) or module end
  return bus
 end
 return normal(n)
end
local chunk=assert(loadfile(path,"t",env))
local ready=false
env.wecruise_boot_ready=function()
 if ready then return end
 ready=true
end
local function runApplication()
 if modern then return chunk() end
 return chunk(tostring(peer),env.wecruise_peripheral)
end
local function maintain()
 while not ready do sleep(.1) end
 if candidate then activate(chosen,generation);updateStatus(chosen,"confirmed") end
 -- Inform a legacy selector only after confirming the app; it must
 -- never run a second Core in this same startup process.
 local confirm=rawget(_ENV,"wecruise_boot_confirm")
 if confirm then confirm() end
 installStartup(chosen)
 if candidate then cleanup(chosen) end
 if chosen then
  -- Old pin data contains no flight state and must never select a version.
  local pin=join(root,".rollback-active");if fs.exists(pin) then fs.delete(pin) end
 end
end
local function coordinate()
 if not rednet or not chosen or not readyGeneration(chosen) then return end
 if role=="core" then
  while true do
   pcall(rednet.broadcast,{system="LZ01_DOMINATION",kind="target",commit=chosen,role="core",state="confirmed"},syncProtocol)
   sleep(5)
  end
 end
 local lastTarget,retry
 local observed,observedCommit,observedAt
 while true do
  local id,p,topic=rednet.receive(nil,5)
  if validId(id) and type(p)=="table" and p.system=="LZ01_DOMINATION" then
   if topic=="wecruise.lz01.fcs.2" and p.version==2 and p.to==nil and p.kind=="status"
    and type(p.body)=="table" and p.body.coreId==id and hash(p.body.gitCommit) then
    -- Observational only: even an incompatible Core may advertise the
    -- pinned software needed to become compatible. This cannot grant orders.
    observed,observedCommit,observedAt=id,p.body.gitCommit,os.clock()
   elseif topic==syncProtocol and p.kind=="target" and p.role=="core" and p.state=="confirmed"
    and hash(p.commit) and p.commit~=chosen and autoEnabled() then
    local known=settings.get("wecruise.last_core")
    local discovered=id==observed and p.commit==observedCommit and os.clock()-observedAt<5
    if (known==id or discovered) and (p.commit~=lastTarget or os.clock()>=retry) then
     lastTarget=p.commit;retry=os.clock()+60
     local target,why=boundedPrepare(p.commit)
     local current=settings.get("wecruise.last_core")
     if target and (current==id or (discovered and current==known)) then
      local saved,e=pcall(write,request,target)
      if saved then os.reboot() else log("Client sync deferred: "..tostring(e)) end
     elseif why then log("Client sync deferred: "..tostring(why));updateStatus(chosen,"deferred",why) end
    end
   end
  end
 end
end
local began=rawget(_ENV,"wecruise_boot_started")
local cwd=shell.dir();shell.setDir("")
if began then began() end
local result
local ok,e=pcall(function()
 parallel.waitForAny(function()result=runApplication()end,function()
  local good,why=pcall(maintain)
  if not good and why=="Terminated" then error(why,0) end
  if not good then log("Startup maintenance deferred: "..tostring(why)) end
  while true do
   local good,why=pcall(coordinate)
   if not good and why=="Terminated" then error(why,0) end
   if not good then log("Client coordination deferred: "..tostring(why)) end
   sleep(5)
  end
 end)
end)
shell.setDir(cwd)
-- Never start two applications in this process. A failed trial is
-- durably rejected; only a compatible, confirmed reserve may restart.
if candidate and (ok or e~="Terminated") and not readyGeneration(chosen)
 and previous and (role~="core" or (select(2,checkpointInfo())==nil and compatible(previous))) then
 updateStatus(previous,"trial_failed",e or "New package did not initialize")
 log("New package did not initialize, rebooting to reserve")
 os.reboot()
end
if not ok then error(e,0) end
return result
