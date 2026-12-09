-- wecruise-bootstrap-api: 1
-- wecruise-bootstrap-revision: 3
-- Stable root entry plus two independently verified bootloader slots.
-- Managed programs live in commit directories, not at root.
local API="https://api.github.com/repos/Crispy-Monke-eSports/WeCruise"
local RAW="https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/"
local roles={
 core={"domination_core","domination_avoidance","domination_balloons","domination_blackbox","domination_bus","domination_config","domination_control","domination_engine","domination_math","domination_mission","domination_performance","domination_radar","domination_sensors","domination_vertical"},
 bridge={"domination_bridge","domination_bridge_graphics","domination_bridge_view","domination_bus"},
 passenger={"domination_display","domination_bus","domination_display_pages"},
 audio={"domination_audio","domination_audio_events","domination_audio_player","domination_bus","wecruise_announcement"}
}
-- The role is local configuration, never inferred from a remote packet.
local args={...};local supplied=table.remove(args,1)
local role=supplied or (settings and settings.get("wecruise.role"))
local required=assert(roles[role],"Configure once: wecruise_boot core|bridge|passenger|audio")
local function validId(id)
 return type(id)=="number" and id>=0 and id<=9007199254740991 and id%1==0 and id~=os.getComputerID()
end
local function remember(key,value)
 if not settings or not settings.set or not settings.save then return end
 if settings.get(key)~=value then settings.set(key,value);assert(settings.save(),"Cannot save WeCruise settings") end
end
assert(#args<=((role=="audio" or role=="passenger") and 2 or 1),"Too many arguments")
local peer=tonumber(args[1])
if args[1]~=nil then assert(validId(peer),"Invalid peer computer ID") end
remember("wecruise.role",role)
if peer then
 remember(role=="core" and "wecruise.legacy_captain" or "wecruise.last_core",peer)
elseif role=="core" and settings then
 local legacy=settings.get("wecruise.legacy_captain")
 if validId(legacy) then args[1]=tostring(legacy) end
end
if role=="audio" or role=="passenger" then
 if args[2] then remember("wecruise.peripheral",args[2])
 elseif settings then local name=settings.get("wecruise.peripheral");if type(name)=="string" and name~="" then args[2]=name end end
end
-- Explicit numeric arguments remain a migration/diagnostic override.
-- Normal clients discover the only Core in the ship network at startup.
local function discoverCore()
 assert(rednet and peripheral,"Attach a modem to discover Core")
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
 local cached=settings and settings.get("wecruise.last_core")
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
if role~="core" and not peer then peer=discoverCore();args[1]=tostring(peer) end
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
-- Check literal local dependencies as part of package validation. No
-- module is executed here; dynamic names still fail in isolated require.
local function dependencies(bodies,names)
 for name,body in pairs(bodies) do
  for _,dep in body:gmatch("require%s*%(?%s*(['\"])([%w_]+)%1") do
   if (dep:match("^domination_") or dep:match("^wecruise_")) and not names[dep..".lua"] then
    return false,name.." requires missing "..dep..".lua"
   end
  end
 end
 return true
end
local function manifest(dir,expected)
 if not fs.isDir(dir) or not fs.exists(join(dir,".manifest")) then return false end
 local raw=read(join(dir,".manifest"));if expected and raw~=expected then return false end
 local names,bodies,count,total={},{},0,0
 for line in raw:gmatch("[^\n]+") do
  local n,h,size=line:match("^([%w_]+%.lua) ([0-9a-f]+) (%d+)$");size=tonumber(size)
  if not n or not hash(h) or not size or size<=0 or size>131072 or names[n] then return false end
  names[n]=true;count=count+1;total=total+size
  local p=join(dir,n)
  if not fs.exists(p) or fs.isDir(p) or fs.getSize(p)~=size or not loadfile(p,"t",{}) then return false end
  bodies[n]=read(p)
 end
 if count>48 or total>524288 then return false end
 if not dependencies(bodies,names) then return false end
 for _,n in ipairs(required) do if not names[n..".lua"] then return false end end
 for _,n in ipairs(fs.list(dir)) do
  if not names[n] and n~=".manifest" and n~=".ready" and n~=".ready.tmp" and n~=".trying" then return false end
 end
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
 local h,why,failed=http.get({url=url,binary=true,redirect=false,timeout=4,
  headers={["User-Agent"]="WeCruise-boot",["Accept"]="application/vnd.github+json"}})
 if not h then close(failed);error("HTTP: "..tostring(why),0) end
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
-- A/B bootstrap. The original root file remains an immutable recovery
-- entry; startup may migrate after application readiness.
local bootRevision=3
local bootDir="/.wecruise/bootstrap"
local inner=rawget(_ENV,"wecruise_boot_inner")==true
local runningSlot=rawget(_ENV,"wecruise_boot_slot")
local bootStarted=rawget(_ENV,"wecruise_boot_started")
local bootConfirm=rawget(_ENV,"wecruise_boot_confirm")
local function bodyRevision(body)
 if type(body)~="string" or #body>131072 or not body:match("^%-%- wecruise%-bootstrap%-api: 1\n") then return nil end
 local n=tonumber(body:match("\n%-%- wecruise%-bootstrap%-revision: (%d+)\n"))
 if n and n>=1 and n<=2147483647 and n%1==0 then return n end
end
local function slotPath(slot,suffix)return join(bootDir,slot..suffix) end
local function slotInfo(slot,marker)
 local ok,info=pcall(function()
  local p=slotPath(slot,".lua")
  local raw=read(slotPath(slot,marker))
  local rev,commit,size=raw:match("^(%d+) ([0-9a-f]+) (%d+)\n$")
  rev,size=tonumber(rev),tonumber(size)
  if not rev or not hash(commit) or not size or size<=0 or size>131072 or fs.getSize(p)~=size then return nil end
  local body=read(p)
  if bodyRevision(body)~=rev or not load(body,"@"..p,"t",{}) then return nil end
  return {slot=slot,rev=rev,commit=commit,size=size,marker=raw,path=p}
 end)
 return ok and info or nil
end
local function bestReady()
 local best
 for _,slot in ipairs({"A","B"}) do
  local info=slotInfo(slot,".ready")
  if info and (not best or info.rev>best.rev) then best=info end
 end
 return best
end
local function bestPending()
 local best
 for _,slot in ipairs({"A","B"}) do
  if not fs.exists(slotPath(slot,".trying")) then
   local info=slotInfo(slot,".pending")
   if info and not slotInfo(slot,".ready") and (not best or info.rev>best.rev) then best=info end
  end
 end
 return best
end
-- Install an argument-free entry without overwriting the old recovery root.
local function migrateStartup(commit)
 if not autoEnabled() or not settings or not settings.save or not commit
  or not fs.exists("/wecruise_boot.lua") or not fs.exists(join(join(root,commit),".ready")) then return end
 local launcher="/.wecruise/launch.lua"
 local startup='shell.execute("/.wecruise/launch.lua")\n'
 if inner then
  local info=slotInfo(runningSlot,".ready")
  if not info or info.rev<3 then return end
 end
 if not fs.exists(launcher) then
  local source=read(inner and slotPath(runningSlot,".lua") or "/wecruise_boot.lua")
  assert(bodyRevision(source) and bodyRevision(source)>=3 and load(source,"@launcher","t",{}),"Invalid launcher")
  fs.makeDir("/.wecruise")
  write(launcher..".tmp",source)
  fs.move(launcher..".tmp",launcher)
 end
 local body=read(launcher)
 assert(bodyRevision(body) and bodyRevision(body)>=3 and load(body,"@launcher","t",{}),"Invalid saved launcher")
 assert(settings.get("wecruise.role")==role and settings.save(),"Cannot save startup configuration")
 if fs.exists("/startup.lua") and read("/startup.lua")==startup then return end
 if fs.exists("/startup.lua") and not fs.exists("/startup.lua.wecruise.bak") then
  write("/startup.lua.wecruise.bak",read("/startup.lua"))
 end
 write("/startup.lua",startup)
 log("Startup updated")
end
local function runSlot(info,trial)
 local started=false
 local ok,value=pcall(function()
  if trial then write(slotPath(info.slot,".trying"),info.marker) end
  local env=setmetatable({}, {__index=_ENV})
  env.wecruise_boot_inner=true;env.wecruise_boot_slot=info.slot
  env.wecruise_boot_started=function()started=true end
  env.wecruise_boot_confirm=function()
   if trial and not slotInfo(info.slot,".ready") then
    -- A partial ready marker is invalid; the durable trying marker then
    -- causes the selector to retain the previous confirmed slot.
    write(slotPath(info.slot,".ready"),info.marker)
    log("Bootloader "..info.slot.." revision "..info.rev.." confirmed")
   end
  end
  local chunk=assert(loadfile(info.path,"t",env))
  return chunk(role,table.unpack(args))
 end)
 -- Never launch another flight application after entering the first one.
 -- Operator termination also propagates without fallback.
 if started or value=="Terminated" then
  if not ok then error(value,0) end
  return true,value
 end
 log("Bootloader "..info.slot.." failed before application start; retaining recovery entry")
 return false
end
if not inner then
 local current=bestReady();local pending=bestPending()
 local minimum=math.max(bootRevision,current and current.rev or 0)
 if pending and pending.rev>minimum then
  local ok,value=runSlot(pending,true);if ok then return value end
 end
 if current and current.rev>bootRevision then
  local ok,value=runSlot(current,false);if ok then return value end
 end
end
local checkedPath=join(bootDir,".checked-"..tostring(bootRevision))
local function stageBootstrap(commit)
 -- Existing installations must opt in once by replacing the root loader.
 -- Never overwrite the original root recovery file.
 if not autoEnabled() or not hash(commit) or not http or not fs.exists("/wecruise_boot.lua") then return end
 if inner and not slotInfo(runningSlot,".ready") then return end
 if fs.exists(checkedPath) and read(checkedPath)==commit then return end
 local body=get(RAW..commit.."/boot/wecruise_boot.lua",131072)
 local rev=bodyRevision(body)
 assert(rev,"Unsupported bootloader metadata")
 assert(load(body,"@bootstrap candidate","t",{}),"Invalid bootloader syntax")
 fs.makeDir(bootDir)
 local current=bestReady()
 local newest=math.max(bootRevision,current and current.rev or 0)
 -- Never retry a failed or already staged revision. A fixed revision must
 -- be increased in the repository to authorize a new trial.
 for _,slot in ipairs({"A","B"}) do
  local p=slotInfo(slot,".pending")
  if p then newest=math.max(newest,p.rev) end
 end
 if rev>newest then
  local active=runningSlot or (current and current.slot)
  local slot=active=="A" and "B" or "A"
  for _,suffix in ipairs({".ready",".pending",".trying",".lua"}) do
   local p=slotPath(slot,suffix);if fs.exists(p) then fs.delete(p) end
  end
  write(slotPath(slot,".lua"),body)
  assert(loadfile(slotPath(slot,".lua"),"t",{}),"Installed bootloader syntax")
  write(slotPath(slot,".pending"),rev.." "..commit.." "..#body.."\n")
  assert(slotInfo(slot,".pending"),"Invalid staged bootloader")
  log("Bootloader "..slot.." revision "..rev.." staged for next restart")
 end
 write(checkedPath,commit)
end
local function checkBootstrap(commit)
 if not autoEnabled() or not fs.exists("/wecruise_boot.lua") then return end
 local done=false
 local ok,why=pcall(function()
  parallel.waitForAny(function()stageBootstrap(commit);done=true end,function()sleep(5)end)
 end)
 if not ok and why=="Terminated" then error(why,0) end
 if not ok or not done then log("Bootloader update deferred: "..tostring(why or "deadline")) end
end
local previous,gen=confirmed()
local requestPath=join(root,".requested")
local function rejected(commit)
 local dest=join(root,commit)
 return fs.exists(join(dest,".trying")) and not fs.exists(join(dest,".ready"))
end
local function prepare(commit,active)
 -- A previously confirmed exact Core target is usable offline. This also
 -- avoids trying to activate an older ready marker a second time.
 if commit and readyGeneration(commit) then
  log("Reusing confirmed local installation "..commit);return commit
 end
 assert(http and type(http.get)=="function","HTTP disabled")
 if not commit then
  log("Checking GitHub main...")
  local ref=json(API.."/git/ref/heads/main");commit=ref.object and ref.object.sha
  assert(ref.object and ref.object.type=="commit" and hash(commit),"Invalid main reference")
 end
 assert(hash(commit),"Invalid requested commit")
 log("Target commit: "..commit)
 if commit==active then log("Already current; no download");return commit end
 local dest=join(root,commit);local stage=join(root,".partial-"..commit)
 assert(not fs.exists(join(dest,".trying")) or fs.exists(join(dest,".ready")),
  "Candidate did not confirm startup; retaining previous version")
 log("Fetching file manifest for "..role)
 local list=json(API.."/contents/"..role.."?ref="..commit)
 local names,total,files={},0,{}
 assert(#list>0 and #list<=48,"Invalid role listing")
 for _,f in ipairs(list) do
  assert(type(f)=="table" and type(f.name)=="string","Invalid directory entry")
  if f.name:sub(-4)==".lua" then
   assert(f.type=="file" and f.name:match("^[%w_]+%.lua$") and f.path==role.."/"..f.name,"Unexpected Lua path")
   assert(not names[f.name] and hash(f.sha),"Duplicate or invalid blob")
   assert(type(f.size)=="number" and f.size==math.floor(f.size) and f.size>0 and f.size<=131072,"Invalid size")
   total=total+f.size;assert(total<=524288,"Role too large");names[f.name]=true;files[#files+1]=f
  end
 end
 for _,n in ipairs(required) do assert(names[n..".lua"],"Missing required file "..n) end
 local signature,bodies={},{}
 for _,f in ipairs(files) do signature[#signature+1]=f.name.." "..f.sha.." "..f.size end
 table.sort(signature);signature=table.concat(signature,"\n").."\n"
 log("Manifest: "..#files.." Lua files / "..total.." bytes")
 if manifest(dest,signature) then log("Verified existing staged version");return commit end
 for start=1,#files,4 do
  local jobs={}
  for i=start,math.min(start+3,#files) do
   local f=files[i]
   jobs[#jobs+1]=function()
    log("GET "..f.name.." ("..f.size.." B)")
    local s=get(RAW..commit.."/"..role.."/"..f.name,f.size)
    assert(#s==f.size,"Incomplete file "..f.name)
    local chunk,e=load(s,"@"..f.name,"t",{});assert(chunk,"Invalid Lua "..tostring(e));bodies[f.name]=s;log("OK "..f.name)
   end
  end
  parallel.waitForAll(table.unpack(jobs))
 end
 fs.makeDir(root)
 if fs.exists(stage) then assert(fs.isDir(stage),"Partial path is not a directory");fs.delete(stage) end
 fs.makeDir(stage)
 local complete,why=dependencies(bodies,names);assert(complete,why)
 log("Writing and verifying staging directory")
 for n,s in pairs(bodies) do write(join(stage,n),s) end
 write(join(stage,".manifest"),signature);assert(manifest(stage,signature),"Invalid staged installation")
 if fs.exists(dest) then
  assert(commit~=active and fs.isDir(dest),"Cannot overwrite active installation")
  local bad=join(root,".invalid-"..commit);assert(not fs.exists(bad),"Invalid installation needs manual cleanup")
  fs.move(dest,bad)
 end
 fs.move(stage,dest);assert(manifest(dest,signature),"Invalid promoted installation")
 log("Validated installation: "..dest)
 return commit
end
-- Data is never placed inside a version. Known legacy data is moved before
-- executing any application, including fallback. A blackbox conflict stops
-- launch rather than silently forgetting an authorized route.
local data="/data";local audio="/audio";local ann=audio.."/announcements"
local function normalized(p)return "/"..fs.combine("",p):gsub("^/+","") end
local function blackbox(n)
 return n=="blackbox.txt" or n=="blackbox.txt.pending" or n=="blackbox.txt.tmp" or n=="blackbox.txt.bak" or n=="blackbox.txt.invalid"
end
local function permanent(p)
 if type(p)~="string" then return p end
 local q=normalized(p);local n=q:sub(2)
 if blackbox(n) or n=="domination_preflight.txt" or n=="domination_logs" or n:match("^domination_logs/") or
  n:match("^domination_[%w_%-]+%.log$") or n:match("^domination_[%w_%-]+%.csv$") then return data..q end
 if role=="audio" then
  if q=="/music.dfpwm" then return audio..q end
  local name=q:match("^/announcments/([^/]+)$") or q:match("^/announcements/([^/]+)$") or q:match("^/anouncment/([^/]+)$")
  if name then return join(ann,name) end
 end
 return p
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
  local p="/"..n;local q=permanent(p)
  if q~=p and q:sub(1,#data+1)==data.."/" and not blackbox(n) then move(p,q,false) end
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
-- Compatibility for old code (including the first local installation).
-- cc.require uses the same environment for modules. Never expose a different
-- release's domination_* modules via its default search path.
local function dataFS()
 local proxy=setmetatable({}, {__index=fs})
 for _,k in ipairs({"exists","isDir","getSize","open","delete","makeDir","list","isReadOnly","getFreeSpace","getCapacity","getDrive","attributes"}) do
  local fn=fs[k];if fn then proxy[k]=function(p,...)return fn(permanent(p),...) end end
 end
 for _,k in ipairs({"move","copy"}) do local fn=fs[k];proxy[k]=function(a,b)return fn(permanent(a),permanent(b)) end end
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
local function supportsCheckpoint(commit,schema,explicit)
 local dir=commit and join(root,commit) or ""
 local path=dir.."/domination_blackbox.lua"
 if not fs.exists(path) then return false end
 local ok,body=pcall(read,path)
 if not ok then return false end
 local declared=body:match("%-%- wecruise%-checkpoint%-readable: ([%d,]+)")
 if not declared then return not explicit and schema==1 end
 for v in declared:gmatch("%d+") do if tonumber(v)==schema then return true end end
 return false
end
local function compatible(commit)
 local d=checkpointInfo()
 -- Corrupt data is handled by the current Core fault path, not by guessing
 -- another version. Only a known incompatible schema prevents launch.
 if not d then return true end
 return supportsCheckpoint(commit,d.schema,false)
end
local rollbackMarker=join(root,".rollback-active")
local function rollbackRequest()
 if role~="core" or not settings then return nil end
 local commit=settings.get("wecruise.rollback_commit")
 if commit==nil or commit==false or commit=="" then
  if fs.exists(rollbackMarker) then fs.delete(rollbackMarker) end
  return nil
 end
 assert(hash(commit),"Invalid explicit rollback commit")
 assert(readyGeneration(commit),"Rollback requires a retained confirmed package")
 -- The safe-state gate applies to a version change, not a restart of
 -- exactly the same explicitly selected version. New approved flights on
 -- that version may resume automatically under its normal Core policy.
 if fs.exists(rollbackMarker) and read(rollbackMarker)==commit then
  assert(compatible(commit),"Pinned version cannot read current checkpoint schema")
  log("Restarting the existing pinned Core "..commit)
  return commit
 end
 local d,why,absent=checkpointInfo()
 assert(not why,why)
 if not absent then
  assert(d.authorized==false and d.destination==nil and d.pending==nil and d.siteSearch==nil and
    (d.phase=="HOLD" or d.phase=="STANDBY" or d.phase=="FAULT") and d.phase==d.resumePhase,
    "Rollback requires a durable HOLD, STANDBY or FAULT without a pending plan")
  assert(supportsCheckpoint(commit,d.schema,true),"Rollback package does not declare support for current checkpoint schema")
 else
  assert(supportsCheckpoint(commit,2,true),"Rollback package does not declare checkpoint compatibility")
 end
 fs.makeDir(root);write(rollbackMarker,commit)
 log("Explicit rollback pinned to "..commit.."; unset wecruise.rollback_commit to resume main updates")
 return commit
end
local function cleanup(commit,promoted)
 -- One confirmed reserve is intentionally retained. It is not selected
 -- over a newer ready marker unless explicitly requested by the operator.
 local reserve=confirmed(commit)
 for _,n in ipairs(fs.list(root)) do
  local managed=hash(n) or hash(n:match("^%.partial%-(.+)$")) or hash(n:match("^%.invalid%-(.+)$"))
  local p=join(root,n)
  -- A fallback boot must not erase the failed candidate's retry latch.
  local rejected=hash(n) and fs.exists(join(p,".trying")) and not fs.exists(join(p,".ready"))
  if managed and n~=commit and n~=reserve and fs.isDir(p) and (promoted or not rejected) then log("Removing old installation "..n);fs.delete(p) end
 end
 -- Delete only known legacy program files for this role, not arbitrary Lua.
 for _,n in ipairs(required) do local p="/"..n..".lua";if fs.exists(p) and not fs.isDir(p) then fs.delete(p) end end
 if role=="core" and fs.exists("/domination_preflight.lua") and not fs.isDir("/domination_preflight.lua") then fs.delete("/domination_preflight.lua") end
end
local function activate(commit)
 local dir=join(root,commit);local marker=commit.." "..string.format("%.0f",gen+1).."\n"
 local tmp=join(dir,".ready.tmp");write(tmp,marker)
 local p=join(dir,".ready");assert(not fs.exists(p),"Ready marker already exists")
 fs.move(tmp,p);assert(read(p)==marker,"Ready marker not durable")
 log("Application ready; commit confirmed: "..commit)
 cleanup(commit,true)
end
local function build(commit)
 local dir=commit and join(root,commit) or "/"
 local path=join(dir=="/" and "" or dir,entry)
 local env=setmetatable({}, {__index=_ENV});env._G=env;env.fs=dataFS();env.wecruise_program_commit=commit
 env.require,env.package=require("cc.require").make(env,dir)
 local normal=env.require
 env.require=function(n)
  if n:match("^domination_") or n:match("^wecruise_") then
   assert(fs.exists(join(dir=="/" and "" or dir,n..".lua")),"Missing local module "..n)
  end
  return normal(n)
 end
 local ready=false;env.wecruise_boot_ready=function()
  ready=true
  if bootConfirm then local ok,why=pcall(bootConfirm);if not ok then log('Bootloader confirmation deferred: '..tostring(why)) end end
  if commit and fs.exists(join(join(root,commit),".ready")) then
   local ok,why=pcall(migrateStartup,commit)
   if not ok then log("Startup migration deferred: "..tostring(why)) end
  end
 end
 local chunk,e=loadfile(path,"t",env);assert(chunk,e)
 return chunk,function()return ready end
end
-- A bounded fetch is shared by cold boot and the live update listener.
local function boundedPrepare(commit,active)
 local selected,reason
 local ok,e=pcall(function()
  parallel.waitForAny(function()selected=prepare(commit,active)end,function()sleep(12);reason="update deadline exceeded"end)
 end)
 if not ok then if e=="Terminated" then error(e,0) end;return nil,tostring(e) end
 return selected,reason
end
local function requested()
 if not fs.exists(requestPath) then return nil end
 local ok,commit=pcall(read,requestPath)
 -- Request is one-shot. On failed candidate boot, the durable .trying
 -- marker blocks repeating the same failed application version.
 fs.delete(requestPath)
 if ok and hash(commit) and not rejected(commit) and manifest(join(root,commit)) then return commit end
 log("Ignoring invalid or rejected staged request");return nil
end
local function saveRequest(commit)
 local tmp=requestPath..".tmp"
 write(tmp,commit)
 if fs.exists(requestPath) then fs.delete(requestPath) end
 fs.move(tmp,requestPath);assert(read(requestPath)==commit,"Update request not durable")
end
local function sendSync(id,kind,commit,state,active)
 if not rednet then return end
 local p={system="LZ01_DOMINATION",kind=kind,commit=commit,role=role,state=state,active=active}
 if id then pcall(rednet.send,id,p,syncProtocol) else pcall(rednet.broadcast,p,syncProtocol) end
end
local function validSync(p,kind)
 return type(p)=="table" and p.system=="LZ01_DOMINATION" and p.kind==kind and hash(p.commit)
end
-- Run independently of flight control; only the configured Core ID can
-- request a client update. This protocol has the same trust boundary as Rednet.
local function coordinate(chosen,ready,isCandidate)
 local nextAttempt,lastTarget=0,nil
 local peers={}
 while true do
  if not rednet or not ready() or (isCandidate and not fs.exists(join(join(root,chosen),".ready"))) then sleep(.5)
  elseif role=="core" then
   if chosen then
    sendSync(nil,"target",chosen,"confirmed")
    local finish=os.clock()+5
    repeat
     local id,p=rednet.receive(syncProtocol,math.max(0,finish-os.clock()))
     if not id then break end
     if validSync(p,"status") and (p.role=="bridge" or p.role=="passenger" or p.role=="audio") and type(p.state)=="string" then
      local key=p.role..":"..tostring(id)
      local active=hash(p.active) and p.active:sub(1,12) or "unknown"
      local state=p.state:sub(1,32);local value=p.commit..":"..state..":"..active
      if peers[key]~=value then peers[key]=value;log(key.." "..state.." | active "..active.." | target "..p.commit:sub(1,12)) end
     end
    until os.clock()>=finish
   else sleep(5) end
  else
   local id,p=rednet.receive(syncProtocol,5)
   if id==peer and validSync(p,"target") and p.role=="core" and p.state=="confirmed" then
    local target=p.commit
    if target~=lastTarget then lastTarget=target;nextAttempt=0;log("Core #"..id.." requests "..target) end
    if target==chosen then sendSync(peer,"status",target,"current",chosen)
    elseif not autoEnabled() then sendSync(peer,"status",target,"disabled",chosen)
    elseif rejected(target) then sendSync(peer,"status",target,"rejected",chosen)
    elseif os.clock()>=nextAttempt then
     nextAttempt=os.clock()+60
     sendSync(peer,"status",target,"downloading",chosen)
     log("Running version retained while downloading")
     local prepared,why=boundedPrepare(target,chosen)
     if prepared then
      checkBootstrap(prepared)
      local ok,e=pcall(saveRequest,prepared)
      if ok then
       sendSync(peer,"status",target,"restarting",chosen)
       log("Validated Core target; restarting into "..target)
       os.reboot()
      else why=tostring(e) end
     end
     log("Sync deferred: "..tostring(why).."; retry in 60s")
     sendSync(peer,"status",target,"deferred",chosen)
    end
   end
  end
 end
end
-- Fail closed on an incomplete or conflicting permanent-data migration.
log("Starting on computer #"..os.getComputerID()..(peer and " | peer #"..peer or ""))
log("Confirmed local version: "..(previous or "none (initial installation)"))
log("Checking permanent data")
migrate()
local selected,reason
local pinned=rollbackRequest()
if pinned then selected=pinned
elseif not autoEnabled() then reason="disabled locally"
else
 local ok,target=pcall(requested)
 if ok and target then selected=target;log("Using prevalidated Core request "..target)
 elseif not ok then reason=tostring(target);log("Staged request failed: "..reason)
 else selected,reason=boundedPrepare(nil,previous) end
end
if not selected then log("Update unavailable: "..tostring(reason).."; retaining "..(previous or "initial local installation")) end
local chosen=selected or previous
if role=="core" and not compatible(chosen) then
 assert(not pinned,'Pinned rollback is incompatible with checkpoint')
 log('Selected package cannot read current checkpoint schema')
 assert(previous and compatible(previous),'No compatible confirmed Core package; preserve data and repair installation')
 chosen=previous
end
if selected and not pinned and not fs.exists(requestPath) then checkBootstrap(chosen) end
local candidate=chosen and chosen~=previous and not readyGeneration(chosen)
local ok,chunk,ready=pcall(build,chosen)
if ok and candidate then
 local marked,e=pcall(write,join(join(root,chosen),".trying"),chosen.."\n")
 if not marked then ok=false;chunk=e end
end
if not ok and candidate then reason=tostring(chunk);chosen=previous;candidate=false;assert(compatible(chosen),'Previous package cannot read current checkpoint');chunk,ready=build(chosen)
elseif not ok then error(chunk,0) end
log("Launching "..entry.." from "..(chosen or "initial local installation")..(reason and " | retained: "..reason or ""))
if candidate then log("Waiting for application readiness before deleting previous version") end
local cwd=shell.dir();shell.setDir("")
local ran,result=pcall(function()
 if bootStarted then bootStarted() end
 if not candidate then
  -- Finish interrupted cleanup only for an already confirmed version.
  if chosen then local good,e=pcall(cleanup,chosen,false);if not good then log("Cleanup deferred: "..tostring(e)) end end
  if not rednet then return chunk(table.unpack(args)) end
 end
 local value
 parallel.waitForAny(function()value=chunk(table.unpack(args))end,function()
  if candidate then
   while not ready() do sleep(.1) end
   local good,e=pcall(activate,chosen)
   if not good then log("Activation/cleanup deferred: "..tostring(e)) end
   local migrated,why=pcall(migrateStartup,chosen)
   if not migrated then log("Startup migration deferred: "..tostring(why)) end
  end
  if rednet then
   -- Coordination errors must not terminate the active flight application.
   while true do
    local ok,e=pcall(coordinate,chosen,ready,candidate)
    if not ok and e=="Terminated" then error(e,0) end
    log("Update coordination interrupted: "..tostring(e));sleep(5)
   end
  else while true do sleep(60) end end
 end)
 return value
end)
shell.setDir(cwd)
-- Never launch two flight programs in the same process. If the candidate
-- exits before confirming, reboot once into the previous version. The
-- durable .trying marker prevents retry loops, even if main has not moved.
-- Operator termination must never automatically reboot.
if candidate and (ran or result~="Terminated") then
 local checked,active=pcall(confirmed)
 if checked and active~=chosen and (active or fs.exists("/"..entry)) and compatible(active) then
  log("Candidate did not confirm; rebooting to retained version")
  if active then
   local saved,why=pcall(saveRequest,active)
   if not saved then log("Cannot pin fallback: "..tostring(why)) end
  end
  os.reboot()
 elseif checked and active~=chosen and role=="core" and not compatible(active) then
  log('Automatic fallback blocked: retained Core cannot read current checkpoint schema; permanent data preserved')
 end
end
if not ran then error(result,0) end
return result
