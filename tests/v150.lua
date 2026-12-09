-- Plan authorization, reliable audio event ledger, and sample-accurate playback envelope.
package.path='core/?.lua;audio/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local M=require('domination_mission');local C=require('domination_config');C.cruiseY=226;C.seaHullOffset=0; -- synthetic fixtures use a hull-level pose reference
local A=require('domination_audio_events')
local H=dofile('tests/fixtures/fixed_flight.lua')
local n=0
local function check(ok,msg) assert(ok,msg);n=n+1 end
local function sample(z,y)
 return H.pose({x=0,z=z or 0,y=y or 80,heading=0,tilt=0,rate=0,pitchRate=0,rollRate=0,yawRate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,time=0,dt=.05,pressure=1})
end
local function radar(s,ground) H.scan(s,ground) end
local function status(m,s)return M.status(m,s,s.radar) end
local function events(m)return table.concat(m.announcements or {},',')end
local s=sample();local m=M.new();local gas={ready=true}
check(not M.clearance(m,'x',s),'cannot clear without plan')
check(not M.plan(m,{x=3,z=2,clearance=0},s,'bad'),'invalid plan refused')
check(M.plan(m,{x=0,z=2001,clearance=1,label='World border'},s,'p1'),'valid pending plan')
check(m.dest==nil and m.pending.z==2001 and m.phase=='WAIT_CLEARANCE','pending isolated from nav')
local g=H.step(M,m,s,gas);check(g.z==s.z and g.y==s.y and not g.travel and not g.fullCruise,'pending holds original position')
local st=status(m,s);check(st.destination.label=='World border' and st.departurePending and st.progress==0 and st.elapsed==0,'pending status shows next destination')
check(events(m)=='before_departure','one event when planned')
check(M.plan(m,{x=0,z=2001,clearance=1},s,'p2'),'replace pending plan')
check(not M.clearance(m,'p1',s),'stale authorization refused')
check(M.clearance(m,'p2',s),'matching clearance accepted')
check(m.phase=='DEPART' and m.dest and not m.pending,'active only after clearance')
check(not M.clearance(m,'p2',s),'second clearance refused')
check(not M.plan(m,{x=1,z=1,clearance=1},s,'p3'),'active flight cannot be silently replaced')
H.step(M,m,s,gas);check(events(m)=='before_departure','departure audio waits for radar when departure is inhibited')
radar(s,79);H.step(M,m,s,gas);check(events(m)=='before_departure,departure','departure event when climbing permitted')
H.climbSettled(M,m,s,gas);check(m.phase=='ALT_HOLD','enters cruise')
s.z=1000;H.step(M,m,s,gas);check(events(m)=='before_departure,departure','1001 blocks not yet')
s.z=1001;H.step(M,m,s,gas);check(events(m)=='before_departure,departure,before_arrival','1000 blocks and long flight')
s.z=1000;H.step(M,m,s,gas);s.z=1001;H.step(M,m,s,gas);check(#m.announcements==3,'threshold recross does not duplicate')
s.z=2001;H.step(M,m,s,gas);check(m.phase=='ALIGN','arrival alignment')
s.time=s.time+C.arrivalAlignDwell+.1;H.step(M,m,s,gas);check(m.phase=='DESCEND' and m.announcements[4]=='descent','descent event on actual gated transition')
s.radar=nil;H.step(M,m,s,gas);check(m.phase=='ALIGN','alignment loss')
radar(s,79);H.step(M,m,s,gas);s.time=s.time+C.arrivalAlignDwell+.1;H.step(M,m,s,gas);check(m.phase=='DESCEND' and #m.announcements==4,'resumed descent no duplicate')
s.y=80;radar(s,79);H.step(M,m,s,gas);s.time=s.time+C.arrivalVerifiedDwell+.1;H.step(M,m,s,gas);check(m.phase=='ARRIVED' and m.announcements[5]=='arrival','arrival event only after settled dwell')
H.step(M,m,s,gas);check(#m.announcements==5,'arrival hold no duplicate')
local finished=status(m,s).elapsed;s.time=s.time+60;H.step(M,m,s,gas);check(status(m,s).elapsed==finished,'arrived flight duration remains frozen')
check(M.plan(m,{x=0,z=4001,clearance=1},s,'p4'),'plan from arrived')
g=H.step(M,m,s,gas);check(g.z==2001 and g.y==80,'new plan holds arrival position')
check(M.clearance(m,'p4',s),'exact 2000 route');H.climbSettled(M,m,s,gas);s.z=3001;H.step(M,m,s,gas);check(events(m)=='before_departure,departure','exactly 2000 excludes before_arrival')
M.hold(m,s);check(not m.flightId and not m.pending and not m.dest,'hold cancels active ledger')
check(M.plan(m,{x=0,z=2000,clearance=1},s,'p5'),'pending after hold');M.hold(m,s);check(not M.clearance(m,'p5',s),'hold cancels authorization')
-- Audio receives status snapshots asynchronously. Repeated packets and missed transitions.
local a=A.new();A.sync(a,{announcements={},phase='STANDBY'})
local plan={flightId='a',departurePending=true,phase='WAIT_CLEARANCE',announcements={'before_departure'}}
A.sync(a,plan);A.sync(a,plan);local j=A.pop(a);check(j and j.name=='before_departure' and not A.pop(a),'duplicate status enqueues once')
A.sync(a,{flightId='a',phase='DESCEND',announcements={'before_departure','departure','before_arrival','descent'}})
check(A.pop(a).name=='departure' and A.pop(a).name=='before_arrival' and A.pop(a).name=='descent','missed snapshots recover ordered events')
A.sync(a,{flightId='a',phase='ARRIVED',announcements={'before_departure','departure','before_arrival','descent','arrival'}});check(A.pop(a).name=='arrival','arrival queued')
A.sync(a,{announcements={},phase='HOLD'});check(not A.current(a,j) and not A.pop(a),'cancel invalidates playing job and queue')
A.sync(a,plan);check(A.pop(a).name=='before_departure','new ledger after cancellation')
local b=A.new();A.sync(b,{flightId='b',phase='CRUISE',announcements={'before_departure','departure'}});check(not A.pop(b),'audio restart in cruise does not replay old calls')
A.sync(b,{flightId='b',phase='CRUISE',announcements={'before_departure','departure','before_arrival'}});check(A.pop(b).name=='before_arrival','new live event after restart')
local c=A.new();A.sync(c,plan);check(A.pop(c).name=='before_departure','audio boots with pending plan')
-- Audio gate: no replay after mute, even when the audio computer missed muted packets.
local a=A.new()
local function snap(enabled,revision,events,skip,flight,pending)
 return {flightId=flight or 'mute-flight',phase=pending and 'WAIT_CLEARANCE' or 'CRUISE',departurePending=pending,announcements=events,announcementsEnabled=enabled,audioRevision=revision,audioSkipFlightId=flight or 'mute-flight',audioSkipThrough=skip and #skip or nil}
end
A.sync(a,{announcements={},announcementsEnabled=true,audioRevision=0})
A.sync(a,snap(true,0,{'before_departure'}));local active=A.pop(a);check(A.current(a,active),'active announcement before mute')
A.sync(a,snap(true,0,{'before_departure','departure'}));check(#a.queue==1,'second announcement queued')
check(A.sync(a,snap(false,1,{'before_departure','departure'})),'mute transition signaled')
check(not A.current(a,active) and not A.pop(a),'mute cancels active and clears queue')
A.sync(a,snap(false,1,{'before_departure','departure','before_arrival'}));check(not A.pop(a),'events while muted skipped')
A.sync(a,snap(true,0,{'before_departure','departure'}));check(not a.enabled and not A.pop(a),'old revision cannot unmute')
A.sync(a,snap(true,2,{'before_departure','departure','before_arrival'},{'before_departure','departure','before_arrival'}));check(not A.pop(a) and not A.current(a,active),'unmute does not revive cancelled audio')
A.sync(a,snap(true,2,{'before_departure','departure','before_arrival','descent'},{'before_departure','departure','before_arrival'}));check(A.pop(a).name=='descent','new event plays after unmute')
local missed=A.new();A.sync(missed,{announcements={},announcementsEnabled=true,audioRevision=0});A.sync(missed,snap(true,0,{'before_departure'}));local old=A.pop(missed)
check(A.sync(missed,snap(true,2,{'before_departure','departure','before_arrival','descent'},{'before_departure','departure','before_arrival'})),'missed toggle detected by revision')
check(not A.current(missed,old) and A.pop(missed).name=='descent' and not A.pop(missed),'missed muted snapshots do not replay history')
local reboot=A.new();A.sync(reboot,snap(false,3,{'before_departure'},nil,'new-flight',true));check(not A.pop(reboot),'audio reboot while muted does not play pending plan')
A.sync(reboot,snap(true,4,{'before_departure'},{'before_departure'},'new-flight',true));check(not A.pop(reboot),'enable while pending does not replay')
A.sync(reboot,snap(true,4,{'before_departure'},nil,'later-flight',true));check(A.pop(reboot).name=='before_departure','later route plays normally')
-- Mock DFPWM decoder emits constant PCM samples, allowing exact envelope assertions.
package.preload['cc.audio.dfpwm']=function() return {make_decoder=function() return function(raw)local out={};for i=1,#raw*8 do out[i]=raw:byte(1) end;return out end end} end
local music=string.rep(string.char(100),3100);local voice=string.rep(string.char(80),6000)
local files={music=music,voice=voice};local opened,closed=0,0
fs={exists=function(p)return files[p]~=nil end,isDir=function()return false end,getSize=function(p)return #files[p] end,open=function(p,mode)
 local pos=1;opened=opened+1;return {read=function(n)if pos>#files[p] then return nil end;local v=files[p]:sub(pos,pos+n-1);pos=pos+#v;return v end,close=function()closed=closed+1 end} end}
local P=require('domination_audio_player');local pos=0;local marks={0,72000,240000,552000,600000,624000,647999,648000,696000,1000000,1175999,1271999};local observed={};local maxvol=true;local frames=0;local waits=0
-- The single-speaker player uses the current event-driven buffer worker.
local audioClock=0;local timer=0
os.clock=function()return audioClock end
os.startTimer=function(t)timer=timer+1;audioClock=audioClock+t;return timer end
os.cancelTimer=function()end
os.pullEvent=function()waits=waits+1;return 'timer',timer end
parallel={waitForAll=function(...)for _,job in ipairs({...})do job()end end}
sleep=function()waits=waits+1 end
local reject=true
local speaker={playAudio=function(buf,vol)
 if reject then reject=false;return false end
 reject=true;frames=frames+1;maxvol=maxvol and vol==3
 for _,i in ipairs(marks) do if i>=pos and i<pos+#buf then observed[i]=buf[i-pos+1] end end
 pos=pos+#buf;return true end}
check(P.play(speaker,'music','voice'),'player finishes')
check(pos==(25.5+1)*48000,'full sample count: 10 second holds and fades')
check(maxvol and waits==frames,'maximum speaker volume and buffer backpressure')
check(observed[0]==0 and observed[72000]==70 and observed[240000]==70 and observed[552000]==70,'fade in and 10 second intro hold')
check(observed[600000]==78 and observed[624000]==78 and observed[647999]==78,'ducked music plus speech at 5s-style offset updated to 12.5s')
check(observed[648000]==10 and observed[696000]==70 and observed[1000000]==70 and observed[1175999]==70,'restore and 10 second outro hold')
check(observed[1271999]==0,'final fade reaches silence')
check(opened==closed,'all file handles closed including looped music')
local old=pos;check(not P.play(speaker,'music','voice',function()return pos>old end),'playback cancellation');check(opened==closed,'cancel closes handles')
print('PASS: '..n..' v1.5.0 clearance, announcement and audio checks; '..frames..' mock buffers.')
