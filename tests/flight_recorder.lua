-- texlua tests/flight_recorder.lua
package.path="core/?.lua;"..package.path
local F=require("domination_flight_recorder")
local files,dirs={},{}
local time=0;os.clock=function()return time end;os.epoch=function()return 100000+math.floor(time*1000)end
local quota=220000
local function used()local n=0;for _,v in pairs(files)do n=n+#v end;return n end
local function ser(v)
 if type(v)=="table" then local s={"{"};for k,x in pairs(v)do s[#s+1]="["..ser(k).."]="..ser(x).."," end;s[#s+1]="}";return table.concat(s)
 elseif type(v)=="string" then return string.format("%q",v)
 else return tostring(v) end
end
-- Serializer double for lifecycle/byte tests, not a JSON conformance test.
textutils={serializeJSON=ser,unserializeJSON=function(s)return assert(load("return "..s,"fixture","t",{}))()end}
local fail=false
fs={
 makeDir=function(p)dirs[p]=true end,
 exists=function(p)return files[p]~=nil or dirs[p]~=nil end,
 getSize=function(p)return #(files[p] or "")end,
 getFreeSpace=function()return quota-used()end,
 delete=function(p)files[p]=nil end,
 open=function(p,mode)
  if mode=="r" then return {readAll=function()return files[p]end,close=function()end} end
  if fail then return nil end
  if mode=="w" then files[p]="" else files[p]=files[p] or "" end
  return {write=function(s)assert(used()+#s<=quota,"disk full");files[p]=files[p]..s end,close=function()end}
 end
}
F.maxBytes=180000;F.reserveBytes=16384
local n=0;local function check(v,msg)assert(v,msg);n=n+1 end
local root=F.path.."/";files["/data/blackbox.txt"]="checkpoint";files["/audio/music.dfpwm"]="music"
local f=F.new()
F.begin(f,"flight-a",{plan={x=10,z=20},commit="abc"})
F.event(f,"captain_command",{command="depart"})
F.flush(f)
check(files[root.."flight.json"]:find("flight%-a"),"header from planning")
check(files[root.."events.jsonl"]:find("captain_command"),"command captured")
local pose={x=1,y=2,z=3,radar={time=1},physics={time=2},q={w=1}}
local p=F.pose(pose);check(not p.radar and not p.physics and p.radarTime==1 and p.physicsTime==2,"fast stream avoids duplicate scan")
F.sample(f,"control",{pose=p,motors={M1=-50}});p.x=999;F.flush(f)
check(files[root.."control.jsonl"]:find("M1") and not files[root.."control.jsonl"]:find("999"),"immutable queued snapshot")
local before=files[root.."events.jsonl"]
time=2;local restarted=F.new();F.resume(restarted,"flight-a",{checkpoint=true},false);F.flush(restarted)
check(files[root.."events.jsonl"]:sub(1,#before)==before and files[root.."events.jsonl"]:find("core_restart"),"restart appends same flight")
check(restarted.used==used()-#"checkpoint"-#"music","physical byte accounting")
for i=1,8000 do
 time=time+.1
 for _,stream in ipairs({"control","radar","systems","timeline"})do F.sample(restarted,stream,{payload=string.rep("x",700),i=i})end
 if i%10==0 then F.event(restarted,"state",{i=i})end
 F.flush(restarted)
 check(restarted.used<=F.maxBytes and used()<=quota-F.reserveBytes,"hard cap and reserved disk")
end
F.arrival(restarted,true,{altitude=80});time=time+10
F.arrival(restarted,false,{reason="drift"});time=time+31;F.flush(restarted)
check(restarted.active and not files[root.."final.jsonl"],"revoked arrival does not finalize")
F.arrival(restarted,true,{altitude=80});time=time+31;F.flush(restarted)
check(not restarted.active and files[root.."final.jsonl"] and files[root.."final.jsonl"]:find("arrival"),"final outcome retained")
local previous=files[root.."events.jsonl"];local parked=F.new();F.resume(parked,"flight-a",{},true);F.flush(parked)
check(not parked.active and files[root.."events.jsonl"]==previous,"completed parked restart preserves recording")
F.begin(parked,"flight-b",{plan={x=4,z=5}});F.flush(parked)
check(not files[root.."final.jsonl"] and not files[root.."control.jsonl"] and files[root.."flight.json"]:find("flight%-b"),"new plan replaces previous recording")
check(files["/data/blackbox.txt"]=="checkpoint" and files["/audio/music.dfpwm"]=="music","other persistent data unaffected")
time=time+1;F.event(parked,"fault",{reason="test"});fail=true
check(not F.guard(parked,F.flush) and parked.state=="ERROR" and not parked.active,"write failure isolated")
fail=false;F.begin(parked,"flight-c",{});F.flush(parked);F.complete(parked,"cancelled",{},0);F.flush(parked)
check(not parked.active and files[root.."final.jsonl"]:find("cancelled"),"new plan after recorder failure")
print("PASS: "..n.." recorder assertions")
