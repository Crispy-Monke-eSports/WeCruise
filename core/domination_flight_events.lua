-- Ordered announcement names are both durable milestones and sound keys.
-- Ordinal within a flight identifies each playback occurrence.
local A=require('domination_math');local C=require('domination_config');local E={maxAnnouncements=128}
function E.validName(name)
 return type(name)=='string' and #name<=64 and name:match('^[a-z][a-z0-9_%-]*$')~=nil
end
function E.emit(m,name,repeatable)
 assert(E.validName(name),'Invalid announcement name')
 if not m.flightId then return end
 m.announcements=m.announcements or {}
 if not repeatable then
  for _,prior in ipairs(m.announcements) do if prior==name then return end end
 end
 if #m.announcements<E.maxAnnouncements then m.announcements[#m.announcements+1]=name end
end
function E.advance(m,s)
 if m.dest and m.flightId and not m.returning and not m.savedArrived then
  -- Announce departure only once the authorized departure procedure can run.
  if m.phase~='DEPART' or not C.requireRadarDeparture or (s.radar and s.radar.ready) then E.emit(m,'departure') end
  -- Arrival at the test area is only an intermediate stop; announce final
  -- approach/descent on return (or ordinary arrival after an aborted test).
  if m.testFlight and m.testFlight.stage=='TRANSIT' then return end
  local remaining=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if not m.avoid and not m.avoidBlocked and m.distanceTotal>2000 and remaining<=1000 and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN') then E.emit(m,'before_arrival') end
  if m.phase=='DESCEND' or m.approachTransitY then E.emit(m,'descent') end
  if m.phase=='ARRIVED' then E.emit(m,'arrival') end
 end
end
function E.audioLedger(m)
 local events={};for _,name in ipairs(m.announcements or {}) do
  -- A schema-2 reserve still expects the original planning milestone in
  -- a direct flight's checkpoint. It never becomes a playback occurrence.
  if m.departureMode~='direct' or name~='before_departure' then events[#events+1]=name end
 end
 return events
end
-- Runtime-only schedule; durable flight milestones are not modified.
local function asset(a)
 return type(a)=='table' and type(a.bytes)=='number' and a.bytes>0
  and a.bytes<=6000000 and a.bytes%1==0 and type(a.checksum)=='string'
  and #a.checksum<=32 and a.checksum:match('^%d+:%d+$')~=nil
end
-- Metadata only, derived from the supplied local DFPWM assets.
-- Never bundle or download the actual music or speech in WeCruise.
function E.defaultAudioManifest()
 return {version=1,music={bytes=716000,checksum='15409:23712'},voices={
  arrival={bytes=301172,checksum='2564:48894'},
  before_arrival={bytes=218102,checksum='20772:16240'},
  before_departure={bytes=280483,checksum='4256:21713'},
  departure={bytes=205093,checksum='49787:43612'},
  descent={bytes=240202,checksum='62408:40614'}
 }}
end
function E.loadAudioManifest()
 local ok,m=pcall(function()
  if not fs.exists('/audio/manifest.txt') or fs.getSize('/audio/manifest.txt')>65536 then return end
  local h=assert(fs.open('/audio/manifest.txt','r'))
  local raw=h.readAll();h.close()
  return textutils.unserialize(raw)
 end)
 if ok and type(m)=='table' and m.version==1 and asset(m.music) and type(m.voices)=='table' then return m end
 return E.defaultAudioManifest()
end
function E.newAudioSchedule(manifest,slot)
 slot=type(slot)=='number' and slot==slot and slot>=30000 and slot<=300000 and math.floor(slot) or 60000
 return {manifest=manifest,slot=slot,cursor=0,entries={},tail=0}
end
function E.audioSchedule(s,st)
 local now=st.statusUtc
 local id=type(st.flightId)=='string' and st.flightId or nil
 if st.phase=='FAULT' and not st.departurePending then id=nil end
 local enabled=st.announcementsEnabled~=false and st.audioSilent~=true
 if not id then
  s.entries={};s.tail=0
  if st.audioSilent then s.unknownSilent=true end
  return {}
 end
 local ledger=type(st.announcements)=='table' and st.announcements or {}
 local count=math.min(#ledger,E.maxAnnouncements)
 if id~=s.id then
  s.id=id;s.cursor=0;s.entries={};s.tail=0;s.unknownSilent=false
 end
 if s.revision~=st.audioRevision or not enabled or s.enabled==false then
  s.entries={};s.tail=0
 end
 s.revision=st.audioRevision;s.enabled=enabled
 if st.audioSkipFlightId==id and type(st.audioSkipThrough)=='number' then
  s.cursor=math.max(s.cursor,math.min(count,st.audioSkipThrough))
 end
 if s.unknownSilent or not enabled then s.cursor=math.max(s.cursor,count);s.unknownSilent=false end
 if enabled then
  for i=s.cursor+1,count do
   local name=ledger[i]
   if E.validName(name) then
    local start=math.max(now+5000,s.tail)
    local manifest=s.manifest
    local voice=manifest and manifest.voices[name]
    local known=manifest and asset(manifest.music) and asset(voice)
    local duration=known and (25500+math.ceil(voice.bytes/6)) or s.slot
    local entry={name=name,startUtc=start,endUtc=start+duration}
    if known then entry.music=manifest.music;entry.voice=voice end
    s.entries[i]=entry;s.tail=entry.endUtc+2000
   end
  end
 end
 s.cursor=math.max(s.cursor,count)
 local out={}
 for i,entry in pairs(s.entries) do
  if entry.endUtc<=now then s.entries[i]=nil else out[i]=entry end
 end
 return out
end
return E
