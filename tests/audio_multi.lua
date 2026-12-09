-- Shared playback: actual PCM fan-out, then independent Audio/Passenger services.
package.path='src/shared/?.lua;'..package.path
local P=require('domination_audio_player')
local function check(ok,msg)assert(ok,msg)end
local clock=0;os.clock=function()return clock end;sleep=function(t)clock=clock+t end
local timers,id={},0
os.startTimer=function(t)id=id+1;timers[id]=clock+t;return id end
os.cancelTimer=function(i)timers[i]=nil end
os.pullEvent=function()return coroutine.yield()end
parallel={waitForAll=function(...)
 local threads={}
 local function resume(co,...)local ok,e=coroutine.resume(co,...);assert(ok,e)end
 for _,fn in ipairs({...})do local co=coroutine.create(fn);threads[#threads+1]=co;resume(co)end
 while true do
  local active=false;for _,co in ipairs(threads)do if coroutine.status(co)~='dead' then active=true end end
  if not active then return end
  local earliest,at;for k,v in pairs(timers)do if not at or v<at then earliest,at=k,v end end
  assert(earliest,'expected pending timer');clock=math.max(clock,at);timers[earliest]=nil
  for _,co in ipairs(threads)do if coroutine.status(co)~='dead' then resume(co,'timer',earliest)end end
 end
end}
package.loaded['cc.audio.dfpwm']={make_decoder=function()return function(raw)
 local samples={};for i=1,#raw*8 do samples[i]=1 end;return samples
end end}
fs={exists=function()return true end,isDir=function()return false end,getSize=function(p)return p:find('music',1,true) and 1200 or 1 end,
 open=function(p)local left=fs.getSize(p);return {read=function(n)local k=math.min(n,left);if k<=0 then return nil end;left=left-k;return string.rep('a',k)end,close=function()end}end}
local fast,slow,broken,stalled={},{},{},{}
local acceptedFast,acceptedSlow={},{}
local pending;local brokenStops,stallStops=0,0
fast.playAudio=function(buffer,volume)check(volume==3,'maximum speaker volume');acceptedFast[#acceptedFast+1]=buffer;return true end
slow.playAudio=function(buffer)
 if pending~=buffer then pending=buffer;return false end
 acceptedSlow[#acceptedSlow+1]=buffer;return true
end
broken.playAudio=function()error('detached')end;broken.stop=function()brokenStops=brokenStops+1 end
stalled.playAudio=function()return false end;stalled.stop=function()stallStops=stallStops+1 end
check(P.play({fast,slow,broken,stalled},'/audio/music.dfpwm','/audio/announcements/custom_voice.dfpwm'),'healthy speakers finish')
check(#acceptedFast>10 and #acceptedFast==#acceptedSlow,'every chunk accepted once by both healthy speakers')
for i,v in ipairs(acceptedFast)do check(v==acceptedSlow[i],'same mixed chunk shared across speakers')end
check(brokenStops==1 and stallStops==1,'failed and stalled targets removed independently')
local stops=0;local one={playAudio=function()return true end,stop=function()stops=stops+1 end}
local checks=0
check(not P.play(one,'/audio/music.dfpwm','/audio/announcements/custom_voice.dfpwm',function()checks=checks+1;return checks>3 end),'cancel aborts PCM')
check(stops==1,'cancel also clears buffered samples')

local S=require('domination_audio_service')
local current,selected;local played={};local stopped={}
local function speaker(name)return {name=name,playAudio=function()return true end,stop=function()stopped[name]=(stopped[name] or 0)+1 end}end
local rooms={audio={left=speaker('bow'),right=speaker('mid')},passenger={back=speaker('salon')},extra={front=speaker('stern')},empty={},wired={speaker_0=speaker('wired1'),speaker_1=speaker('wired2')}}
local remote=speaker('unassigned remote')
peripheral={getType=function(n)return rooms[current][n] and 'speaker' or (n=='speaker_shared' and 'speaker') end,
 wrap=function(n)return rooms[current][n] or (n=='speaker_shared' and remote) end,
 find=function()return remote end}
settings={get=function(k)if k=='wecruise.speakers' then return selected end end}
os.queueEvent=function()end;os.pullEvent=function()return coroutine.yield('wait')end
local old=P.play
P.play=function(targets,music,voice,cancel)
 if targets.playAudio then targets={targets} end
 local names={};for _,s in ipairs(targets)do names[#names+1]=s.name end
 played[current]={names=table.concat(names,','),voice=voice,cancel=cancel}
 coroutine.yield('playing')
 return not cancel()
end
local clients={}
local function create(name,role)
 current=name;local s=S.new(role);local co=coroutine.create(function()s:run()end)
 local function step()current=name;local ok,v=coroutine.resume(co);check(ok,v);return v end
 check(step()=='wait','starts idle')
 clients[name]={state=s,step=step}
end
create('audio','audio');create('passenger','passenger');create('extra','audio');create('empty','passenger');create('wired','passenger')
local function status(name,st)current=name;clients[name].state:sync(st)end
local function all(st)for name in pairs(clients)do status(name,st)end end
all({coreSession='core',audioRevision=0,announcements={}})
all({coreSession='core',audioRevision=0,flightId='flight',announcements={'custom_voice'}})
for _,n in ipairs({'audio','passenger','extra'})do check(clients[n].step()=='playing',n..' starts same Core occurrence')end
check(clients.empty.step()=='wait' and not played.empty,'no local speaker is a silent no-op, remote not claimed')
selected='speaker_0,speaker_1,speaker_0'
check(clients.wired.step()=='playing','explicit wired speakers selected');selected=nil
check(played.audio.names=='bow,mid' and played.passenger.names=='salon' and played.extra.names=='stern' and played.wired.names=='wired1,wired2','correct local and explicit target sets')
for _,v in pairs(played)do check(v.voice=='/audio/announcements/custom_voice.dfpwm','arbitrary future sound key')end
all({coreSession='core',audioRevision=0,flightId='flight',announcements={'custom_voice'}})
all({coreSession='core',audioRevision=1,flightId='flight',announcements={'custom_voice'},announcementsEnabled=false})
for _,v in pairs(played)do check(v.cancel(),'mute cancels every active client')end
for _,n in ipairs({'bow','mid','salon','stern','wired1','wired2'})do check(stopped[n]==1,'mute stops '..n)end
for _,n in ipairs({'audio','passenger','extra','wired'})do check(clients[n].step()=='wait','returns idle after mute')end
all({coreSession='core',audioRevision=2,flightId='flight',announcements={'custom_voice'},announcementsEnabled=true,audioSkipFlightId='flight',audioSkipThrough=1})
for _,n in ipairs({'audio','passenger','extra','empty','wired'})do check(clients[n].step()=='wait','unmute does not replay history')end
P.play=old
print('PASS: shared multi-speaker PCM, independent clients, wired selection, future sounds and ship-wide mute')
