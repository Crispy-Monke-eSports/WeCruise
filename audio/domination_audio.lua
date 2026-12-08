-- WeCruise Passenger Audio System. Read-only Rednet listener, separate from FCS.
-- Usage: domination_audio CORE_ID [speaker_name]
local B=require('domination_bus')
local A=require('domination_audio_events')
local P=require('domination_audio_player')
local args={...};local core=tonumber(args[1])
assert(core and core>=0 and core==math.floor(core),'Usage: domination_audio CORE_ID [speaker_name]')
local music='/audio/music.dfpwm'
local dir='/audio/announcements/'
local names={'before_departure','departure','before_arrival','descent','arrival'}
local function exists(p)return fs.exists(p) and not fs.isDir(p) and fs.getSize(p)>0 end
if not exists(music) then music='/music.dfpwm' end
local function announcement(name)
 local path=dir..name..'.dfpwm';if exists(path) then return path end
 for _,legacy in ipairs({'/announcments/','/announcements/','/anouncment/'}) do
  local p=legacy..name..'.dfpwm';if exists(p) then return p end
 end
 return path
end
assert(exists(music),'Missing or empty: '..music)
for _,name in ipairs(names) do if not exists(announcement(name)) then print('WARNING: missing '..announcement(name)) end end
local function getSpeaker() if args[2] then return peripheral.wrap(args[2]) end;return peripheral.find('speaker') end
assert(getSpeaker(),'No speaker attached')
B.open()
local state=A.new();local statusTracker=B.statusTracker()
print('WeCruise Audio | LZ 01 Domination')
print('Listening to Core #'..core)
local function receive()
 while true do
  local id,p=rednet.receive(B.protocol)
  if id==core and B.valid(p,'status') then
   local view=B.clientView(p.body,'audio')
   if view and statusTracker:accept(p.body) then
   local changed=A.sync(state,view)
   -- Stop already buffered sound too, even if the player just finished submitting it.
   if changed then
    local speaker=getSpeaker()
    if speaker and speaker.stop then pcall(speaker.stop) end
   end
   -- A cleared plan can wake the playback coroutine without sending orders to Core.
   os.queueEvent('wecruise_audio_update')
   end
  end
 end
end
local function playback()
 while true do
  local job=A.pop(state)
  if not job then os.pullEvent('wecruise_audio_update')
  elseif A.current(state,job) then
   local speaker=getSpeaker()
   if not speaker then print('No speaker; skipped '..job.name)
   elseif not exists(announcement(job.name)) then print('Missing audio; skipped '..job.name)
   else
    print('Playing '..job.name)
    local ok,completed=pcall(P.play,speaker,music,announcement(job.name),function()return not A.current(state,job) end)
    if not ok or not completed then
     if speaker.stop then pcall(speaker.stop) end
     if not ok then if completed=='Terminated' then error(completed,0) end;print('Audio error: '..tostring(completed)) end
    end
   end
  end
 end
end
if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end
parallel.waitForAny(receive,playback)
