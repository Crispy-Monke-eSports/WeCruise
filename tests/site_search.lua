package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local M=require('domination_mission');local F=require('domination_flight_manager')
local R=require('domination_radar');local E=require('domination_environment');local V=require('domination_vertical')
local Q=require('domination_site_search');local X=require('domination_blackbox')
local utc=1000;os.epoch=function()return utc*1000 end
local s={x=0,y=120,z=0,time=1,tilt=0,heading=0,yawRate=0,speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pitchRate=0,rollRate=0,pressure=1,q={w=1,x=0,y=0,z=0},pivot={20481039.5,119,20485128.5},unitScale=true,physics={mass=C.referenceMass,time=1,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}}
local ground=82
local function tick(blocked,missing)
 s.time=s.time+1;utc=utc+1;s.physics.time=s.time
 local rows={}
 for n,p in pairs(R.layout) do
  local down=n:match('^down');local gap=s.y-18-ground-(blocked and n=='down_2' and 16 or 0)
  rows[n]={raw=down and gap+p[2]-.01 or 256,kind=down and 'terrain' or 'NO RETURN',range=256}
 end
 if missing then rows[missing]=nil end
 s.radar=E.project(s,rows)
end
tick(true)
local f=F.new();assert(f:plan({x=0,z=0,clearance=1,heading=0},s,'search'));assert(f:clearance({planId='search',planRevision=1},s))
local m=f:snapshot();m.phase='WAIT_CAPTAIN_DECISION';m.arrivalDecisionSerial=1;m.arrivalDecisionId='search:1';m.recordingStarted=true
f=F.new(m);assert(f:resume(s));m=f:snapshot();m.phase='WAIT_CAPTAIN_DECISION';m.arrivalDecisionId='search:1';f.store:publish(m)
assert(not f:authorizeSearch({planId='search',planRevision=2,arrivalDecisionId='search:1'},utc))
assert(f:authorizeSearch({planId='search',planRevision=1,arrivalDecisionId='search:1'},utc))
assert(not f:authorizeSearch({planId='search',planRevision=1,arrivalDecisionId='search:1'},utc))
local function step(blocked,missing)tick(blocked,missing);return f:step(s,{ready=true},{collective=48,saturated=false},s.time)end
local before=f.generation;step(false);m=f:view();assert(m.siteSearch.index==1 and m.dest.z==12 and m.originalTarget.z==0 and f.generation>before)
local checkpoint=X.snapshot(m,true,false,nil,s.time);local disk=dofile('tests/mock_blackbox_fs.lua')
assert(X.save(checkpoint));local _,restored=X.load();assert(restored.siteSearch.deadline==m.siteSearch.deadline)
f=F.new(restored);assert(f:resume(s));assert(f:view().siteSearch.index==1)
step(false);local g=step(false);assert(g.searchMovement and g.speedLimit<=C.searchSpeed and not g.radarHold)
local unsafe=V.protect(s,g);assert(not unsafe.radarHold)
local wrong=Q.candidate(m.siteSearch,1);wrong.x=100
local bad={};for k,v in pairs(g) do bad[k]=v end;bad.x=wrong.x
assert(V.protect(s,bad).radarHold,'fast guard rejects out-of-budget target')
bad.x=g.x;bad.searchValidUntil=s.time;assert(V.protect(s,bad).radarHold,'fast guard rejects expired search intent')
local hold=f:step(s,{ready=false},{collective=48,saturated=false},s.time);assert(hold.brakeOnly and not hold.searchMovement,'lift reserve gates search translation')
s.radar.readings.aft_0=nil;s.radar.groups.aft.ready=false;unsafe=V.protect(s,g);assert(unsafe.radarHold and not unsafe.reverseAuthorized)
s.z=12;step(true);step(true);assert(f:view().siteSearch.stage=='NEXT','blocked candidate rejected')
step(false);m=f:view();assert(m.siteSearch.index==2 and m.dest.x==12 and m.dest.z==0 and m.originalTarget.z==0)
step(false);step(false);s.x=12;s.z=0;step(false);step(false)
assert(f:view().siteSearch.stage=='SELECTED' and f:view().phase=='ALIGN' and not f:view().arrivalDecisionId)
for j=1,6 do step(false) end
assert(f:view().phase=='DESCEND','one approval leads to descent')
s.y=f:view().arrivalY
for j=1,12 do step(false) end
assert(f:view().phase=='ARRIVED' and f:view().siteSearch.stage=='COMPLETE','automatic arrival without second confirmation')
assert(f:view().originalTarget.x==0 and f:view().dest.x==12)
local final=f:snapshot()
local held=F.new(final);assert(held:resume(s))
assert(held:view().siteSearch.stage=='COMPLETE','completed search restores same site')
f:hold(s,'hold',true);assert(not f:view().siteSearch and not f:contract().movementAuthorized)
-- Simulate an interrupted selected approach and an expired search. Neither
-- missing observations nor expiration alone should create a captain dialog.
m=restored;m.siteSearch.stage='MOVE';m.phase='SEARCH_SITE';m.siteSearch.y=120
local expired=F.new(m);assert(expired:resume(s));utc=m.siteSearch.deadline+1
tick(false,'down_3');g=expired:step(s,{ready=true},{collective=48,saturated=false},s.time)
assert(expired.faultLatched and expired:view().phase=='FAULT' and expired:view().suspended.siteSearch.stage=='EXHAUSTED' and g.brakeOnly and g.descentLimit==0 and not expired:view().arrivalDecisionId)
tick(false,'down_3');g=expired:step(s,{ready=true},{collective=48,saturated=false},s.time)
assert(not expired:view().arrivalDecisionId and not g and not expired:contract().movementAuthorized,'terminal search failure remains latched until acknowledgement')
print('PASS: bounded site search, checkpoint, stale approval, candidate rejection, sensor loss and autonomous arrival')
