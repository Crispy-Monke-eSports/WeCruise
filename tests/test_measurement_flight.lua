package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local T=require('domination_test_flight')
local R=require('domination_radar')
local s={x=433,y=C.cruiseY,z=63,heading=0,time=0,speed=0,vxWorld=0,vyWorld=0,vzWorld=0,
 tilt=0,yawRate=0,pressure=.9}
local gas={ready=true,volume=10000}
local diag={collective=48,appliedMain=172,saturated=false}
local gaps={ready=true,up=200,down=100,fore=250,aft=250,port=250,starboard=250}
R.clearances=function()return gaps end
local function new()
 return {testFlight=T.newMeasurement(s),dest=T.base(),depart={x=s.x,y=s.y,z=s.z,heading=s.heading},
  reserveReady=true,phase='DEPART'}
end
local m=new()
local function step(dt)
 s.time=s.time+(dt or .5)
 s.physics={time=s.time,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}
 local g=T.step(m,s,gas,diag,s.time)
 assert(T.valid(m.testFlight),'invalid checkpoint: '..m.testFlight.stage)
 assert(not g or not (g.testStage or g.testActuation or g.testTurn or g.testBrakeMethod),
  'the new campaign must not bypass ordinary control')
 return g
end
local q=m.testFlight
step();assert(q.stage=='BAND')
local heights={C.cruiseY,C.cruiseY-20,C.cruiseY-20,C.cruiseY}
for i,y in ipairs(heights) do
 assert(q.stage=='BAND' and q.y==y and q.index==i)
 s.y=y
 for _=1,7 do step() end
 if i==1 then
  for j,case in ipairs({{170,false},{0,true},{170,true},{0,false}}) do
   assert(q.stage=='YAW_AB' and q.yawTrial==j)
   local turn
   for _=1,7 do turn=step() end
   assert(turn.heading==case[1] and turn.departureTurn==case[2] and turn.alignTurn)
   diag.headingGoal=case[1];diag.allocation={assistRPM=case[2] and 28 or nil}
   s.heading=case[1]
   for _=1,7 do step() end
   local r=q.yawResults[j]
   assert(r.seconds==.5 and r.assistAllocated==case[2] and r.headingError==0)
  end
  diag.headingGoal=nil;diag.allocation=nil
 end
 assert(q.stage=='TURN' and q.entry.down==100 and q.entry.mass==C.referenceMass)
 local turn=step();assert(turn.alignTurn and turn.departureTurn)
 s.heading=q.heading
 step();assert(q.stage=='ACCEL')
 assert(step().travel)
 local h=math.rad(s.heading)
 s.speed=5.75;s.vxWorld=s.speed*math.sin(h);s.vzWorld=s.speed*math.cos(h)
 for _=1,8 do step() end
 local before=q.steady.first
 step(2)
 assert(q.steady.first>before,'a telemetry gap must reset a steady window')
 for _=1,24 do
  s.x=s.x+s.vxWorld*.5;s.z=s.z+s.vzWorld*.5;step()
 end
 assert(q.stage=='BRAKE' and q.accelResult.cruiseQualified and q.accelResult.steady.samples==25)
 step();s.z=s.z+(i%2==1 and -12 or 12);s.speed=0;s.vxWorld=0;s.vzWorld=0
 step()
 local r=q.results[i]
 assert(q.stage=='SETTLE' and r.entry.y==y and r.turn.startHeading~=r.turn.targetHeading)
 assert(r.accel.steady.meanAppliedMainRPM==172 and r.distance==12 and r.predictedBrakeDistance>0)
 for _=1,7 do step() end
end
assert(q.stage=='NAV_PREP')
step();assert(q.stage=='NAV_CRAB')
assert(step().localTranslation)
-- An interrupted crab trial must not inherit its pre-restart target or timer.
local function reboot()
 m.savedTestElapsed=s.time-q.started
 s.time=0
 assert(T.resume(m,s) and q.stage=='REVALIDATE' and T.valid(q))
 local g=step()
 assert(not g.localTranslation and not g.alignTurn)
 for _=1,6 do step() end
 assert(q.stage=='NAV_PREP')
end
local crabTarget=q.nav.x
s.x=s.x+1;reboot();step()
assert(q.stage=='NAV_CRAB' and q.nav.x==crabTarget+1 and q.nav.started==s.time)
s.x,s.z=q.nav.x,q.nav.z;step();assert(q.stage=='NAV_TURN')
local J=require('domination_test_journal')
local journal=J.new()
m.flightId='nav-restart'
local beforeRestart={sessionId='before-restart',gitCommit=string.rep('a',40)}
local afterRestart={sessionId='after-restart',gitCommit=string.rep('b',40)}
journal:capture(m,s,beforeRestart)
local crab=q.navResults[1]
s.heading=math.deg(math.atan2(q.nav.x-s.x,q.nav.z-s.z))%360;step()
assert(q.stage=='NAV_FORWARD')
-- Move partly toward the old target. Restart the full second measurement from
-- here, and keep the original comparison axis even though the ship has turned.
local oldX,oldZ=q.nav.x,q.nav.z
s.x,s.z=(s.x+oldX)/2,(s.z+oldZ)/2
local restartX,restartZ=s.x,s.z
local heading=math.rad(q.nav.heading)
reboot()
reboot() -- reboot again before leaving the saved preparation state
journal=J.new();journal:prime(m)
step()
assert(q.stage=='NAV_TURN' and #q.navResults==1 and q.navResults[1]==crab)
assert(q.nav.started==s.time and math.abs(q.nav.x-(restartX-6*math.cos(heading)))<1e-8
 and math.abs(q.nav.z-(restartZ+6*math.sin(heading)))<1e-8)
s.heading=math.deg(math.atan2(q.nav.x-s.x,q.nav.z-s.z))%360;step()
assert(q.stage=='NAV_FORWARD')
s.x,s.z=q.nav.x,q.nav.z;step();assert(q.stage=='UP')
journal:capture(m,s,afterRestart)
local navRows={}
for _,row in ipairs(journal.pending) do if row.stream=='navResults' then navRows[#navRows+1]=row end end
assert(#navRows==2 and q.navResults[1]==crab)
local first,second=navRows[1],navRows[2]
assert(first.id~=second.id and first.index==1 and second.index==2)
assert(first.trial=='CRAB' and second.trial=='TURN_THEN_FORWARD'
 and first.result.restarted and second.result.restarted
 and first.gitCommit==beforeRestart.gitCommit and second.gitCommit==afterRestart.gitCommit)
s.y=q.y;step();assert(q.stage=='DOWN')
s.y=q.y;step();assert(q.stage=='RETURN' and q.reason=='COMPLETE')
assert(#q.navResults==2 and #q.verticalResults==2 and #q.results==4 and not q.trial)

-- A descent to a lower test band is not authorized by target height alone.
m=new();q=m.testFlight;s.y=C.cruiseY
step();q.index=1;q.y=C.cruiseY-20;gaps.down=64
local stopped=step()
assert(q.stage=='ABORT' and q.reason=='BAND_CLEARANCE' and stopped.emergencyBrake and stopped.descentLimit==0)
assert(q.results[1].interrupted)
step();assert(q.stage=='RETURN','interrupted measurement may return through ordinary navigation')

-- An obsolete destructive checkpoint stays readable, but does not resume a pulse.
local legacy=T.new(s,true);legacy.version=3;legacy.stage='ROLL_PORT'
assert(T.valid(legacy))
m={testFlight=legacy}
assert(not T.resume(m,s) and legacy.stage=='ABORT' and legacy.reason=='TEST_VERSION_CHANGED')
print('PASS: protected ABBA measurements, qualification, return, clearance and legacy checkpoint fence')

-- Reproduce the recorded short loss of a braking prediction during yaw.
-- It invalidates the attempt, not the mission or its clearance.
local FM=require('domination_flight_manager');local M=require('domination_mission')
local V=require('domination_vertical');local H=dofile('tests/fixtures/fixed_flight.lua')
local pose=H.pose({x=433.11,z=64.065,y=C.cruiseY+.09,heading=168.5,time=500,speed=0,vyWorld=0,yawRate=.39,tilt=.22,poseValid=true,hasPoseInterval=true})
H.scan(pose,70);gaps={ready=true,up=200,down=96,fore=237,aft=240,port=233,starboard=233}
local manager=FM.new();pose.yawRate=0;assert(manager:startTest(pose,'yaw-gap'));pose.yawRate=.39
local mission=manager:snapshot();mission.phase='REALIGN';mission.testFlight=T.newMeasurement(pose);local yaw=mission.testFlight
yaw.stage='YAW_AB';yaw.yawTrial=1;yaw.yawOrigin=0;yaw.yawResults={};yaw.yawProbe={started=420,target=170,entry={x=433,z=63,y=C.cruiseY},peakYaw=3,peakTilt=.3,overshoot=0,maxDrift=1,assistRPM=0};yaw.started=400;yaw.stageSince=420;yaw.heading=170;manager.store:publish(mission)
local original=M.step
M.step=function(m,s,gas,diag,now)return T.step(m,s,gas,diag,now) end
pose.brakeUnavailable=true
local oldGoal={x=pose.x,y=pose.y,z=pose.z,heading=170,measurementStage='YAW_AB',alignTurn=true,brakeOnly=true}
local guarded=V.protect(pose,oldGoal)
assert(guarded.noTranslate and not guarded.emergencyBrake,'fast guard must not turn a prediction gap into emergency braking')
local function tick(dt)
 pose.time=pose.time+dt;H.refresh(pose)
 return manager:step(pose,{ready=true,time=pose.time},{collective=48,saturated=false},pose.time)
end
local g,interrupted=tick(.1);local q=manager:view().testFlight
assert(not interrupted and not manager.faultLatched and manager:contract().movementAuthorized)
assert(g.noTranslate and not g.emergencyBrake and q.stage=='REVALIDATE' and q.resumeStage=='YAW_AB' and q.yawTrial==1 and not q.yawProbe and #q.yawResults==0 and q.telemetryRetries==1)
for i=1,7 do g=tick(.1);assert(not g.emergencyBrake and not manager.faultLatched) end
-- Even a long prediction outage must not age into an emergency.
g=tick(3700);assert(not g.emergencyBrake and not manager.faultLatched and manager:view().testFlight.telemetryRetries==1)
pose.brakeUnavailable=nil;pose.yawRate=0;pose.tilt=0
for i=1,8 do g=tick(.5) end
q=manager:view().testFlight
assert(q.stage=='YAW_AB' and q.yawTrial==1 and #q.yawResults==0 and manager:contract().movementAuthorized and not manager.faultLatched)
M.step=original
print('PASS: measurement telemetry gap retries automatically, no emergency or renewed clearance')
