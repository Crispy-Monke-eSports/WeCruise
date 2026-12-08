-- Consume Core's ordered per-flight event ledger; repeated status packets are harmless.
local A={}
local allowed={before_departure=true,departure=true,before_arrival=true,descent=true,arrival=true}
local audioFor={['flight.planned']='before_departure',['flight.departed']='departure',['flight.approaching']='before_arrival',['flight.descending']='descent',['flight.arrived']='arrival'}
function A.new() return {initialized=false,id=nil,seen={},queue={},enabled=true,revision=nil,generation=0} end
function A.sync(a,st)
 if type(st)~='table' then return end
 local enabled=st.announcementsEnabled~=false and st.audioSilent~=true -- older Core compatibility
 local revision=st.audioRevision
 local boot=st.audioBoot
 if boot==a.boot and type(revision)=='number' and type(a.revision)=='number' and revision<a.revision then return false end
 local changed=(a.enabled~=enabled) or (a.revision~=nil and revision~=a.revision) or (a.boot~=nil and boot~=a.boot)
 if changed then a.generation=a.generation+1;a.queue={} end
 a.enabled=enabled;a.revision=revision;a.boot=boot
 local id=type(st.flightId)=='string' and st.flightId or nil
 if st.phase=='FAULT' and not st.departurePending then id=nil end
 if a.id~=id then a.id=id;a.seen={};a.queue={};a.generation=a.generation+1 end
 local first=not a.initialized;a.initialized=true
 if not id then return changed end
 if st.audioSkipFlightId==id and type(st.audioSkipEvents)=='table' then
  for _,name in ipairs(st.audioSkipEvents) do if allowed[name] then a.seen[name]=true end end
 end
 local ledger=type(st.announcements)=='table' and st.announcements or {}
 if type(st.domainEvents)=='table' then
  ledger={}
  for _,event in ipairs(st.domainEvents) do
   if type(event)=='table' and event.flightId==id and audioFor[event.type] and event.id==id..':'..event.type then ledger[#ledger+1]=audioFor[event.type] end
  end
 end
 for _,name in ipairs(ledger) do
  if allowed[name] and not a.seen[name] then
   a.seen[name]=true
   -- If the audio computer boots during an active flight, don't replay historical calls.
   -- A planned flight is the exception: its pre-departure call is still relevant.
   if enabled and (not first or (st.departurePending and name=='before_departure')) then
    a.queue[#a.queue+1]={id=id,name=name,generation=a.generation}
   end
  end
 end
 return changed
end
function A.pop(a) return table.remove(a.queue,1) end
function A.current(a,job) return job and a.enabled and job.id==a.id and job.generation==a.generation end
return A
