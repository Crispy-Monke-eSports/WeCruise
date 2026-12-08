-- Local bootstrap; managed programs live in commit directories, not at root.
local API="https://api.github.com/repos/Crispy-Monke-eSports/WeCruise"
local RAW="https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/"
local roles={
 core={"domination_core","domination_avoidance","domination_balloons","domination_blackbox","domination_bus","domination_config","domination_control","domination_engine","domination_math","domination_mission","domination_performance","domination_radar","domination_sensors","domination_vertical"},
 bridge={"domination_bridge","domination_bridge_graphics","domination_bridge_view","domination_bus"},
 passenger={"domination_display","domination_bus","domination_display_pages"},
 audio={"domination_audio","domination_audio_events","domination_audio_player","domination_bus","wecruise_announcement"}
}
local args={...};local role=table.remove(args,1);local required=assert(roles[role],"Usage: wecruise_boot ROLE PEER_ID [peripheral]")
local peer=tonumber(args[1])
assert(peer and peer>=0 and peer==math.floor(peer) and peer~=os.getComputerID(),"Invalid peer computer ID")
assert(#args<=((role=="audio" or role=="passenger") and 2 or 1),"Too many arguments")
local root="/.wecruise/versions/"..role
local entry=required[1]..".lua"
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
local function manifest(dir,expected)
 if not fs.isDir(dir) or not fs.exists(join(dir,".manifest")) then return false end
 local raw=read(join(dir,".manifest"));if expected and raw~=expected then return false end
 local names,count,total={},0,0
 for line in raw:gmatch("[^\n]+") do
  local n,h,size=line:match("^([%w_]+%.lua) ([0-9a-f]+) (%d+)$");size=tonumber(size)
  if not n or not hash(h) or not size or size<=0 or size>131072 or names[n] then return false end
  names[n]=true;count=count+1;total=total+size
  local p=join(dir,n)
  if not fs.exists(p) or fs.isDir(p) or fs.getSize(p)~=size or not loadfile(p,"t",{}) then return false end
 end
 if count>48 or total>524288 then return false end
 for _,n in ipairs(required) do if not names[n..".lua"] then return false end end
 for _,n in ipairs(fs.list(dir)) do
  if not names[n] and n~=".manifest" and n~=".ready" and n~=".ready.tmp" and n~=".trying" then return false end
 end
 return true
end
-- Ready markers are generation-numbered and never removed before promotion.
local function confirmed()
 local best,gen=nil,0
 if not fs.isDir(root) then return best,gen end
 for _,n in ipairs(fs.list(root)) do
  if hash(n) then
   local p=join(root,n)
   local ok,g=pcall(function()
    if not fs.exists(join(p,".ready")) or not manifest(p) then return end
    local h,num=read(join(p,".ready")):match("^([0-9a-f]+) (%d+)\n$");num=tonumber(num)
    if h==n and num and num>0 and num<9007199254740991 then return num end
   end)
   if ok and g and (g>gen or (g==gen and n>(best or ""))) then best,gen=n,g end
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
local previous,gen=confirmed()
local function prepare()
 assert(http and type(http.get)=="function","HTTP disabled")
 local ref=json(API.."/git/ref/heads/main");local commit=ref.object and ref.object.sha
 assert(ref.object and ref.object.type=="commit" and hash(commit),"Invalid main reference")
 if commit==previous then return commit end
 local dest=join(root,commit);local stage=join(root,".partial-"..commit)
 assert(not fs.exists(join(dest,".trying")) or fs.exists(join(dest,".ready")),
  "Candidate did not confirm startup; retaining previous version")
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
 for start=1,#files,4 do
  local jobs={}
  for i=start,math.min(start+3,#files) do
   local f=files[i]
   jobs[#jobs+1]=function()
    local s=get(RAW..commit.."/"..role.."/"..f.name,f.size)
    assert(#s==f.size,"Incomplete file "..f.name)
    local chunk,e=load(s,"@"..f.name,"t",{});assert(chunk,"Invalid Lua "..tostring(e));bodies[f.name]=s
   end
  end
  parallel.waitForAll(table.unpack(jobs))
 end
 fs.makeDir(root)
 if fs.exists(stage) then assert(fs.isDir(stage),"Partial path is not a directory");fs.delete(stage) end
 fs.makeDir(stage)
 for n,s in pairs(bodies) do write(join(stage,n),s) end
 write(join(stage,".manifest"),signature);assert(manifest(stage,signature),"Invalid staged installation")
 if fs.exists(dest) then
  assert(commit~=previous and fs.isDir(dest),"Cannot overwrite active installation")
  local bad=join(root,".invalid-"..commit);assert(not fs.exists(bad),"Invalid installation needs manual cleanup")
  fs.move(dest,bad)
 end
 fs.move(stage,dest);assert(manifest(dest,signature),"Invalid promoted installation")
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
 for _,k in ipairs({"exists","isDir","getSize","open","delete","makeDir","list","isReadOnly","getFreeSpace","attributes"}) do
  local fn=fs[k];if fn then proxy[k]=function(p,...)return fn(permanent(p),...) end end
 end
 for _,k in ipairs({"move","copy"}) do local fn=fs[k];proxy[k]=function(a,b)return fn(permanent(a),permanent(b)) end end
 return proxy
end
local function cleanup(commit,promoted)
 for _,n in ipairs(fs.list(root)) do
  local managed=hash(n) or hash(n:match("^%.partial%-(.+)$")) or hash(n:match("^%.invalid%-(.+)$"))
  local p=join(root,n)
  -- A fallback boot must not erase the failed candidate's retry latch.
  local rejected=hash(n) and fs.exists(join(p,".trying")) and not fs.exists(join(p,".ready"))
  if managed and n~=commit and fs.isDir(p) and (promoted or not rejected) then fs.delete(p) end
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
 cleanup(commit,true)
end
local function build(commit)
 local dir=commit and join(root,commit) or "/"
 local path=join(dir=="/" and "" or dir,entry)
 local env=setmetatable({}, {__index=_ENV});env._G=env;env.fs=dataFS()
 env.require,env.package=require("cc.require").make(env,dir)
 local normal=env.require
 env.require=function(n)
  if n:match("^domination_") or n:match("^wecruise_") then
   assert(fs.exists(join(dir=="/" and "" or dir,n..".lua")),"Missing local module "..n)
  end
  return normal(n)
 end
 local ready=false;env.wecruise_boot_ready=function()ready=true end
 local chunk,e=loadfile(path,"t",env);assert(chunk,e)
 return chunk,function()return ready end
end
-- Fail closed on an incomplete or conflicting permanent-data migration.
migrate()
local selected,reason
if settings and settings.get("wecruise.autoupdate",true)==false then reason="disabled locally"
else
 local ok,e=pcall(function()
  parallel.waitForAny(function()selected=prepare()end,function()sleep(12);reason="update deadline exceeded"end)
 end)
 if not ok then if e=="Terminated" then error(e,0) end;reason=tostring(e);selected=nil end
end
local chosen=selected or previous;local candidate=chosen and chosen~=previous
local ok,chunk,ready=pcall(build,chosen)
if ok and candidate then
 local marked,e=pcall(write,join(join(root,chosen),".trying"),chosen.."\n")
 if not marked then ok=false;chunk=e end
end
if not ok and candidate then reason=tostring(chunk);chosen=previous;candidate=false;chunk,ready=build(chosen)
elseif not ok then error(chunk,0) end
print("WeCruise "..role.." | "..(chosen and chosen:sub(1,12) or "initial local installation")..(reason and " | retained: "..reason or ""))
local cwd=shell.dir();shell.setDir("")
local ran,result=pcall(function()
 if not candidate then
  -- Finish interrupted cleanup only for an already confirmed version.
  if chosen then local good,e=pcall(cleanup,chosen,false);if not good then print("Cleanup deferred: "..tostring(e)) end end
  return chunk(table.unpack(args))
 end
 local value
 parallel.waitForAny(function()value=chunk(table.unpack(args))end,function()
  while not ready() do sleep(.1) end
  local good,e=pcall(activate,chosen)
  if not good then print("Activation/cleanup deferred: "..tostring(e)) end
  while true do sleep(60) end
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
 if checked and active~=chosen and (active or fs.exists("/"..entry)) then
  print("WeCruise candidate did not confirm; rebooting to retained version")
  os.reboot()
 end
end
if not ran then error(result,0) end
return result
