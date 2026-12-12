-- In-memory filesystem and a serializer for test fixtures, not production.
local F={files={},dirs={},writes=0,history={}}
local function ser(v,seen)
 local t=type(v)
 seen=seen or {}
 if t=='table' then assert(not seen[v],'Cannot serialize table with repeated entries');seen[v]=true;local a={'{'};for k,x in pairs(v)do a[#a+1]='['..ser(k,seen)..']='..ser(x,seen)..',' end;a[#a+1]='}';return table.concat(a)
 elseif t=='string' then return string.format('%q',v)
 elseif t=='number' or t=='boolean' or t=='nil' then return tostring(v) end
 error('unsupported fixture type')
end
textutils={serialize=ser,unserialize=function(s)local f=load('return '..s,'fixture','t',{});if not f then return nil end;local ok,v=pcall(f);if ok then return v end end}
textutils.serializeJSON=textutils.serialize;textutils.unserializeJSON=textutils.unserialize
local function under(p,d)return p==d or p:sub(1,#d+1)==d..'/' end
fs={makeDir=function(p)F.dirs[p]=true end,exists=function(p)return F.files[p]~=nil or F.dirs[p]~=nil end,
 getFreeSpace=function()return 1000000000 end,getSize=function(p)return assert(F.files[p],p):len() end,
 delete=function(p)for k in pairs(F.files)do if under(k,p) then F.files[k]=nil end end;for k in pairs(F.dirs)do if under(k,p) then F.dirs[k]=nil end end end,
 move=function(a,b)
  assert(fs.exists(a) and not fs.exists(b));if F.failMove and b=='/data/blackbox.txt' then error('mock move failure')end
  local files,dirs={},{};for k,v in pairs(F.files)do if under(k,a)then files[b..k:sub(#a+1)]=v end end
  for k,v in pairs(F.dirs)do if under(k,a)then dirs[b..k:sub(#a+1)]=v end end
  fs.delete(a);for k,v in pairs(files)do F.files[k]=v end;for k,v in pairs(dirs)do F.dirs[k]=v end
  if b=='/data/blackbox.txt' then F.writes=F.writes+1;F.history[#F.history+1]=textutils.unserialize(F.files[b])end
 end,
 open=function(p,mode)
  if mode=='r' then if not F.files[p] then return nil end;return {readAll=function()return F.files[p]end,close=function()end} end
  if F.failWrite then return nil end
  if mode=='w' then F.files[p]='' else F.files[p]=F.files[p] or '' end
  return {write=function(s)F.files[p]=F.files[p]..s end,writeLine=function(s)F.files[p]=F.files[p]..s..'\n'end,close=function()end}
 end}
return F
