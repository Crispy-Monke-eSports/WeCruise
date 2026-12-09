-- Exercise the real mixer/player using deterministic timer and peripheral mocks.
package.path='src/shared/?.lua;'..package.path
local P=require('domination_audio_player')
local now,timerId,timers=0,0,{}
os.clock=function()return now/1000 end
os.epoch=function()return now end
os.startTimer=function(seconds)
 timerId=timerId+1;timers[timerId]=now+math.ceil(seconds*20)*50;return timerId
end
os.cancelTimer=function(id)timers[id]=nil end
local function nextTimer()
 local id,time
 for k,v in pairs(timers)do if not time or v<time then id,time=k,v end end
 assert(id,'no pending timer')
 now=math.max(now,time);timers[id]=nil;return 'timer',id
end
os.pullEvent=function()
 if coroutine.isyieldable() then return coroutine.yield() end
 return nextTimer()
end
sleep=function(seconds)now=now+math.ceil(seconds*20)*50 end
parallel={waitForAll=function(...)
 local threads={}
 local function resume(co,...)
  local ok,why=coroutine.resume(co,...);assert(ok,why)
 end
 for i,f in ipairs({...})do threads[i]=coroutine.create(f);resume(threads[i]) end
 while true do
  local active=false
  for _,co in ipairs(threads)do if coroutine.status(co)~='dead' then active=true end end
  if not active then return end
  local ev,id=nextTimer()
  for _,co in ipairs(threads)do if coroutine.status(co)~='dead' then resume(co,ev,id) end end
 end
end}
local data={music=string.rep('x',6000),voice=string.rep('y',600)}
fs={exists=function(path)return data[path]~=nil end,isDir=function()return false end,
 getSize=function(path)return #data[path] end,
 open=function(path)
  local pos=1
  return {read=function(n)
   if pos>#data[path] then return nil end
   local chunk=data[path]:sub(pos,pos+n-1);pos=pos+#chunk;return chunk
  end,close=function()end}
 end}
package.loaded['cc.audio.dfpwm']={make_decoder=function()return function(raw)
 local out={};for i=1,#raw*8 do out[i]=32 end;return out
end end}
local function speaker(name,stall)
 local sp={name=name,calls=0,stops=0,buffers={}}
 sp.playAudio=function(buffer,volume)
  sp.calls=sp.calls+1;sp.volume=volume
  if stall then return false end
  sp.start=sp.start or now;sp.buffers[#sp.buffers+1]=buffer
  return true
 end
 sp.stop=function()sp.stops=sp.stops+1 end
 return sp
end
peripheral={getName=function(sp)return sp.name end}
local a,b,slow=speaker('a'),speaker('b'),speaker('slow',true)
local opts={startUtc=2000,endUtc=28000,volume=1.5,music=P.describe('music'),voice=P.describe('voice')}
assert(P.play({a,b,slow},'music','voice',nil,opts))
assert(a.start==2000 and b.start==2000,'same scheduled initial acceptance')
assert(slow.stops==1 and slow.calls<=9,'stalled speaker isolated quickly')
assert(a.volume==1.5 and #a.buffers==#b.buffers and #a.buffers>1)
for i,buf in ipairs(a.buffers)do assert(buf==b.buffers[i],'one mixed buffer shared across speakers')end
local modestLag=speaker('lag');now=2500
assert(P.play(modestLag,'music','voice',nil,opts) and modestLag.start==2500,'modest scheduler delay no longer drops whole announcement')
local late=speaker('late');now=3500
assert(not P.play(late,'music','voice',nil,opts) and late.calls==0)
-- UTC may advance during playback even if the local peripheral remains healthy.
local lagged=speaker('server-lag');now=0
local accept=lagged.playAudio
lagged.playAudio=function(buffer,volume)local ok=accept(buffer,volume);now=now+1200;return ok end
assert(P.play(lagged,'music','voice',nil,opts) and #lagged.buffers>10,'server lag after start does not silence a healthy speaker')
local mismatch=speaker('mismatch');now=0
local old=opts.voice;opts.voice={bytes=old.bytes,checksum='0:0'}
assert(not P.play(mismatch,'music','voice',nil,opts) and mismatch.calls==0)
opts.voice=old
local cancelled=speaker('cancelled')
assert(not P.play(cancelled,'music','voice',function()return now>=1000 end,opts) and cancelled.calls==0)
print('PASS: scheduled first buffer, shared mix, slow-speaker isolation, volume, late skip, checksum and cancellation')
