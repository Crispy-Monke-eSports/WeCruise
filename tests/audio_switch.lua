-- Actual Audio listener with mocked Rednet and speaker. No hardware writes outside speaker.
package.path='tests/?.lua;audio/?.lua;'..package.path
local B=require('domination_bus')
local count=0;local function check(v,msg)assert(v,msg);count=count+1 end
local stops,starts,cancelled=0,0,0
local speaker={stop=function()stops=stops+1 end}
peripheral={find=function(kind)assert(kind=='speaker');return speaker end}
fs={exists=function(path)return not path:find('missing_voice',1,true) end,isDir=function()return false end,getSize=function()return 1 end}
B.open=function()return 'TEST'end
os.getComputerID=function()return 3 end
rednet={receive=function()return coroutine.yield('receive')end}
os.queueEvent=function()end;os.pullEvent=function()return coroutine.yield('wait')end
local threads={}
parallel={waitForAny=function(...)for i,f in ipairs({...})do threads[i]=coroutine.create(f)end end}
local function resume(i,...)local ok,v=coroutine.resume(threads[i],...);assert(ok,v);return v end
package.loaded.domination_audio_player={play=function(s,m,v,cancel)
 check(s==speaker and m=='/audio/music.dfpwm','correct player inputs')
 starts=starts+1;coroutine.yield('playing')
 if cancel() then cancelled=cancelled+1;return false end
 return true
end}
assert(loadfile('audio/domination_audio.lua'))('2')
resume(1);resume(2)
local currentSequence=0
local function modern(session,utc,sequence,enabled,id,events,sender,silent,skip,version)
 local source=sender or 2
 resume(1,source,B.packet('status',{commandVersion=version or B.commandVersion,coreId=source,
  coreSession=session,sessionStartedUtc=utc,statusUtc=utc+sequence,statusSequence=sequence,
  orderRevision=0,announcements=events,announcementsEnabled=enabled,audioRevision=0,
  audioSkipFlightId=id,audioSkipThrough=skip and #skip or nil,audioSilent=silent,flightId=id,phase='CRUISE'}))
end
local function send(enabled,revision,events,skip,id,sender,silent)
 currentSequence=currentSequence+1
 local source=sender or 2
 resume(1,source,B.packet('status',{commandVersion=B.commandVersion,coreId=source,coreSession='s',
  sessionStartedUtc=1000,statusUtc=1000+currentSequence,statusSequence=currentSequence,orderRevision=0,
  announcementsEnabled=enabled,audioRevision=revision,flightId=id,phase='CRUISE',
  announcements=events,audioSkipFlightId=id,audioSkipThrough=skip and #skip or nil,audioSilent=silent}))
end
send(true,0,{},nil,nil);resume(2)
send(true,0,{'before_departure'},nil,'flight');check(resume(2)=='playing','starts live call')
send(false,1,{'before_departure'},nil,'flight',99);check(stops==0,'wrong sender cannot mute')
send(false,1,{'before_departure'},nil,'flight');check(stops==1,'speaker stopped immediately by receive')
resume(2);check(cancelled==1,'running player cancelled')
send(false,1,{'before_departure','departure'},nil,'flight');resume(2);check(starts==1,'muted flight event not played')
send(true,2,{'before_departure','departure'},{'before_departure','departure'},'flight');resume(2);check(starts==1,'unmute does not play history')
send(true,2,{'before_departure','departure','descent'},{'before_departure','departure'},'flight');check(resume(2)=='playing','new event starts')
resume(2);local prior=stops
send(false,3,{'before_departure','departure','descent'},nil,'flight');check(stops==prior+1,'mute stops trailing buffered samples even after player returned')
-- A separate silent overlay never changes captain preference, stops queued/playing audio,
-- and consumes any event received while recovery is active.
send(true,4,{'before_departure','departure','descent'},{'before_departure','departure','descent'},'flight');resume(2)
send(true,4,{'before_departure','departure','descent','arrival'},{'before_departure','departure','descent'},'flight');check(resume(2)=='playing','arrival voice playing before recovery')
prior=stops;send(true,4,{'before_departure','departure','descent','arrival'},nil,'flight',nil,true);check(stops==prior+1,'silent recovery stops buffered sound');resume(2);check(cancelled==2,'silent recovery cancels player')
local played=starts;send(true,4,{'before_departure','departure','before_arrival','descent','arrival'},nil,'flight',nil,true);resume(2);check(starts==played,'no calls during silent recovery')
send(true,4,{'before_departure','departure','before_arrival','descent','arrival'},nil,'flight',nil,false);resume(2);check(starts==played,'silent calls not replayed on recovery exit')
send(true,4,{'before_departure'},nil,'new-flight');check(resume(2)=='playing','new captain flight still makes announcements')
resume(2)
-- A duplicate or retired status cannot mute or replay.
modern('modern',2000,1,true,'modern-flight',{'departure'})
check(resume(2)=='playing','canonical event starts matching sound')
local prior=stops;modern('modern',2000,1,false,'modern-flight',{})
check(stops==prior,'duplicate sequence cannot mute')
modern('new-boot',3000,1,false,'modern-flight',{})
check(stops==prior+1,'newer Core session stops playback');resume(2)
prior=stops;modern('modern',2000,99,true,'modern-flight',{'arrival'})
check(stops==prior,'retired Core session ignored')
modern('old-version',4000,1,true,'old-legacy',{'arrival'},nil,nil,nil,B.commandVersion-1)
check(stops==prior,'incompatible status ignored')
modern('new-boot',3000,2,true,'next-flight',{'missing_voice','custom_voice','custom_voice'})
check(resume(2)=='playing','missing voice skipped, arbitrary safe name played')
check(resume(2)=='playing','same sound key at next index is a separate occurrence')
resume(2);local played=starts
modern('new-boot',3000,3,true,'next-flight',{'missing_voice','custom_voice','custom_voice'})
resume(2);check(starts==played,'repeated snapshot cannot replay either occurrence')
modern('new-boot',3000,4,true,nil,{})
check(stops==prior+1,'clearing flight stops previously buffered sound without stopping an idle speaker')
print('PASS: '..count..' audio listener/speaker switch assertions.')
