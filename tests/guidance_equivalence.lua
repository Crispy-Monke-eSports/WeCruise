-- Exact goal and mission draft comparison against the real previous source.
if not arg[1] then print('SKIP: guidance equivalence requires historical source');return end
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');
local R=require('domination_radar');local State=require('domination_state')
local Old=dofile('tests/fixtures/isolated_model.lua')(arg[1],'domination_mission');local New=require('domination_mission')
local function compare(a,b,path)
 assert(type(a)==type(b),path..' type')
 if type(a)=='table' then
  for k,v in pairs(a)do compare(v,b[k],path..'.'..k)end
  for k in pairs(b)do assert(a[k]~=nil,path..' extra '..k)end
 else assert(a==b,path..' differs '..tostring(a)..' / '..tostring(b))end
end
local s={x=0,y=120,z=0,time=1,dt=.1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=.65,q={w=1,x=0,y=0,z=0},pivot={20481039.5,118.854527,20485128.5},unitScale=true}
local function scan(ground,blocked,missing)
 local rows={}
 for n,p in pairs(R.layout)do
  local down=n:match('^down');local gap=s.y-(s.pivot[2]-C.radarOrigin[2])-ground
  rows[n]={raw=down and gap+p[2]-.01-(blocked and n=='down_2' and 8 or 0) or 256,range=256,kind=down and 'terrain' or 'NO RETURN'}
 end
 if missing then rows[missing]=nil end
 s.radar=R.project(s,rows)
 s.physics={time=s.time,mass=13527.625,inertia={{1,0,0},{0,7451125.96,0},{0,0,1}}}
end
local count=0
-- Arrival and local translation deliberately changed after real-flight review.
-- Keep strict equivalence for unaffected normal-flight/hold states; arrival
-- behavior is covered by fixed_radar and real_flight_replay.
for _,phase in ipairs({'HOLD','FAULT'}) do
 for _,ground in ipairs({53,82})do
  s.x,s.z,s.y,s.time=0,0,120,1;scan(ground)
  local dest={x=0,z=phase=='DEPART' and 4 or 120,heading=0,clearance=1}
  local old,new=Old.new(),New.new()
  assert(Old.plan(old,dest,s,'f'));assert(New.plan(new,dest,s,'f'))
  assert(Old.clearance(old,'f',s));assert(New.clearance(new,'f',s))
  old.phase=phase;new.phase=phase
  if phase=='HOLD' or phase=='FAULT' then Old.hold(old,s);New.hold(new,s);old.phase=phase;new.phase=phase end
  if phase=='ARRIVED' then old.arrivedAt=1;new.arrivedAt=1;old.arrivalAligned=true;new.arrivalAligned=true end
  if phase=='DESCEND' then old.arrivalAligned=true;new.arrivalAligned=true end
  for i=1,((phase=='HOLD' or phase=='FAULT') and 100 or 20) do
   s.time=s.time+.2
   s.z=dest.z+(i<25 and -60 or i<50 and -.4 or i<75 and .36 or .08)
   s.y=i<25 and 185 or i<50 and 120 or math.max(63,ground)+1+s.pivot[2]-C.radarOrigin[2]
   s.speed=i<25 and 3 or .02;s.vzWorld=s.speed;s.vyWorld=i<50 and -.1 or 0
   scan(ground,i>=50 and i<60,i>=65 and i<70 and 'aft_0' or nil)
   local gas={ready=true,time=s.time};local diag={collective=48,saturated=false}
   local a=Old.step(old,State.copy(s),gas,diag,s.time);local b=New.step(new,State.copy(s),gas,diag,s.time)
   -- A recalibrated stopping envelope legitimately changes protected
   -- radar speed limits even in HOLD. The durable authority and hold
   -- target must remain exactly the same.
   compare(old.hold,new.hold,phase..' hold '..i)
   assert(old.phase==new.phase and not old.dest and not new.dest and not old.flightId and not new.flightId)
   assert(not b.travel and not b.fullCruise and not b.testActuation)
   if phase=='FAULT' then assert(b.noTranslate or b.brakeOnly,'fault inhibits translation') end
   assert(Old.status(old,s).phase==New.status(new,s).phase);count=count+1
  end
  Old.resume(old,s);New.resume(new,s);compare(old.hold,new.hold,phase..' resume hold');assert(not new.dest and not new.flightId)
 end
end
print('PASS: '..count..' HOLD/FAULT authority and hold-pose comparisons')
