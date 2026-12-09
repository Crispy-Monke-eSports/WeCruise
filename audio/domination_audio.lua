-- WeCruise Passenger Audio System. Read-only Rednet listener, separate from FCS.
-- wecruise-auto-discovery
local B=require('domination_bus')
local A=require('domination_audio_events')
local P=require('domination_audio_player')
local args={...}
local speakerName=wecruise_peripheral or args[2]
local music='/audio/music.dfpwm'
local announcements='/audio/announcements/'
local function exists(path)return fs.exists(path) and not fs.isDir(path) and fs.getSize(path)>0 end
local function getSpeaker()
 if speakerName then return peripheral.wrap(speakerName) end
 return peripheral.find('speaker')
end
pcall(B.open)
local state=A.new()
local discovery=B.discovery(os.clock,os.epoch and function()return os.epoch('utc')end,wecruise_core_id or tonumber(args[1]))
print('Audio | väntar på Core')
local function receive()
 local warned
 while true do
  local id,p=rednet.receive(B.protocol,1)
  if not id then pcall(B.open)
  elseif B.valid(p,'status') then
   local accepted,reason=discovery:accept(id,p.body)
   if accepted then
    warned=nil
    local changed=A.sync(state,p.body)
    -- Cancelling a job must also clear samples already buffered in the speaker.
    if changed then
     local speaker=getSpeaker()
     if speaker and speaker.stop then pcall(speaker.stop) end
    end
    os.queueEvent('wecruise_audio_update')
   elseif reason and reason~=warned then print(reason);warned=reason end
  end
 end
end
local function playback()
 while true do
  local job=A.pop(state)
  if not job then os.pullEvent('wecruise_audio_update')
  elseif A.current(state,job) then
   local speaker=getSpeaker()
   local voice=announcements..job.name..'.dfpwm'
   if not speaker then print('No speaker; skipped '..job.name)
   elseif not exists(voice) then print('Ljudfil saknas; hoppar över '..job.name)
   elseif not exists(music) then print('Bakgrundsmusiken saknas; hoppar över '..job.name)
   else
    print('Playing '..job.name)
    local ok,completed=pcall(P.play,speaker,music,voice,function()return not A.current(state,job) end)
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
