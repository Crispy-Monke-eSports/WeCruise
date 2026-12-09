-- Semantic flight milestones; the durable legacy ledger is kept readable
-- across checkpoint versions. No speaker, modem or flight authority here.
local A=require('domination_math');local C=require('domination_config');local E={}
local names={['flight.planned']='before_departure',['flight.departed']='departure',['flight.approaching']='before_arrival',['flight.descending']='descent',['flight.arrived']='arrival'}
local types={};for kind,name in pairs(names) do types[name]=kind end
function E.emit(m,kind)
 local event=assert(names[kind],'Unknown flight milestone')
 if not m.flightId then return end
 m.announcements=m.announcements or {}
 for _,name in ipairs(m.announcements) do if name==event then return end end
 m.announcements[#m.announcements+1]=event
end
function E.advance(m,s)
 if m.dest and m.flightId and not m.returning and not m.savedArrived then
  -- Announce departure only once the authorized departure procedure can run.
  if m.phase~='DEPART' or not C.requireRadarDeparture or (s.radar and s.radar.ready) then E.emit(m,'flight.departed') end
  local remaining=A.norm(m.dest.x-s.x,m.dest.z-s.z)
  if not m.avoid and not m.avoidBlocked and m.distanceTotal>2000 and remaining<=1000 and (m.phase=='CRUISE' or m.phase=='ALT_HOLD' or m.phase=='REALIGN' or m.phase=='ALIGN') then E.emit(m,'flight.approaching') end
  if m.phase=='DESCEND' then E.emit(m,'flight.descending') end
  if m.phase=='ARRIVED' then E.emit(m,'flight.arrived') end
 end
end
function E.audioLedger(m)
 local events={};for _,name in ipairs(m.announcements or {}) do
  -- Preserve the durable planned milestone, but omit it from the audio view
  -- for a plan that was cleared immediately.
  if m.departureMode~='direct' or name~='before_departure' then events[#events+1]=name end
 end
 return events
end
function E.domainLedger(id,ledger)
 local events={}
 if type(id)~='string' then return events end
 for i,name in ipairs(ledger or {}) do
  local kind=types[name];if kind then events[#events+1]={id=id..':'..kind,flightId=id,type=kind,ordinal=i} end
 end
 return events
end
return E
