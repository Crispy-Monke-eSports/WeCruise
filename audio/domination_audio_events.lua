-- Consume Core's ordered per-flight event ledger; repeated status packets are harmless.
local A={}
local allowed={before_departure=true,departure=true,before_arrival=true,descent=true,arrival=true}
function A.new() return {initialized=false,id=nil,seen={},queue={}} end
function A.sync(a,st)
 if type(st)~='table' or type(st.announcements)~='table' then return end
 local id=type(st.flightId)=='string' and st.flightId or nil
 if st.phase=='FAULT' and not st.departurePending then id=nil end
 if a.id~=id then a.id=id;a.seen={};a.queue={} end
 local first=not a.initialized;a.initialized=true
 if not id then return end
 for _,name in ipairs(st.announcements) do
  if allowed[name] and not a.seen[name] then
   a.seen[name]=true
   -- If the audio computer boots during an active flight, don't replay historical calls.
   -- A planned flight is the exception: its pre-departure call is still relevant.
   if not first or (st.departurePending and name=='before_departure') then
    a.queue[#a.queue+1]={id=id,name=name}
   end
  end
 end
end
function A.pop(a) return table.remove(a.queue,1) end
function A.current(a,job) return job and job.id==a.id end
return A
