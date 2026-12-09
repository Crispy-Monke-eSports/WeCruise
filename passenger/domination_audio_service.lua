-- Common read-only announcement service for Passenger and Audio.
local A=require('domination_audio_events')
local P=require('domination_audio_player')
local S={};S.__index=S
local sides={'left','right','top','bottom','front','back'}
local music='/audio/music.dfpwm'
local announcements='/audio/announcements/'
local function exists(path)return fs.exists(path) and not fs.isDir(path) and fs.getSize(path)>0 end
local function get(key)
 if settings then return settings.get(key) end
end
local function speakers(role,legacy)
 local list,seen={},{}
 local function add(name)
  if seen[name] then return end
  seen[name]=true
  local ok,s=pcall(function()
   if peripheral.getType and peripheral.getType(name)~='speaker' then return nil end
   return peripheral.wrap(name)
  end)
  if ok and s then list[#list+1]=s end
 end
 local configured=get('wecruise.speakers') or (role=='audio' and legacy)
 if type(configured)=='string' and configured~='' then
  for name in configured:gmatch('[^,]+') do add(name:match('^%s*(.-)%s*$')) end
  return list
 end
 for _,side in ipairs(sides) do
  if peripheral.getType then add(side) end
 end
 -- Preserve the dedicated Audio computer's existing remote-speaker
 -- fallback. Passenger never automatically claims a shared wired speaker.
 if #list==0 and role=='audio' and peripheral.find then
  local ok,s=pcall(peripheral.find,'speaker')
  if ok and s then list[1]=s end
 end
 return list
end
function S.new(role,legacy)
 return setmetatable({role=role,legacy=legacy,state=A.new(),active={}},S)
end
function S:stop()
 local active=self.active;self.active={}
 self.stopping=(self.stopping or 0)+1
 for _,s in ipairs(active) do
  if s.stop then pcall(s.stop) end
 end
 self.stopping=self.stopping-1
end
function S:sync(status)
 if A.sync(self.state,status) then self:stop() end
 os.queueEvent('wecruise_audio_update')
end
function S:run()
 while true do
  if (self.stopping or 0)>0 then sleep(.05) else
  local job=A.pop(self.state)
  if not job then os.pullEvent('wecruise_audio_update')
  elseif A.current(self.state,job) then
   local ok,why=pcall(function()
    local targets=speakers(self.role,self.legacy)
    local voice=announcements..job.name..'.dfpwm'
    if #targets==0 then
     if self.role=='audio' then print('No speaker; skipped '..job.name) end
     return
    end
    if not exists(voice) then print('Ljudfil saknas; hoppar över '..job.name);return end
    if not exists(music) then print('Bakgrundsmusiken saknas; hoppar över '..job.name);return end
    if job.startUtc and os.epoch('utc')>job.startUtc+350 then print('Audio skipped: stale '..job.name);return end
    self.active=targets
    print('Playing '..job.name..' #'..tostring(job.ordinal))
    local completed=P.play(#targets==1 and targets[1] or targets,music,voice,function()return not A.current(self.state,job) end,
     {startUtc=job.startUtc,endUtc=job.endUtc,music=job.music,voice=job.voice,
      volume=get('wecruise.audio_volume'),offset=get('wecruise.audio_offset_ms')})
    if not completed then self:stop() end
   end)
   if not ok then
    self:stop()
    if why=='Terminated' then error(why,0) end
    print('Audio error: '..tostring(why))
   end
  end
  end
 end
end
return S
