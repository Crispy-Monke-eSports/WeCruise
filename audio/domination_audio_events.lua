-- Consume Core's ordered per-flight announcements. Flight ID and ordinal
-- identify each occurrence even if a future sound key appears more than once.
local A={}
function A.new()
 return {initialized=false,next=1,queue={},enabled=true,generation=0}
end
function A.sync(a,st)
 if type(st)~='table' then return end
 local enabled=st.announcementsEnabled~=false and st.audioSilent~=true
 local revision,session=st.audioRevision,st.coreSession
 if session==a.session and type(revision)=='number' and type(a.revision)=='number' and revision<a.revision then return false end
 local id=type(st.flightId)=='string' and st.flightId or nil
 if st.phase=='FAULT' and not st.departurePending then id=nil end
 local newFlight=id~=a.id
 local scheduled=type(st.announcementSchedule)=='table'
 local changed=(a.scheduled~=nil and a.scheduled~=scheduled) or a.enabled~=enabled or (a.revision~=nil and revision~=a.revision)
  or (a.session~=nil and session~=a.session) or (a.id~=nil and newFlight)
 if changed or newFlight then a.generation=a.generation+1;a.queue={} end
 if newFlight then a.next=1 end
 local first=not a.initialized
 a.initialized=true;a.enabled=enabled;a.revision=revision;a.session=session;a.id=id;a.scheduled=scheduled
 if not id then return changed end
 local ledger=type(st.announcements)=='table' and st.announcements or {}
 local count=math.min(#ledger,128)
 if st.audioSkipFlightId==id then
  local skip=st.audioSkipThrough
  if type(skip)=='number' and skip>=0 and skip<=count and skip%1==0 then a.next=math.max(a.next,skip+1) end
 end
 for i=a.next,count do
  local name=ledger[i]
  local entry=scheduled and st.announcementSchedule[i]
  local valid=type(entry)=='table' and entry.name==name
   and type(entry.startUtc)=='number' and type(entry.endUtc)=='number'
   and entry.startUtc%1==0 and entry.endUtc%1==0
   and entry.endUtc>entry.startUtc and entry.endUtc-entry.startUtc<=3600000
   and type(st.statusUtc)=='number' and entry.startUtc>=st.statusUtc-100
  if enabled and type(name)=='string' and #name<=64 and name:match('^[a-z][a-z0-9_%-]*
 end
 a.next=math.max(a.next,count+1)
 return changed
end
function A.pop(a) return table.remove(a.queue,1) end
function A.current(a,job) return job and a.enabled and job.id==a.id and job.generation==a.generation end
return A
)
   and ((scheduled and valid) or (not scheduled and (not first or (st.departurePending and name=='before_departure')))) then
   a.queue[#a.queue+1]={id=id,name=name,ordinal=i,generation=a.generation,
    startUtc=valid and entry.startUtc or nil,endUtc=valid and entry.endUtc or nil,
    music=valid and entry.music or nil,voice=valid and entry.voice or nil}
  end
 end
 a.next=math.max(a.next,count+1)
 return changed
end
function A.pop(a) return table.remove(a.queue,1) end
function A.current(a,job) return job and a.enabled and job.id==a.id and job.generation==a.generation end
return A
