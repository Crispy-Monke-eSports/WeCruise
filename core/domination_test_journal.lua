-- Durable summaries only. This module never restores or grants flight authority.
local J={};J.__index=J
local streams={'results','navResults','verticalResults','faultResults'}
local root='/data/test_results'
local maxDocuments,maxQueue,maxBytes=256,64,8192

local function finite(n) return type(n)=='number' and n==n and math.abs(n)<math.huge end
local function hash(v)
 if type(v)=='string' and #v==40 and not v:find('[^%x]') then return v:lower() end
 return 'unknown'
end
local function clip(v)
 if type(v)=='string' then return v:sub(1,256) end
end
local function copy(v,seen,depth)
 if finite(v) or type(v)=='boolean' then return v end
 if type(v)=='string' then return clip(v) end
 if type(v)~='table' or depth>=5 or seen[v] then return nil end
 seen[v]=true
 local out,n={},0
 for k,x in pairs(v) do
  if type(k)=='string' and #k<=64 and n<96 then out[k]=copy(x,seen,depth+1);n=n+1 end
 end
 seen[v]=nil
 return out
end
local function pose(s)
 if not s then return nil end
 return copy({x=s.x,y=s.y,z=s.z,heading=s.heading,speed=s.speed,vy=s.vyWorld,
  yawRate=s.yawRate,tilt=s.tilt,pressure=s.pressure}, {},0)
end
local function summaries(q,stream,visit)
 local list=q[stream]
 if type(list)~='table' then return end
 for i=1,64 do
  local r=list[i]
  if type(r)~='table' then break end
  visit(i,r,(r.interrupted or r.completed==false) and 'interrupted' or 'completed')
 end
end
local function key(m,q,stream,n,outcome)
 return table.concat({m.flightId,q.version,tostring(q.priorResultsCommit or 'standard'),
  stream,n,outcome},'|')
end
function J.new(io,codec,options)
 options=options or {}
 return setmetatable({fs=io,codec=codec,base=options.path or root,reserve=options.reserve or 262144,
  pending={},seen={},limit=options.maxDocuments or maxDocuments,dropped=0,stored=0},J)
end
function J:status()
 return {pending=#self.pending,stored=self.stored,dropped=self.dropped,error=self.error}
end
function J:prime(m)
 -- A restored checkpoint may contain older summaries. No retroactive commit
 -- attribution: only results made on this boot enter the journal.
 local q=m and m.testFlight
 if not q or not m.flightId then return end
 for _,stream in ipairs(streams) do
  summaries(q,stream,function(i,r,outcome) self.seen[key(m,q,stream,i,outcome)]=true end)
 end
end
local function enqueue(self,m,q,stream,n,result,outcome,s,source,start)
 local id=key(m,q,stream,n,outcome)
 if self.seen[id] then return end
 if #self.pending>=maxQueue then self.dropped=self.dropped+1;return end
 self.seen[id]=true
 local row={schema=1,id=id,flightId=m.flightId,sessionId=clip(source.sessionId),
  gitCommit=hash(source.gitCommit),utc=source.utc,testVersion=q.version,
  campaign=clip(q.priorResultsCommit) or 'standard',stream=stream,index=n,trial=clip(result.name or result.stage or result.method) or q.trial or q.index,
  outcome=outcome,lowAltitude=finite(result.startDown) and result.startDown<45 or nil,
  start=start,endPose=pose(s),result=copy(result,{},0),
  recorder={path='/data/flight_recorder/latest',flightId=m.flightId,sessionId=clip(source.recorderSession)}}
 self.pending[#self.pending+1]=row
end
function J:observe(m,s,source)
 local q=m and m.testFlight
 if not q or type(m.flightId)~='string' then self.active=nil;return end
 local active=self.active
 if active and active.flightId~=m.flightId then active=nil end
 for _,stream in ipairs(streams) do
  summaries(q,stream,function(i,r,outcome)
   enqueue(self,m,q,stream,i,r,outcome,s,source,active and active.pose)
  end)
 end
 if not active or active.stage~=q.stage or active.stageSince~=q.stageSince then
  self.active={flightId=m.flightId,stage=q.stage,stageSince=q.stageSince,pose=pose(s)}
 end
 if q.stage=='ABORT' or q.stage=='RETURN' and q.reason~='COMPLETE' then
  self:interrupt(m,s,source,q.reason or 'INTERRUPTED')
 end
end
function J:interrupt(m,s,source,reason)
 local q=m and m.testFlight
 if not q or type(m.flightId)~='string' or (q.stage=='RETURN' and q.reason=='COMPLETE') then return end
 enqueue(self,m,q,'lifecycle',1,{stage=q.stage,reason=clip(reason)},'interrupted',s,source,
  self.active and self.active.flightId==m.flightId and self.active.pose)
end
local function requireHandle(io,path,mode)
 local h,e=io.open(path,mode);assert(h,e or 'journal open failed');return h
end
function J:load()
 if self.loaded then return end
 local io=self.fs
 if not io.exists(self.base) then io.makeDir(self.base) end
 local known,count,last={},0,0
 for _,name in ipairs(io.list(self.base)) do
  local index=tonumber(name:match('^(%d%d%d%d%d%d)%.json$'))
  if index then
   count=count+1;last=math.max(last,index)
   assert(count<=self.limit,'test journal full; archive its files before continuing')
   local path=self.base..'/'..name
   if io.getSize then assert(io.getSize(path)<=maxBytes,'test journal row oversized') end
   local h=requireHandle(io,path,'r');local ok,raw=pcall(h.readAll);h.close();assert(ok,raw)
   local r=self.codec.unserializeJSON(raw)
   assert(type(r)=='table' and r.schema==1 and type(r.id)=='string','unknown or corrupt test journal schema')
   known[r.id]=true
  end
 end
 self.stored=count;self.last=last;self.known=known;self.loaded=true
end
local function flush(self)
 local row=self.pending[1];if not row then return end
 self:load()
 if not self.known[row.id] then
  assert(self.stored<self.limit and self.last<999999,'test journal full; archive its files before continuing')
  local io=self.fs
  local raw=self.codec.serializeJSON(row)
  assert(#raw<=maxBytes,'test journal row oversized')
  local free=io.getFreeSpace and io.getFreeSpace(self.base)
  assert(free=='unlimited' or (type(free)=='number' and free>=self.reserve+#raw),'test journal storage reserve')
  local tmp=self.base..'/pending.tmp'
  if io.exists(tmp) then io.delete(tmp) end
  local h=requireHandle(io,tmp,'w');local ok,err=pcall(h.write,raw)
  local closed,closeErr=pcall(h.close);assert(ok,err);assert(closed,closeErr)
  local n=self.last+1;local path=self.base..'/'..string.format('%06d.json',n)
  io.move(tmp,path)
  self.last=n;self.stored=self.stored+1;self.known[row.id]=true
 end
 table.remove(self.pending,1)
end
function J:tick(now)
 if self.retryAfter and now<self.retryAfter then return end
 local ok,err=pcall(flush,self)
 if not ok then
  self.error=tostring(err);self.retryAfter=now+5
  -- A failed/ambiguous move may have committed; rescan before retrying.
  self.loaded=false
 else self.error=nil;self.retryAfter=nil end
end
return J
