-- Runtime Supervisor. Owns worker lifecycle and timing; no flight policy.
local State=require('domination_state')
local R={};R.__index=R
function R.new(clock,sleep)
 return setmetatable({clock=clock,sleep=sleep,workers={},systemMode='BOOTING'},R)
end
function R:setMode(mode)
 assert(mode=='BOOTING' or mode=='SELF_TEST' or mode=='READY' or mode=='MAINTENANCE' or mode=='FAILED','Unknown system mode')
 self.systemMode=mode
end
function R:register(name,critical,interval)
 assert(not self.workers[name],'Duplicate worker '..name)
 self.workers[name]={critical=critical,interval=interval,state='WAITING',cycles=0,failures=0,deadlineMisses=0}
end
function R:heartbeat(name,started)
 local w=assert(self.workers[name],'Unknown worker '..name)
 local now=self.clock()
 w.cycles=w.cycles+1;w.lastWork=math.max(0,now-started)
 if w.lastStarted then
  w.lastInterval=math.max(0,started-w.lastStarted)
  if w.interval and w.lastInterval>w.interval*1.5 then w.deadlineMisses=w.deadlineMisses+1 end
 end
 w.lastStarted=started;w.lastCompleted=now;w.state='RUNNING'
end
function R:wrap(name,run,onFailure)
 local w=assert(self.workers[name],'Unknown worker '..name)
 return function()
  while true do
   w.state='RUNNING';w.lastRestart=self.clock()
   local ok,why=pcall(run)
   if not ok and why=='Terminated' then error(why,0) end
   w.failures=w.failures+1;w.lastFailure=self.clock()
   w.error=ok and 'Unexpected worker return' or tostring(why);w.state='RETRY'
   -- Owner callback must revoke unsafe work before this worker is restarted.
   onFailure(name,w.error,w.critical)
   self.sleep(.25)
  end
 end
end
function R:snapshot()
 local now=self.clock();local out={systemMode=self.systemMode,time=now,workers=State.copy(self.workers)}
 for _,w in pairs(out.workers)do
  w.age=w.lastCompleted and math.max(0,now-w.lastCompleted) or nil
  w.overdue=w.interval and w.age and w.age>w.interval*3 or false
 end
 return out
end
return R
