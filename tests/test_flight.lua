package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local R=require('domination_radar');local T=require('domination_test_flight');local F=require('domination_flight_manager');local X=require('domination_blackbox')
local s={x=433,z=63,y=C.cruiseY,time=1,dt=.1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,speed=0,vxWorld=0,vyWorld=0,vzWorld=0,pressure=1,q={w=1,x=0,y=0,z=0},pivot={20481039.5,118.854527,20485128.5},unitScale=true}
local function scan()
 local rows={};for n,p in pairs(R.layout)do local down=n:match('^down');rows[n]={raw=down and 100+p[2]-.01 or 256,range=256,kind=down and 'terrain' or 'NO RETURN'} end
 s.radar=R.project(s,rows);s.physics={time=s.time,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}
end
scan()
local f=F.new();local away=F.new();s.x=933;scan();assert(away:startTest(s,'transit'),'safe off-base start accepted');assert(away:view().testFlight.stage=='TRANSIT' and away:view().dest.x==433 and away:view().dest.z==63 and away:contract().movementAuthorized);s.x=433;scan()
local m={dest=T.base(),testFlight=T.new(s),depart={x=s.x,z=s.z,y=s.y,heading=0},reserveReady=true,phase='DEPART'}
local gas={ready=true};local diag={collective=48,saturated=false}
local function step()
 s.time=s.time+.2;scan();return T.step(m,s,gas,diag)
end
assert(step() and m.testFlight.stage=='TURN')
step();assert(m.testFlight.stage=='ACCEL')
local g=step();assert(g.travel and g.fullCruise and g.speedLimit==6)
s.speed=6;s.vzWorld=6;step();m.testFlight.capSince=s.time-8;g=step();assert(g.brakeOnly and g.emergencyBrake and m.testFlight.stage=='BRAKE')
s.speed=0;s.vzWorld=0;s.z=83;step();assert(m.testFlight.stage=='SETTLE' and #m.testFlight.results==1 and T.valid(m.testFlight))
for i=1,20 do step() end
assert(m.testFlight.index==2 and m.testFlight.stage=='TURN')
T.abort(m,s,'RESTART');assert(m.testFlight.stage=='ABORT');s.speed=2;s.vzWorld=2;g=step();assert(g.emergencyBrake and g.brakeOnly and m.testFlight.stage=='ABORT');s.speed=0;s.vzWorld=0;step();assert(m.testFlight.stage=='RETURN' and m.dest.x==433 and m.dest.z==63 and m.dest.clearance==1 and m.phase=='DEPART')
assert(not T.step(m,s,gas,diag))
-- Check that the actual Flight Manager accepts exactly one new test
-- mission when stationary with fresh sensors and preserves its durable ID.
local disk=dofile('tests/mock_blackbox_fs.lua')
assert(X.save(X.snapshot(away:view(),true,false,nil,s.time)))
local _,transit= X.load();assert(transit and transit.testFlight.stage=='TRANSIT' and transit.flightId=='transit','transit persisted with the same base authority')
local interrupted=F.new(transit);assert(interrupted:resume(s) and interrupted:view().testFlight.stage=='TRANSIT','restart preserves authorized transit to test base')
local Geo=require('domination_geometry')
s.x,s.z,s.y,s.heading=433,63,100,0;s.time=s.time+1;scan()
local _,centerY=Geo.centerReference(s)
s.radar.hits.down_0.y=centerY-1
assert(math.abs(R.hoverClearance(s)-1)<1e-8)
-- Isolate the ordinary arrival boundary: the same Flight Manager executes
-- the real post-arrival transition without a second plan or authorization.
local Guidance=require('domination_guidance')
local V=require('domination_vertical')
local nav,protect=Guidance.navigate,V.protect
local arrived=false
Guidance.navigate=function(_,mission,pose)
 if arrived then mission.phase='ARRIVED';return {x=pose.x,y=pose.y,z=pose.z,heading=0,arrivalAligned=true} end
 return {x=mission.dest.x,z=mission.dest.z,y=pose.y,heading=0,travel=true}
end
V.protect=function(_,goal)return goal end
assert(away:markRecordingStarted())
local transitStart=away:view().started
away:step(s,gas,diag,s.time)
assert(away:view().testFlight.stage=='TRANSIT','ordinary navigation before verified arrival')
arrived=true
away:step(s,gas,diag,s.time)
local after=away:view()
assert(after.testFlight.stage=='CLIMB' and T.measuring(after.testFlight) and not after.testFlight.trial and after.phase=='DEPART' and not after.arrivedAt and after.flightId=='transit' and after.recordingStarted and after.started==transitStart,'verified arrival starts experiment without new authority or recorder reset')
for _,name in ipairs(after.announcements)do assert(name~='arrival','no intermediate final arrival event')end
Guidance.navigate,V.protect=nav,protect
assert(f:startTest(s,'base-test'))
assert(f:contract().movementAuthorized and f:view().recordingStarted==false and f:view().testFlight.stage=='CLIMB')
assert(not f:startTest(s,'duplicate'))
assert(X.save(X.snapshot(f:view(),true,false,nil,s.time)))
local raw,restored,err=X.load()
assert(restored and not err and restored.testFlight.stage=='CLIMB' and restored.flightId=='base-test')
local saved=F.new(restored);assert(saved.bootResume and not saved:contract().movementAuthorized)
assert(saved:resume(s) and saved:view().testFlight.stage=='REVALIDATE' and saved:view().testFlight.resumeStage=='CLIMB' and saved:view().flightId=='base-test')
saved:hold(s,'operator HOLD',true);assert(not saved:view().testFlight and not saved:contract().movementAuthorized)
-- Drive the rest of the staged test with synthetic observations. This
-- checks state transitions, not a simulator or measured performance.
s.y=C.cruiseY;s.x,s.z=433,63;s.heading=0;scan()
m={dest=T.base(),testFlight=T.new(s),depart={x=s.x,z=s.z,y=s.y,heading=0},reserveReady=true,phase='DEPART'}
step()
for i=1,4 do
 s.heading=m.testFlight.heading;s.q={w=math.cos(math.rad(s.heading)/2),x=0,y=math.sin(math.rad(s.heading)/2),z=0}
 step();assert(m.testFlight.stage=='ACCEL')
 g=step();assert(g.travel and g.testStage=='ACCEL')
 local speed=g.speedLimit
 s.speed=speed;s.vxWorld=speed*math.sin(math.rad(s.heading));s.vzWorld=speed*math.cos(math.rad(s.heading))
 step();m.testFlight.capSince=s.time-8;g=step();assert(m.testFlight.stage=='BRAKE' and (i<=2)==(g.emergencyBrake==true))
 s.speed,s.vxWorld,s.vzWorld=0,0,0;step()
 assert(#m.testFlight.results==i and T.valid(m.testFlight))
 assert(m.testFlight.results[i].accel and m.testFlight.results[i].turn and not m.testFlight.accelResult and not m.testFlight.turnResult,'completed test measurements have one owner')
 -- Reproduce the actual checkpoint boundary at every completed brake trial.
 local draft=require('domination_state').copy(f:view())
 draft.phase=m.phase;draft.testFlight=m.testFlight
 local checkpoint=X.snapshot(draft,true,false,nil,s.time)
 assert(X.save(checkpoint),'CraftOS-compatible checkpoint after brake trial')
 local _,roundtrip,err=X.load()
 assert(not err and roundtrip.testFlight.results[i].accel and roundtrip.testFlight.results[i].turn,'completed brake measurements survive reload')
 for j=1,20 do if m.testFlight.stage~='SETTLE' then break end;step() end
 assert(m.testFlight.stage==(i==4 and 'NAV_PREP' or 'TURN'))
end
step();assert(m.testFlight.stage=='NAV_CRAB');g=step();assert(g.localTranslation)
s.x=m.testFlight.nav.x;s.z=m.testFlight.nav.z;step();assert(m.testFlight.stage=='NAV_TURN')
s.heading=math.deg(math.atan2(m.testFlight.nav.x-s.x,m.testFlight.nav.z-s.z))%360;s.q={w=math.cos(math.rad(s.heading)/2),x=0,y=math.sin(math.rad(s.heading)/2),z=0}
step();assert(m.testFlight.stage=='NAV_FORWARD');s.x=m.testFlight.nav.x;s.z=m.testFlight.nav.z;step();assert(m.testFlight.stage=='UP' and #m.testFlight.navResults==2)
g=step();assert(g.y==C.cruiseY+55 and g.climbLimit>C.climbMax)
s.y=g.y;step();assert(m.testFlight.stage=='DOWN')
g=step();assert(g.y==C.cruiseY-20 and g.descentLimit>C.descentMax)
s.y=g.y;step();assert(m.testFlight.stage=='TRIAL_PREP' and #m.testFlight.results==4)
s.y=C.cruiseY;step();assert(m.testFlight.stage=='FULL_FORWARD')
-- Pulse proceeds even at an attitude that would stop an ordinary flight.
s.tilt=30;s.yawRate=15;g=step();assert(g.testStage=='FULL_FORWARD')
-- End full forward at the fixed timeout; brake immediately at attained speed.
s.speed=12;s.vzWorld=12;m.testFlight.stageSince=s.time-90;g=step();assert(g.testStage=='FULL_BRAKE' and m.testFlight.stage=='FULL_BRAKE')
assert(m.testFlight.faultResults[1].name=='FULL_FORWARD' and m.testFlight.trialStartSpeed==12)
local max=T.motorOverride('YAW_PORT');assert(math.abs(max.M1)==C.mainMax and max.M1==-max.M2)
local bank=T.motorOverride('BANKED_PORT');assert(math.abs(bank.T1)==C.sideMax and bank.S1~=bank.S2)
local cut=T.motorOverride('TOTAL_LOSS');for _,v in pairs(cut)do assert(v==0)end
assert(T.gasMode('TOTAL_LOSS')=='DRAIN' and T.gasMode('POWER_CUT_SHORT')=='HOLD')
T.abort(m,s,'HOLD');assert(m.testFlight.stage=='ABORT' and not T.actuation(m.testFlight.stage))
-- Newer gas observation is legal at actual evaluation time.
s.tilt=0;s.yawRate=0;s.speed=0;s.vxWorld=0;s.vzWorld=0;s.time=100;scan();local fresh={dest=T.base(),testFlight=T.new(s),depart={x=s.x,z=s.z,heading=0},reserveReady=true,phase='DEPART'}
assert(T.step(fresh,s,{ready=true,time=100.05},diag,100.1) and fresh.testFlight.stage=='TURN')
-- Reproduce the reported 224.5-block plateau below the 240-block target.
s.time=200;s.y=224.5;s.speed=0;s.vyWorld=0;s.tilt=0;s.yawRate=0;s.heading=0;scan()
m={dest=T.base(),testFlight=T.new(s),depart={x=s.x,z=s.z,y=s.y,heading=0},reserveReady=true,phase='ALT_HOLD'}
m.testFlight.stage='UP';m.testFlight.y=240
local full={ready=true,full=true,volume=13500}
local loaded={collective=56,saturated=true}
assert(T.step(m,s,full,loaded,s.time) and m.testFlight.stage=='UP')
s.time=229;scan();T.step(m,s,full,loaded,s.time);assert(m.testFlight.stage=='UP')
s.time=231;scan();g=T.step(m,s,full,loaded,s.time)
assert(m.testFlight.stage=='DOWN' and g.y==C.cruiseY-20 and m.testFlight.verticalResults[1].reason=='ALTITUDE_PLATEAU')
assert(m.testFlight.verticalResults[1].bestY==224.5 and m.testFlight.verticalResults[1].gasVolume==13500)
-- Progress resets the plateau timer even if movement is extremely slow.
s.time=300;s.y=220;scan();m.testFlight=T.new(s);m.testFlight.stage='UP';m.testFlight.y=240
T.step(m,s,full,loaded,s.time)
s.time=325;s.y=220.6;scan();T.step(m,s,full,loaded,s.time)
s.time=331;scan();T.step(m,s,full,loaded,s.time);assert(m.testFlight.stage=='UP')
-- A restart in UP at the reported altitude retains four completed pairs,
-- re-bases the clock, revalidates, and continues directly to DOWN.
local M=require('domination_mission')
s.x,s.z,s.y,s.heading,s.time=433,63,224.5,0,500;scan()
local before=F.new();assert(before:startTest(s,'update-flight'))
local draft=before:snapshot();draft.testFlight.stage='UP';draft.testFlight.y=240;draft.testFlight.index=4
draft.testFlight.started=100;draft.testFlight.stageSince=400
for i=1,4 do draft.testFlight.results[i]={index=i,peak=i,startSpeed=i,seconds=5,distance=10} end
draft.recordingStarted=true;draft.phase='ALT_HOLD';draft.started=100
assert(X.save(X.snapshot(draft,true,false,nil,s.time)))
local _,restoredUpdate=X.load();assert(restoredUpdate.savedTestElapsed==400)
s.time=2;scan()
local update=F.new(restoredUpdate);assert(update:resume(s))
local resumed=update:snapshot()
assert(resumed.flightId=='update-flight' and resumed.recordingStarted and resumed.testFlight.index==4 and #resumed.testFlight.results==4)
assert(resumed.testFlight.stage=='REVALIDATE' and resumed.testFlight.resumeStage=='UP' and resumed.testFlight.started==-398)
local revalidation=T.step(resumed,s,full,loaded,s.time)
assert(revalidation.recoveryHold and revalidation.emergencyBrake and revalidation.descentLimit==0 and not revalidation.testActuation)
s.time=5.1;scan();T.step(resumed,s,full,loaded,s.time);assert(resumed.testFlight.stage=='UP')
s.time=5.2;scan();T.step(resumed,s,full,loaded,s.time)
s.time=35.3;scan();T.step(resumed,s,full,loaded,s.time);assert(resumed.testFlight.stage=='DOWN')
-- Interrupted destructive output is never replayed on startup.
resumed.testFlight.campaign=nil;resumed.testFlight.stage='FULL_FORWARD';resumed.testFlight.trial=1;resumed.testFlight.y=C.cruiseY
T.resume(resumed,s);assert(resumed.testFlight.stage=='REVALIDATE' and resumed.testFlight.resumeStage=='TRIAL_RECOVER' and resumed.testFlight.trial==2)
assert(not T.actuation(resumed.testFlight.stage) and resumed.testFlight.faultResults[1].interrupted)
-- Destructive trials no longer have flight envelope admission gates.
local radar=require('domination_radar')
local originalClearances=radar.clearances
radar.clearances=function()return {}end
s.x,s.z,s.y,s.time=2433,63,170,900;s.speed=2;s.vyWorld=-1;s.yawRate=3;s.tilt=12;scan()
local prep={dest=T.base(),testFlight=T.new(s),phase='ALT_HOLD'}
prep.testFlight.stage='TRIAL_PREP';prep.testFlight.trial=4
local pg=T.step(prep,s,gas,loaded,s.time)
assert(prep.testFlight.stage=='TRIAL_PREP' and pg.testSettle)
s.time=911;scan();pg=T.step(prep,s,gas,loaded,s.time)
assert(prep.testFlight.stage=='YAW_STARBOARD' and pg.testStage=='YAW_STARBOARD' and prep.testFlight.trialStartYaw==3 and prep.testFlight.trialStartTilt==12)
assert(prep.testFlight.trialStartRadar==false and prep.testFlight.trialStartSaturated)
-- Recovery does not abandon the campaign when the ship remains tilted,
-- moving or outside the original radius. The next pulse starts in 20s max.
prep.testFlight.stage='TRIAL_RECOVER';prep.testFlight.stageSince=900
T.step(prep,s,gas,loaded,s.time)
assert(prep.testFlight.stage=='TRIAL_PREP' and prep.testFlight.trial==5)
s.time=922;scan();T.step(prep,s,gas,loaded,s.time)
assert(prep.testFlight.stage=='SIDE_PORT')
-- A failed passenger-policy comparison retains its outcome and advances.
local comparison={dest=T.base(),testFlight=T.new(s),phase='ALT_HOLD'}
comparison.testFlight.stage='TURN'
T.step(comparison,s,gas,loaded,s.time)
assert(comparison.testFlight.stage=='TURN' and comparison.testFlight.index==2 and comparison.testFlight.results[1].interrupted)
assert(T.valid(comparison.testFlight))
-- New campaigns skip the recorded comparisons and the first three destructive trials.
s.x,s.z,s.y,s.time=433,63,C.cruiseY,1000;s.speed=0;s.vyWorld=0;s.yawRate=0;s.tilt=0;scan()
radar.clearances=originalClearances
local remaining={dest=T.base(),testFlight=T.new(s,true),depart={x=s.x,z=s.z,y=s.y,heading=s.heading},reserveReady=true,phase='DEPART'}
assert(T.valid(remaining.testFlight) and remaining.testFlight.trial==9 and remaining.testFlight.repeatLowAltitude)
T.step(remaining,s,gas,diag,s.time);assert(remaining.testFlight.stage=='TRIAL_PREP')
s.time=1001;scan();T.step(remaining,s,gas,diag,s.time);assert(remaining.testFlight.stage=='ROLL_PORT' and #remaining.testFlight.results==0)
-- After a drop, attempt to regain cruise altitude; never wait indefinitely.
remaining.testFlight.stage='TRIAL_RECOVER';remaining.testFlight.trial=22;remaining.testFlight.stageSince=1001
s.y=95;s.time=1012;scan();local climb=T.step(remaining,s,gas,diag,s.time)
assert(remaining.testFlight.stage=='TRIAL_RECOVER' and climb.y==C.cruiseY and climb.climbLimit>0)
s.time=1092;scan();T.step(remaining,s,gas,diag,s.time)
assert(remaining.testFlight.stage=='TRIAL_RECOVER','extra time to regain altitude in repeat campaign')
s.time=1182;scan();T.step(remaining,s,gas,diag,s.time)
assert(remaining.testFlight.stage=='TRIAL_PREP' and remaining.testFlight.trial==18,'bounded recovery still permits continuation')
-- Verify the complete historic trial order, skipping previously successful
-- power cuts and keeping loss-of-lift trials last.
local order={9,10,11,12,13,14,15,19,20,21,22,18,23}
s.y=C.cruiseY;s.speed=0;s.vyWorld=0;s.yawRate=0;s.tilt=0
for i=1,#order-1 do
 remaining.testFlight.stage='TRIAL_RECOVER';remaining.testFlight.trial=order[i]
 remaining.testFlight.stageSince=s.time;scan()
 T.step(remaining,s,gas,diag,s.time)
 assert(remaining.testFlight.stage=='TRIAL_PREP' and remaining.testFlight.trial==order[i+1] and T.valid(remaining.testFlight),'repeat campaign order '..i)
end
-- Existing in-flight checkpoints from the previous plan remain readable.
remaining.testFlight.repeatLowAltitude=nil;remaining.testFlight.trial=19
assert(T.valid(remaining.testFlight))
radar.clearances=originalClearances
print('PASS: test flight admission, durable authority, restart abort, HOLD, all four brake tests, vertical steps and return')
