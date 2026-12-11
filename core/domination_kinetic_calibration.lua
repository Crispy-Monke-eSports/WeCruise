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
function K.identity(cfg,motors,allowIdle)
 local parts={field(cfg.motorPrefix)}
 for _,n in ipairs(names) do
  local m=motors[n];local id=m and finiteId(m.network)
  if not id then
   if allowIdle and m and m.expectedIdle then id='' else return nil end
  end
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
-- Read the length-framed identity without treating absent live telemetry
-- as evidence of a changed network. Only use cached fields for expected idle
-- or an omitted optional anchor on the SAME observed network.
local function identityRows(identity)
 if type(identity)~='string' then return {} end
 local pos=1
 local function take()
  local a,b,n=identity:find('(%d+):',pos)
  if a~=pos then return nil end
  n=tonumber(n);if not n or b+n>#identity then return nil end
  pos=b+n+1;return identity:sub(b+1,b+n)
 end
 local prefix=take();if not prefix then return {} end
 local rows={}
 for _,name in ipairs(names) do
  local n,id,net,anchor=take(),take(),take(),take()
  if n~=name or not id or not net or not anchor then return {} end
  rows[n]={id=id,network=net,anchor=anchor}
 end
 return rows,prefix,identity:sub(pos)
end
-- Explicitly unknown idle controllers may gain a known identity later.
-- Known network IDs and configuration must still match.
local function compatible(a,b)
 if a==b then return true end
 local ar,ap,at=identityRows(a);local br,bp,bt=identityRows(b)
 if not ap or ap~=bp or at~=bt then return false end
 for _,n in ipairs(names) do
  local x,y=ar[n],br[n]
  if not x or not y or x.id~=y.id or (x.network~='' and y.network~='' and x.network~=y.network)
   or (x.anchor~='' and y.anchor~='' and x.anchor~=y.anchor) then return false end
 end
 return true
end
local function decodeId(id)
 if not id or id=='' then return nil end
 if id:sub(1,1)=='n' then return tonumber(id:sub(2)) end
 if id:sub(1,1)=='s' then return id:sub(2) end
end
local function normalize(self,cfg,motors)
 local known,prefix=identityRows(self.hardwareId or (self.saved and self.saved.identity))
 if prefix~=cfg.motorPrefix then known={} end
 local normalized={};local pending=false;local activeUnknown=false
 for _,n in ipairs(names) do
  local m=motors[n] or {};local row={network=m.network,anchor=m.anchor}
  local prev=known[n]
  if prev and prev.id~=tostring(cfg.motors[n]) then prev=nil end
  local idle=not m.error and m.overstress==false and m.target==0 and m.speed==0 and m.hasSource==false
  row.expectedIdle=idle
  -- A sample crossing a command revision cannot establish a changed physical identity.
  -- Retain the last live-confirmed identity only for comparison, never to grant a new budget.
  if m.identityCoherent==false and not m.error and m.overstress==false and not idle
   and (not prev or not finiteId(row.network) or finiteId(row.network)~=prev.network
    or finiteId(row.anchor) and prev.anchor~='' and finiteId(row.anchor)~=prev.anchor) then
   pending=true
   if self.hardwareId and prev then row.network=decodeId(prev.network);row.anchor=decodeId(prev.anchor)
   else row.network=nil;row.anchor=nil end
  elseif not finiteId(row.network) then
   if idle then
    if prev then row.network=decodeId(prev.network);row.anchor=decodeId(prev.anchor) end
   else activeUnknown=true end
  elseif not finiteId(row.anchor) and prev and finiteId(row.network)==prev.network then
   row.anchor=decodeId(prev.anchor)
  end
  normalized[n]=row
 end
 local unknownGroups={}
 for n,row in pairs(normalized) do if not finiteId(row.network) then
  unknownGroups[cfg.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main']=true
 end end
 self.unknownGroups=unknownGroups
 return K.identity(cfg,normalized,true),pending,activeUnknown
end
local function conservative(caps,limits)
 for _,g in ipairs(groups) do caps[g]=math.min(caps[g] or limits[g],math.floor(.75*limits[g])) end
end
function K:observe(cfg,motors,caps,now)
 if not self.loaded then self:load() end
 local identity,pending,activeUnknown=normalize(self,cfg,motors)
 if pending and not activeUnknown and (not identity or not self.hardwareId or compatible(self.hardwareId,identity)) then
  self.state='NETWORK_SAMPLE_PENDING';self.candidate=nil;self.dirtySince=nil;self.networkUnverified=true;return
 end
 if not identity then
  -- Missing coherent identity freezes upward probing and persistence;
  -- live health separately handles absent source, failed reads and actual overload.
  self.state='NETWORK_UNVERIFIED';self.candidate=nil;self.dirtySince=nil;self.networkUnverified=true;return
 end
 local restored=false
 if identity~=self.hardwareId or self.networkUnverified then
  local wasUnverified=self.networkUnverified;self.networkUnverified=false
  local old=self.hardwareId;self.hardwareId=identity;self.candidate=nil
  if not old and self.saved and compatible(self.saved.identity,identity) then
   local saved=self.saved.caps
   for _,g in ipairs(groups) do if saved[g] then caps[g]=math.min(caps[g] or self.limits[g],saved[g]) end end
   self.state=self.loadReason=='backup' and 'RESTORED_BACKUP' or 'RESTORED';restored=true
  elseif old and compatible(old,identity) then
   self.state='REVALIDATED';restored=false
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
-- Startup restriction is an effective, temporary bound, not a learned cap.
function K:effectiveCaps(caps)
 local out={};for _,g in ipairs(groups) do out[g]=caps[g] end
 if not self.hardwareId and (self.saved or self.loadReason~='missing') then
  conservative(out,self.limits)
  for _,g in ipairs(groups) do if self.saved and self.saved.caps[g] then out[g]=math.min(out[g],self.saved.caps[g]) end end
 end
 return out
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
