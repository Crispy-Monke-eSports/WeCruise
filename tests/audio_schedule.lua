-- Pure scheduler + actual client ledger, independent of hardware.
package.path='core/?.lua;src/shared/?.lua;'..package.path
local E=require('domination_flight_events')
local A=require('domination_audio_events')
local manifest={version=1,music={bytes=6000,checksum='1:2'},voices={departure={bytes=60000,checksum='3:4'}}}
local s=E.newAudioSchedule(manifest)
local st={statusUtc=10000,flightId='flight',coreSession='s',audioRevision=0,announcementsEnabled=true,announcements={'departure','descent'}}
local function publish(now)
 st.statusUtc=now;st.announcementSchedule=E.audioSchedule(s,st);return st.announcementSchedule
end
local q=publish(10000)
assert(q[1].startUtc==15000 and q[1].endUtc==50500)
assert(q[2].startUtc==52500 and q[2].endUtc==112500)
assert(q[1].voice.checksum=='3:4')
local a,b=A.new(),A.new()
A.sync(a,st);A.sync(b,st)
assert(A.pop(a).startUtc==A.pop(b).startUtc)
assert(A.pop(a).startUtc==52500 and A.pop(b).startUtc==52500)
publish(10500);A.sync(a,st);assert(not A.pop(a))
assert(st.announcementSchedule[1].startUtc==15000)
publish(16500);local c=A.new();A.sync(c,st)
assert(A.pop(c).ordinal==2 and not A.pop(c))
st.announcementsEnabled=false;st.audioRevision=1;st.announcements[3]='arrival'
assert(next(publish(17500))==nil);assert(A.sync(a,st))
st.announcementsEnabled=true;st.audioRevision=2
assert(next(publish(18000))==nil)
st.announcements[4]='departure'
assert(publish(18500)[4].startUtc==23500)
st.audioSilent=true;assert(next(publish(19000))==nil)
st.audioSilent=false;assert(next(publish(19500))==nil)
st.flightId='next';st.announcements={'departure','arrival'}
st.audioSkipFlightId='next';st.audioSkipThrough=1
q=publish(20000);assert(q[1]==nil and q[2].startUtc==25000)
publish(98500);assert(next(st.announcementSchedule)==nil)
-- Bundled metadata covers the actual standard assets without requiring a local manifest.
local defaults=E.defaultAudioManifest()
assert(defaults.music.bytes==716000 and defaults.music.checksum=='15409:23712')
local fallback=E.loadAudioManifest()
assert(fallback.voices.arrival.bytes==301172)
local expected={arrival=75696,before_arrival=61851,before_departure=72248,departure=59683,descent=65534}
for name,duration in pairs(expected) do
 local sched=E.newAudioSchedule(defaults)
 local status={statusUtc=10000,flightId='test',audioRevision=0,announcements={name}}
 local entry=E.audioSchedule(sched,status)[1]
 assert(entry.endUtc-entry.startUtc==duration,name..' duration')
 assert(entry.voice.checksum==defaults.voices[name].checksum)
end
print('PASS: synchronized audio schedule, manifest duration, duplicate, late, mute and recovery')
