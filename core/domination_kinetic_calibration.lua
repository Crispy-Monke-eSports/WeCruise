-- Best-effort calibration only. This file never carries mission authority.
local A=require('domination_math')
local K={};K.__index=K
local names={'M1','M2','S1','S2','S3','S4','T1'}
local groups={'lift','main','side'}
local function finiteId(v)
 if A.finite(v) then return 'n'..tostring(v) end
 if type(v)=='string' and #v>0 and #v<=160 then return 's'..v end
end
local function field(v) return tostring(#v)..':'..v end
function K.identity(cfg,motors)
 local parts={field(cfg.motorPrefix)}
 for _,n in ipairs(names) do
  local m=motors[n];local id=m and finiteId(m.network)
  if not id then return nil end
  -- Length framing prevents accidentally matching ambiguous peripheral IDs.
  parts[#parts+1]=field(n)..field(tostring(cfg.motors[n]))..field(id)..field(finiteId(m.anchor) or '')
 end
 for _,n in ipairs(groups) do parts[#parts+1]=field(n)..field(tostring(({lift=cfg.liftMax,main=cfg.mainMax,side=cfg.sideMax})[n])) end
 return table.concat(parts)
end
local function valid(row,limits)
 if type(row)~='table' or row.version~=1 or type(row.identity)~='string' or #row.identity>3000 or type(row.caps)~='table' then return false end
 for group,v in pairs(row.caps) do
  if not limits[group] or not A.finite(v) or v<0 or v>limits[group] or v~=math.floor(v) then return false end
 end
 return true
end
local function json() return textutils.serializeJSON or textutils.serialiseJSON,textutils.unserializeJSON or textutils.unserialiseJSON end
function K.new(limits,path,reserve)
 return setmetatable({limits=limits,path=path or '/data/kinetic_calibration.json',reserve=(reserve or 256*1024)+8192,state='WAITING_FOR_NETWORK'},K)
end
function K:load()
 if self.loaded then return end
 self.loaded=true
 local function read(path)
  if not fs.exists(path) then return nil,'missing' end
  local h=assert(fs.open(path,'r'));local ok,data=pcall(h.read,4097);h.close()
  if not ok or type(data)~='string' or #data>4096 then return nil,'invalid' end
  local _,decode=json();local success,row=pcall(decode,data)
  if not success or not valid(row,self.limits) then return nil,'invalid' end
  return row
 end
 local ok,row,reason=pcall(read,self.path)
 if not ok then reason='read_failed' end
 if not row then
  local fallback,prior=pcall(read,self.path..'.bak')
  if fallback and prior then row=prior;reason='backup' end
 end
 self.saved=row;self.loadReason=row and (reason or 'present') or reason
end
local function capTable(caps,limits)
 local out={}
 for _,g in ipairs(groups) do local n=caps[g];if n and n<limits[g] then out[g]=n end end
 return out
end
local function equal(a,b)
 for _,g in ipairs(groups) do if a[g]~=b[g] then return false end end
 return true
end
local function conservative(caps,limits)
 for _,g in ipairs(groups) do caps[g]=math.min(caps[g] or limits[g],math.floor(.75*limits[g])) end
end
function K:observe(cfg,motors,caps,now)
 if not self.loaded then self:load() end
 local identity=K.identity(cfg,motors)
 if not identity then
  if self.saved or self.loadReason~='missing' then conservative(caps,self.limits) end
  self.state='NETWORK_UNVERIFIED';self.candidate=nil;self.dirtySince=nil;self.networkUnverified=true;return
 end
 local restored=false
 if identity~=self.hardwareId or self.networkUnverified then
  self.networkUnverified=false
  local old=self.hardwareId;self.hardwareId=identity;self.candidate=nil
  if not old and self.saved and self.saved.identity==identity then
   local saved=self.saved.caps
   for _,g in ipairs(groups) do if saved[g] then caps[g]=math.min(caps[g] or self.limits[g],saved[g]) end end
   self.state=self.loadReason=='backup' and 'RESTORED_BACKUP' or 'RESTORED';restored=true
  elseif old==identity then
   self.state='REVALIDATED';restored=true
  elseif old or self.loadReason~='missing' or self.saved then
   -- A mapping change/invalid file cannot buy a higher limit. Reprobe
   -- from below the normal ceiling; keep any even stricter cap already live.
   conservative(caps,self.limits)
   self.state=old and 'NETWORK_CHANGED' or self.saved and 'NETWORK_MISMATCH' or 'CALIBRATION_INVALID';restored=true
  else self.state='NO_CALIBRATION' end
 end
 local copy=capTable(caps,self.limits)
 if self.saved and self.saved.identity==identity and equal(self.saved.caps,copy) or not self.saved and self.loadReason=='missing' and not next(copy) then
  self.candidate=nil;self.dirtySince=nil;return restored
 end
 if not self.candidate or self.candidate.identity~=identity or not equal(self.candidate.caps,copy) then
  self.candidate={version=1,identity=identity,caps=copy}
  self.changedAt=now;self.dirtySince=self.dirtySince or now
 end
 return restored
end
function K:flush(now)
 local row=self.candidate
 if not row or now-(self.lastAttempt or -math.huge)<15 or
  (now-self.changedAt<3 and now-self.dirtySince<60) then return end
 self.lastAttempt=now
 local ok,err=pcall(function()
  assert(valid(row,self.limits))
  if not fs.exists('/data') then fs.makeDir('/data') end
  local free=fs.getFreeSpace('/data')
  assert(free=='unlimited' or A.finite(free) and free>self.reserve,'checkpoint disk reserve')
  local encode,decode=json();local encoded=encode(row)
  assert(#encoded<=4096)
  local tmp,bak=self.path..'.tmp',self.path..'.bak'
  if fs.exists(tmp) then fs.delete(tmp) end
  local h=assert(fs.open(tmp,'w'));local wrote,why=pcall(h.write,encoded);h.close();assert(wrote,why)
  local checked=assert(fs.open(tmp,'r'));local read,raw=pcall(checked.read,4097);checked.close();assert(read and raw==encoded,'calibration readback')
  assert(valid(decode(raw),self.limits),'calibration schema')
  -- A reboot during either move uses the previously committed backup.
  if fs.exists(self.path) then
   if self.loadReason=='backup' and fs.exists(bak) then
    -- Do not overwrite a validated backup with the corrupt primary.
    fs.delete(self.path)
   else
    if fs.exists(bak) then fs.delete(bak) end
    fs.move(self.path,bak)
   end
  end
  fs.move(tmp,self.path)
 end)
 if not ok then self.writeError=tostring(err);return false,self.writeError end
 self.writeError=nil;self.saved=row;self.loadReason='present'
 if self.candidate==row then self.candidate=nil;self.dirtySince=nil end
 return true
end
return K
