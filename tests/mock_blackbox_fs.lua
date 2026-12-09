-- In-memory filesystem and a serializer for test fixtures, not production.
local F={files={},writes=0,history={}}
local function ser(v,seen)
 local t=type(v)
 seen=seen or {}
 if t=='table' then assert(not seen[v],'Cannot serialize table with repeated entries');seen[v]=true;local a={'{'};for k,x in pairs(v)do a[#a+1]='['..ser(k,seen)..']='..ser(x,seen)..',' end;a[#a+1]='}';return table.concat(a)
 elseif t=='string' then return string.format('%q',v)
 elseif t=='number' or t=='boolean' or t=='nil' then return tostring(v) end
 error('unsupported fixture type')
end
textutils={serialize=ser,unserialize=function(s)local f=load('return '..s,'fixture','t',{});if not f then return nil end;local ok,v=pcall(f);if ok then return v end end}
fs={makeDir=function()end,exists=function(p)return F.files[p]~=nil end,delete=function(p)F.files[p]=nil end,move=function(a,b)assert(F.files[a] and not F.files[b]);if F.failMove and b=='/data/blackbox.txt' then error('mock move failure')end;F.files[b]=F.files[a];F.files[a]=nil;if b=='/data/blackbox.txt' then F.writes=F.writes+1;F.history[#F.history+1]=textutils.unserialize(F.files[b])end end,
 open=function(p,mode)
  if mode=='r' then if not F.files[p] then return nil end;return {readAll=function()return F.files[p]end,close=function()end} end
  if F.failWrite then return nil end
  F.files[p]='';return {write=function(s)F.files[p]=F.files[p]..s end,close=function()end}
 end}
return F
