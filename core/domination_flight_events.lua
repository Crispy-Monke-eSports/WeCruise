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
  local remaining=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if not m.avoid and not m.avoidBlocked and m.distanceTotal>2000 and remaining<=1000 and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN') then E.emit(m,'before_arrival') end
  if m.phase=='DESCEND' then E.emit(m,'descent') end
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
return E
