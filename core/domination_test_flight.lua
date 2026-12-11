-- Controlled Minecraft measurement campaign. Legacy test states remain
-- readable for recovery and replay; new Bridge requests never select them.
local A=require('domination_math');local C=require('domination_config')
local R=require('domination_radar');local P=require('domination_performance');local V=require('domination_vertical')
local T={version=5,radius=1200,seconds=3600}
T.measurementCampaign='flight-envelope-v1'
local yawCases={{method='MAINS_ONLY',angle=170},{method='T1_ASSIST',angle=-170},
 {method='T1_ASSIST',angle=170},{method='MAINS_ONLY',angle=-170}}
local bands={0,-20,-20,0} -- ABBA: one leg per direction and height
local protectedStages={TRANSIT=true,CLIMB=true,BAND=true,YAW_AB=true,TURN=true,ACCEL=true,BRAKE=true,SETTLE=true,
 NAV_PREP=true,NAV_CRAB=true,NAV_TURN=true,NAV_FORWARD=true,UP=true,DOWN=true,REVALIDATE=true,ABORT=true,RETURN=true}
function T.measuring(q) return q and q.campaign==T.measurementCampaign end
local latestEvidence='163df9c5ab810e4d59fbf1ecb6bcee2c6db5623b'
local stages={TRANSIT=true,CLIMB=true,BAND=true,YAW_AB=true,TURN=true,ACCEL=true,BRAKE=true,SETTLE=true,NAV_PREP=true,NAV_CRAB=true,NAV_TURN=true,NAV_FORWARD=true,UP=true,DOWN=true,TRIAL_PREP=true,TRIAL_RECOVER=true,REVALIDATE=true,ABORT=true,RETURN=true}
-- A/B comparisons use the same nominal speed and alternating directions.
-- Store actual entry speed and achieved power: never compare unlike runs blindly.
local targets={6,6,6,6}
local normalMethod={accel='NORMAL',brake='NORMAL',turn='NORMAL'}
local methods={
 {accel='STEP',brake='EMERGENCY',turn='LEGACY'},
 {accel='PI',brake='EMERGENCY',turn='LEGACY'},
 {accel='PI',brake='SERVICE',turn='STANDARD'},
 {accel='PI',brake='COAST',turn='FAST'}
}
-- All entries are fixed onboard policy, never arbitrary motor orders from Bridge.
-- The final trial deliberately allows impact. It runs last because recovery
-- and a return to the base may no longer be physically possible.
local trials={
 {name='FULL_FORWARD',seconds=90},{name='FULL_BRAKE',seconds=60},
 {name='YAW_PORT',seconds=20},{name='YAW_STARBOARD',seconds=20},
 {name='SIDE_PORT',seconds=30},{name='SIDE_STARBOARD',seconds=30},
 {name='PITCH_UP',seconds=20},{name='PITCH_DOWN',seconds=20},
 {name='ROLL_PORT',seconds=20},{name='ROLL_STARBOARD',seconds=20},
 {name='BANKED_PORT',seconds=25},{name='BANKED_STARBOARD',seconds=25},
 {name='FORWARD_BANK_PORT',seconds=25},{name='FORWARD_BANK_STARBOARD',seconds=25},
 {name='FULL_LIFT',seconds=45},
 {name='POWER_CUT_SHORT',seconds=2},{name='POWER_CUT_LONG',seconds=10},
 {name='GAS_DRAIN',seconds=90},
 {name='OVERDRIVE_BANK_PORT',seconds=15},{name='OVERDRIVE_BANK_STARBOARD',seconds=15},
 {name='OVERDRIVE_PITCH_UP',seconds=15},{name='OVERDRIVE_PITCH_DOWN',seconds=15},
 {name='TOTAL_LOSS',seconds=180}
}
local modes={}
for i,v in ipairs(trials) do stages[v.name]=true;modes[v.name]=i end
function T.actuation(stage) return modes[stage] and stage or nil end
function T.experimental(stage) return T.actuation(stage)~=nil end
function T.motorOverride(mode)
 if not modes[mode] then return nil end
 local out={}
 local function lift(p,r,overdrive)
  for _,n in ipairs({'S1','S2','S3','S4'}) do
   local aft=n=='S3' or n=='S4';local port=n=='S1' or n=='S3'
   local value=(aft and p or -p)+(port and r or -r)
   local rpm=overdrive and (value>0 and 256 or value<0 and -256 or 0) or (value>0 and C.liftMax or value<0 and 0 or C.liftNeutral)
   out[n]=C.liftSign[n]*rpm
  end
 end
 local function yaw(sign,bank)
  out.M1=sign*C.yawSign*C.mainMax;out.M2=-out.M1
  if bank then out.T1=sign*C.sideSign*C.sideMax;lift(0,sign) end
 end
 if mode=='YAW_PORT' then yaw(-1)
 elseif mode=='YAW_STARBOARD' then yaw(1)
 elseif mode=='SIDE_PORT' or mode=='SIDE_STARBOARD' then
  -- Isolate T1: no main propulsion or differential yaw can mask its
  -- thrust or yaw moment. Retain the normal vertical/attitude regulator.
  out.M1=0;out.M2=0
  out.T1=(mode=='SIDE_PORT' and -1 or 1)*C.sideSign*C.sideMax
 elseif mode=='PITCH_UP' then lift(1,0)
 elseif mode=='PITCH_DOWN' then lift(-1,0)
 elseif mode=='ROLL_PORT' then lift(0,-1)
 elseif mode=='ROLL_STARBOARD' then lift(0,1)
 elseif mode=='BANKED_PORT' then yaw(-1,true)
 elseif mode=='BANKED_STARBOARD' then yaw(1,true)
 elseif mode=='FORWARD_BANK_PORT' or mode=='FORWARD_BANK_STARBOARD' then
  local sign=mode=='FORWARD_BANK_PORT' and -1 or 1
  out.M1=C.forwardSign*C.mainMax;out.M2=out.M1
  if sign*C.yawSign*C.forwardSign>0 then out.M2=0 else out.M1=0 end
  out.T1=sign*C.sideSign*C.sideMax;lift(0,sign)
 elseif mode=='OVERDRIVE_BANK_PORT' or mode=='OVERDRIVE_BANK_STARBOARD' then
  local sign=mode=='OVERDRIVE_BANK_PORT' and -1 or 1
  yaw(sign);out.T1=sign*C.sideSign*256;lift(0,sign,true)
 elseif mode=='OVERDRIVE_PITCH_UP' then lift(1,0,true)
 elseif mode=='OVERDRIVE_PITCH_DOWN' then lift(-1,0,true)
 elseif mode=='FULL_FORWARD' or mode=='FULL_BRAKE' then
  out.M1=(mode=='FULL_FORWARD' and 1 or -1)*C.forwardSign*C.mainMax;out.M2=out.M1;out.T1=0
 elseif mode=='FULL_LIFT' then
  for _,n in ipairs({'S1','S2','S3','S4'}) do out[n]=C.liftSign[n]*C.liftMax end
 elseif mode=='POWER_CUT_SHORT' or mode=='POWER_CUT_LONG' or mode=='TOTAL_LOSS' then
  for _,n in ipairs({'S1','S2','S3','S4','M1','M2','T1'}) do out[n]=0 end
 end
 return out
end
function T.gasMode(mode)
 if not modes[mode] then return nil end
 if mode=='GAS_DRAIN' or mode=='TOTAL_LOSS' then return 'DRAIN' end
 if mode=='FULL_LIFT' then return 'FILL' end
 return 'HOLD'
end
function T.base() return {x=433,z=63,clearance=1,heading=0,label='Testflygning / bas'} end
local function range(s) return A.norm(s.x-433,s.z-63) end
function T.eligible(s)
 return A.finite(s.y) and s.y>=C.minY and s.y<=C.guardY and s.speed<=.15 and math.abs(s.vyWorld)<=.15 and s.tilt<1 and math.abs(s.yawRate)<=.25 and R.clearances(s).ready and P.physics(s) and not s.brakeUnavailable
end
function T.atBase(s)
 local hover=R.hoverClearance(s)
 return s.y<=C.cruiseY and range(s)<=1 and A.finite(hover) and hover>=1-1e-6 and hover<=1+.35 and T.eligible(s)
end
-- A named follow-up campaign defines the allowed order. The journal only
-- removes matching recorded trials; it cannot add or reorder any manoeuvre.
local campaign='free-air-followup'
local followupOrder={9,10,11,12,13,14,15,19,20,21,22,18,23}
function T.remainingPlan(completed)
 local plan={}
 for _,i in ipairs(followupOrder) do
  if not (completed and completed[trials[i].name]) then plan[#plan+1]=i end
 end
 return plan
end
local function validPlan(plan,current)
 if type(plan)~='table' or #plan<1 or #plan>#followupOrder then return false end
 local start,found=1,false
 for i=1,#plan do
  while start<=#followupOrder and followupOrder[start]~=plan[i] do start=start+1 end
  if start>#followupOrder then return false end
  if plan[i]==current then found=true end
  start=start+1
 end
 return found
end
function T.new(s,remaining,plan)
 local q={version=T.version,stage='CLIMB',index=1,heading=s.heading%360,started=s.time,stageSince=s.time,results={},peak=0,y=C.cruiseY}
 if remaining then
  q.remainingOnly=true;q.repeatLowAltitude=true;q.campaign=campaign
  q.campaignPlan=plan or T.remainingPlan();q.trial=q.campaignPlan[1]
 end
 return q
end
function T.newMeasurement(s)
 local q=T.new(s)
 q.campaign=T.measurementCampaign
 return q
end
function T.valid(q)
 if type(q)~='table' or (q.version~=1 and q.version~=2 and q.version~=3 and q.version~=4 and q.version~=T.version) or not stages[q.stage] or not A.finite(q.index) or q.index%1~=0 or q.index<1 or q.index>4 or not A.finite(q.heading) or q.heading<0 or q.heading>=360 or not A.finite(q.y) or q.y<C.minY or q.y>C.guardY or not A.finite(q.started) or not A.finite(q.stageSince) or not A.finite(q.peak) or q.peak<0 or type(q.results)~='table' or #q.results>4 then return false end
 for i,r in ipairs(q.results) do if type(r)~='table' or r.index~=i or not A.finite(r.peak) or r.peak<0 or not A.finite(r.seconds) or r.seconds<0 or not A.finite(r.distance) or r.distance<0 or not A.finite(r.startSpeed) or r.startSpeed<0 then return false end end
 if q.remainingOnly~=nil and type(q.remainingOnly)~='boolean' then return false end
 if q.repeatLowAltitude~=nil and type(q.repeatLowAltitude)~='boolean' then return false end
 if q.journalRevision~=nil and (not A.finite(q.journalRevision) or q.journalRevision%1~=0 or q.journalRevision<0 or q.journalRevision>256) then return false end
 if T.measuring(q) then
  if (q.version~=4 and q.version~=T.version) or not protectedStages[q.stage] or q.trial~=nil or q.remainingOnly or q.campaignPlan~=nil
   or (q.stage=='REVALIDATE' and not protectedStages[q.resumeStage]) then return false end
  if q.yawResults~=nil and (type(q.yawResults)~='table' or #q.yawResults>#yawCases) then return false end
  if q.stage=='YAW_AB' or (q.stage=='REVALIDATE' and q.resumeStage=='YAW_AB') then
   if q.version~=T.version or not yawCases[q.yawTrial] or type(q.yawResults)~='table'
    or #q.yawResults~=q.yawTrial-1 or not A.finite(q.yawOrigin) then return false end
  end
 elseif q.campaign~=nil then
  if q.campaign~=campaign or not q.remainingOnly or not validPlan(q.campaignPlan,q.trial) then return false end
 elseif q.repeatLowAltitude and (not q.remainingOnly or q.priorResultsCommit~=latestEvidence) then return false end
 if q.remainingOnly and not q.campaign then
  local first=q.priorResultsCommit==latestEvidence and (q.repeatLowAltitude and modes.ROLL_PORT or modes.GAS_DRAIN) or q.priorResultsCommit=='0bfd307da39fa0a35dc1d6d1c268b5600b9dd18a' and modes.YAW_STARBOARD
  if not first or type(q.trial)~='number' or q.trial<first then return false end
  if q.repeatLowAltitude and q.trial>=modes.POWER_CUT_SHORT and q.trial<=modes.POWER_CUT_LONG then return false end
 end
 if q.trial~=nil and (not A.finite(q.trial) or q.trial%1~=0 or q.trial<1 or q.trial>#trials) then return false end
 if q.version==T.version and modes[q.stage] and q.trial~=modes[q.stage] then return false end
 if q.stage=='REVALIDATE' and not ({CLIMB=true,BAND=true,YAW_AB=true,TURN=true,SETTLE=true,NAV_PREP=true,UP=true,DOWN=true,TRIAL_PREP=true,TRIAL_RECOVER=true})[q.resumeStage] then return false end
 if q.resumeY~=nil and (not A.finite(q.resumeY) or q.resumeY<C.minY or q.resumeY>C.guardY) then return false end
 if q.stage=='NAV_CRAB' or q.stage=='NAV_TURN' or q.stage=='NAV_FORWARD' then
  local n=q.nav;if type(n)~='table' or not A.finite(n.x) or not A.finite(n.z) or not A.finite(n.heading) or not A.finite(n.started) then return false end
 end
 return true
end
local function stage(q,s,name)
 q.stage=name;q.stageSince=s.time;q.dwell=nil;q.verticalProgress=nil;q.prepBlocker=nil;q.admission=nil;q.yawAdmission=nil
end
function T.returnHome(m,s,reason)
 local q=m.testFlight
 if not q or q.stage=='RETURN' then return end
 stage(q,s,'RETURN');q.reason=reason
 m.effectiveCruiseY=C.cruiseY;m.localManeuver=nil;m.dynamicCruise=nil;m.approachTransitY=nil;m.departTurnHeading=nil;m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading}
 m.distanceTotal=range(s);m.departY=math.min(C.guardY,math.max(s.y,C.cruiseY));m.departSettled=nil;m.departRadarHold=nil
 m.phase='DEPART';m.alignSince=nil;m.aligned=false;m.arrivalAligned=false;m.reserveSince=nil;m.reserveReady=nil
 m.message='Test complete/interrupted - returning to base'
end
function T.abort(m,s,reason)
 local q=m.testFlight
 if not q or q.stage=='RETURN' or q.stage=='ABORT' then return end
 if q.stage=='TRANSIT' then
  -- No experimental motion has started. Continue only the ordinary
  -- authorized route to base, without starting experiments after interruption.
  stage(q,s,'RETURN');q.reason=reason;return
 end
 stage(q,s,'ABORT');q.reason=reason;q.y=A.clamp(s.y,C.minY,C.guardY);q.heading=s.heading%360;m.phase='ALT_HOLD';m.message='Test interrupted - braking before return'
end
-- A measured overload terminates just the current direct experiment.
function T.interruptOverstress(m,s)
 local q=m.testFlight
 if not q or not T.experimental(q.stage) then return false end
 q.faultResults=q.faultResults or {}
 q.faultResults[#q.faultResults+1]={name=q.stage,reason='KINETIC_OVERSTRESS',interrupted=true,
  seconds=math.max(0,s.time-q.stageSince),peakTilt=math.max(q.trialPeakTilt or 0,s.tilt),
  peakYaw=math.max(q.trialPeakYaw or 0,math.abs(s.yawRate)),peakSpeed=math.max(q.trialPeakSpeed or 0,s.speed),
  peakSink=math.max(q.trialPeakSink or 0,-s.vyWorld),drop=q.trialY and math.max(0,q.trialY-math.min(q.trialMinY or s.y,s.y)) or nil,endY=s.y}
 if q.stage=='FULL_FORWARD' then
  q.faultResults[#q.faultResults+1]={name='FULL_BRAKE',reason='NO_CONTINUOUS_ACCELERATION',interrupted=true}
  q.trial=modes.FULL_BRAKE
 end
 q.y=math.max(C.cruiseY,A.clamp(s.y,C.minY,C.guardY));q.recoveryY=nil
 stage(q,s,'TRIAL_RECOVER');m.phase='ALT_HOLD';m.message='Test overload measured - recovering'
 return true
end
-- Rebase monotonic timers after a computer reboot. Keep completed results
-- and the authorized destination; never resume a raw actuator pulse blindly.
function T.resume(m,s)
 local q=m.testFlight
 if not q or q.stage=='RETURN' then return false end
 local elapsed=m.savedTestElapsed or math.max(0,q.stageSince-q.started)
 q.started=s.time-elapsed
 q.stageSince=s.time;q.dwell=nil;q.capSince=nil;q.verticalProgress=nil;q.steady=nil;q.yawProbe=nil;q.yawPrep=nil;q.admission=nil;q.yawAdmission=nil
 if q.stage=='ABORT' then q.y=A.clamp(s.y,C.minY,C.guardY);q.heading=s.heading%360;return false end
 if q.version~=T.version then
  T.abort(m,s,'TEST_VERSION_CHANGED');return false
 end
 if q.stage=='TRANSIT' then return false end
 local nextStage=q.stage=='REVALIDATE' and q.resumeStage or q.stage
 local nextY=q.stage=='REVALIDATE' and (q.resumeY or q.y) or q.y
 if modes[nextStage] then
  q.faultResults=q.faultResults or {}
  q.faultResults[#q.faultResults+1]={name=nextStage,reason='RESTART_INTERRUPTED',interrupted=true}
  if nextStage=='FULL_FORWARD' then
   q.faultResults[#q.faultResults+1]={name='FULL_BRAKE',reason='NO_CONTINUOUS_ACCELERATION',interrupted=true}
   q.trial=modes.FULL_BRAKE
  end
  nextStage='TRIAL_RECOVER';nextY=C.cruiseY
 elseif nextStage=='NAV_CRAB' or nextStage=='NAV_TURN' or nextStage=='NAV_FORWARD' then
  -- Keep journal ordinals and completed measurements. Restart only the
  -- interrupted leg from a fresh, settled pose, with a new timer and target.
  -- For turn-then-forward, keep the heading of the original comparison,
  -- not the possibly half-turned heading at the time of the reboot.
  q.nav={restarted=true,restartHeading=nextStage~='NAV_CRAB' and q.nav and q.nav.heading or nil}
  nextStage='NAV_PREP'
 elseif nextStage=='ACCEL' or nextStage=='BRAKE' or (T.measuring(q) and nextStage=='TURN') then
  -- Incomplete acceleration/braking pairs are not valid measurements.
  -- Repeat only this pair after revalidation, preserving completed pairs.
  q.peak=0;q.brakeX=nil;q.brakeZ=nil;q.brakeSpeed=nil
  q.turnResult=nil;q.accelResult=nil;q.entry=nil;q.steady=nil;q.capSince=nil
  if T.measuring(q) then q.bandX=s.x;q.bandZ=s.z;nextStage='BAND' else nextStage='TURN' end
 end
 q.resumeStage=nextStage;q.resumeY=nextY;q.y=A.clamp(s.y,C.minY,C.guardY)
 q.resumeHeading=q.resumeHeading or q.heading;q.heading=s.heading%360
 stage(q,s,'REVALIDATE')
 m.phase='ALT_HOLD';m.localManeuver=nil;m.liftHold=nil
 m.message='Test paused for restart - revalidating'
 return true
end
local function stopped(s) return s.speed<=.15 and math.abs(s.vyWorld)<=.15 and math.abs(s.yawRate)<=.25 and s.tilt<1 end
-- Destructive pulses are deliberately unprotected. Settling is useful
-- for reproducibility, but neither an altitude nor a flight envelope is
-- an admission condition. Limit waiting rather than abandoning the campaign.
local function trialSettled(s,q)
 return stopped(s) or s.time-q.stageSince>=10
end
local function nextTrial(q)
 if q.campaign==campaign then
  for i,v in ipairs(q.campaignPlan) do if v==q.trial then return q.campaignPlan[i+1] end end
  return nil
 end
 -- Complete the remaining actuator experiments before the deliberate
 -- loss-of-lift trials, retaining their historic numeric identities.
 if q.priorResultsCommit==latestEvidence then
  if q.repeatLowAltitude and q.trial==modes.FULL_LIFT then return modes.OVERDRIVE_BANK_PORT end
  if q.trial==modes.OVERDRIVE_PITCH_DOWN then return modes.GAS_DRAIN end
  if q.trial==modes.GAS_DRAIN then return modes.TOTAL_LOSS end
 end
 return q.trial+1
end
local function goal(s,q)
 local up,down=V.limits(s,q.y,false)
 local stageKey=T.measuring(q) and 'measurementStage' or 'testStage'
 return {x=s.x,z=s.z,y=q.y,heading=q.heading,[stageKey]=q.stage,testIndex=q.index,
  testOrigin={x=433,z=63},testRadius=T.radius,brakeOnly=true,descentLimit=math.min(down,.35),climbLimit=math.min(up,.35),alignmentHold=true}
end
local function room(s,gaps)
 for _,n in ipairs({'fore','aft','port','starboard'}) do if not A.finite(gaps[n]) or gaps[n]<(gaps.radius or 80)+25 then return false end end
 return gaps.ready and gaps.down and gaps.down>=20 and gaps.up and gaps.up>=20
end
local function entry(s,gaps,diag)
 return {x=s.x,y=s.y,z=s.z,heading=s.heading,pressure=s.pressure,speed=s.speed,
  mass=s.physics and s.physics.mass,down=gaps.down,up=gaps.up,saturated=diag.saturated==true}
end
local function yawResult(q,s,reason)
 local probe=q.yawProbe
 local case=yawCases[q.yawTrial]
 return {index=q.yawTrial,method=case.method,angle=case.angle,interrupted=reason~=nil,reason=reason,
  seconds=probe and math.max(0,(probe.settledAt or s.time)-probe.started) or nil,
  entry=probe and probe.entry or nil,endHeading=s.heading,
  headingError=probe and math.abs(A.angle(probe.target,s.heading)) or nil,
  peakYaw=probe and probe.peakYaw or nil,peakTilt=probe and probe.peakTilt or nil,
  overshoot=probe and probe.overshoot or nil,maxDrift=probe and probe.maxDrift or nil,
  assistAllocated=probe and probe.assistRPM>0 or false,peakAllocatedAssistRPM=probe and probe.assistRPM or nil}
end
-- Consecutive qualified observations only; smaller windows remain unqualified.
local function addSteady(q,s,along,gaps,diag,cap)
 local rpm=diag.appliedMain
 local target=cap-C.cruiseSpeedMargin
 if cap<5.99 or math.abs(along-target)>.25 or math.abs(s.y-q.y)>1 or math.abs(s.vyWorld)>.15
  or math.abs(A.angle(q.heading,s.heading))>2 or gaps.down<45 or not A.finite(s.speed)
  or math.abs(s.speed-along)>.12 or diag.saturated
  or diag.emergencyBrake or not A.finite(rpm) then q.steady=nil;return end
 local w=q.steady
 if w and s.time==w.last then return end
 if not w or s.time<w.last or s.time-w.last>1 then
  w={first=s.time,last=s.time,samples=0,speed=0,rpm=0,minClearance=gaps.down,
   startX=s.x,startZ=s.z,pressure=0,mass=0}
  q.steady=w
 end
 w.last=s.time;w.samples=w.samples+1;w.speed=w.speed+along;w.rpm=w.rpm+math.abs(rpm)
 w.minClearance=math.min(w.minClearance,gaps.down);w.endX=s.x;w.endZ=s.z
 w.pressure=w.pressure+s.pressure;w.mass=w.mass+s.physics.mass
end
local function steadyResult(w)
 if not w or w.last-w.first<12 or w.samples<13 then return nil end
 return {seconds=w.last-w.first,samples=w.samples,meanAlongSpeed=w.speed/w.samples,
  meanAppliedMainRPM=w.rpm/w.samples,minClearance=w.minClearance,
  meanPressure=w.pressure/w.samples,meanMass=w.mass/w.samples,
  startX=w.startX,startZ=w.startZ,endX=w.endX,endZ=w.endZ}
end
local function nextLeg(q,s)
 q.peak=0;q.brakeSpeed=nil;q.brakeX=nil;q.brakeZ=nil
 q.index=q.index+1;q.heading=(q.heading+180)%360;q.turnPeakYaw=0;q.turnPeakTilt=0
 if T.measuring(q) then
  q.y=C.cruiseY+bands[q.index];q.bandX=s.x;q.bandZ=s.z;q.entry=nil;q.steady=nil
  stage(q,s,'BAND')
 else
  stage(q,s,'TURN')
 end
end
function T.step(m,s,gas,diag,now)
 local q=m.testFlight;if not q or q.stage=='RETURN' or q.stage=='TRANSIT' then return nil end
 -- Do not advance to another experimental pulse while a network is
 -- still overloaded. Core will interrupt an active pulse once; this
 -- guard avoids spending a subsequent trial on a non-running motor.
 if diag and diag.transientOverstress and q.stage~='YAW_AB' then
  m.message='TEST KINETIC RECOVERY';return V.recoveryGoal(s,math.max(s.y,q.y))
 end
 local gaps=R.clearances(s)
 local observed=now or s.observedAt or s.time
 local fresh=P.physics(s,observed) and not s.brakeUnavailable and gas and gas.ready and (gas.time==nil or (A.finite(gas.time) and observed>=gas.time and observed-gas.time<=4)) and A.finite(s.pressure) and s.pressure>=C.pressureMin
 local good=fresh and diag and not diag.saturated
 local measuring=T.measuring(q)
 local lift=P.lift(s)
 local basicEntry=good and not (diag and A.finite(diag.collectiveShortfall) and diag.collectiveShortfall>.65)
 local entryGood=basicEntry and (not measuring or (lift and lift.headroom>=P.reserveRequired(s,true) or not lift and s.poseRevision==nil))
 local retained=measuring and not lift and P.lift(s,true)
 local function admission(previous,physical)
  local reason=not physical and 'PHYSICAL_SETTLE' or not basicEntry and 'ENTRY_HEALTH' or not entryGood and 'LIFT_RESERVE_UNKNOWN' or nil
  local pause=reason=='LIFT_RESERVE_UNKNOWN' and retained and retained.quality=='RETAINED' and retained.headroom>=P.reserveRequired(s,true)
  return P.admission(previous,s.time,reason,pause,3)
 end
 if measuring and not protectedStages[q.stage] then T.abort(m,s,'INVALID_MEASUREMENT_STAGE');return goal(s,q) end
 local trial=trials[q.trial or 0]
 local method=measuring and normalMethod or methods[q.index]
 local function abort(reason)
  local phase=q.stage
  if measuring then
   -- Do not continue a comparison on a different corridor, an unknown
   -- clearance, or invalid physics. Keep the failed leg and return normally.
   if #q.results<q.index and (phase=='BAND' or phase=='TURN' or phase=='ACCEL' or phase=='BRAKE') then
    q.results[#q.results+1]={index=q.index,peak=q.peak,startSpeed=q.brakeSpeed or s.speed,
     seconds=math.max(0,s.time-q.stageSince),distance=A.norm(s.x-(q.brakeX or s.x),s.z-(q.brakeZ or s.z)),
     interrupted=true,reason=reason,phase=phase,targetY=q.y,entry=q.entry,accel=q.accelResult,turn=q.turnResult}
   end
   if phase=='YAW_AB' and yawCases[q.yawTrial] and #q.yawResults<q.yawTrial then
    q.yawResults[#q.yawResults+1]=yawResult(q,s,reason)
   end
   T.abort(m,s,reason)
   local g=goal(s,q);g.emergencyBrake=true;g.rotationBlocked=true;g.descentLimit=0
   return g
  end
  if q.remainingOnly and phase=='CLIMB' and reason~='TEST_TIME_LIMIT' then
   q.climbOutcome=reason;q.y=A.clamp(s.y,C.minY,C.guardY);stage(q,s,'TRIAL_PREP')
   m.phase='ALT_HOLD';local g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true;g.emergencyBrake=true;return g
  end
  local comparison=phase=='CLIMB' or phase=='TURN' or phase=='ACCEL' or phase=='BRAKE' or phase=='SETTLE'
  local nav=phase=='NAV_PREP' or phase=='NAV_CRAB' or phase=='NAV_TURN' or phase=='NAV_FORWARD'
  if reason~='TEST_TIME_LIMIT' and (comparison or nav or phase=='UP' or phase=='DOWN') then
   -- Keep the controlled method's protective envelope (it is what we are
   -- measuring), but never turn its inability to finish into a campaign abort.
   if comparison then
    if #q.results<q.index then
     q.results[#q.results+1]={index=q.index,peak=q.peak,startSpeed=q.brakeSpeed or s.speed,
      seconds=math.max(0,s.time-q.stageSince),distance=A.norm(s.x-(q.brakeX or q.accelX or s.x),s.z-(q.brakeZ or q.accelZ or s.z)),
      interrupted=true,reason=reason,phase=phase,accel=q.accelResult,turn=q.turnResult}
    end
    q.accelResult=nil;q.turnResult=nil;q.brakeMeasured=nil;q.peak=0;q.brakeSpeed=nil;q.brakeX=nil;q.brakeZ=nil;q.capSince=nil
    if q.index<4 then q.index=q.index+1;q.heading=(s.heading+180)%360;q.turnPeakYaw=0;q.turnPeakTilt=0;stage(q,s,'TURN')
    else q.navResults={};q.nav=nil;stage(q,s,'NAV_PREP') end
   elseif nav then
    q.navResults=q.navResults or {}
    q.navResults[#q.navResults+1]={method=phase=='NAV_CRAB' and 'CRAB' or phase=='NAV_PREP' and 'PREPARATION' or 'TURN_THEN_FORWARD',completed=false,reason=reason,seconds=math.max(0,s.time-q.stageSince)}
    q.nav=nil;q.heading=s.heading%360;q.verticalX=nil;q.verticalZ=nil;q.y=math.min(C.guardY-15,C.cruiseY+55);stage(q,s,'UP')
   else
    q.verticalResults=q.verticalResults or {}
    local p=q.verticalProgress or {}
    q.verticalResults[#q.verticalResults+1]={stage=phase,reason=reason,interrupted=true,targetY=q.y,startY=p.startY or s.y,bestY=p.bestY or s.y,endY=s.y,seconds=math.max(0,s.time-q.stageSince),peakSpeed=p.peakSpeed or 0}
    if phase=='UP' then q.y=C.cruiseY-20;stage(q,s,'DOWN')
    else q.y=A.clamp(s.y,C.minY,C.guardY);q.trial=1;q.faultResults=q.faultResults or {};stage(q,s,'TRIAL_PREP') end
   end
   m.phase='ALT_HOLD';m.message='TEST '..q.stage..' - previous '..reason
   local g=goal(s,q);g.y=s.y;g.heading=s.heading;g.rotationBlocked=true;g.emergencyBrake=true;return g
  end
  T.abort(m,s,reason)
  local g=goal(s,q);g.emergencyBrake=true;g.rotationBlocked=true;g.descentLimit=0
  return g
 end
 if q.stage=='YAW_AB' and diag and diag.transientOverstress then return abort('YAW_KINETIC_INTERRUPTED') end
 if q.stage=='ABORT' then
  if stopped(s) and good and gaps.ready then
   T.returnHome(m,s,q.reason or 'INTERRUPTED');return nil
  end
  return abort(q.reason)
 end
 if s.time<q.started or s.time-q.started>T.seconds then return abort('TEST_TIME_LIMIT') end
 if q.stage=='REVALIDATE' then
  m.phase='ALT_HOLD'
  local g=V.recoveryGoal(s,q.y);g.testIndex=q.index;if measuring then g.measurementStage=q.stage else g.testStage=q.stage end
  -- No raw actuator override is legal here. Verify fresh observations and
  -- settle before issuing a new stage goal; saturation at the measured
  -- vertical ceiling is not a reason to block the vertical trial forever.
  local vertical=q.resumeStage=='UP' or q.resumeStage=='DOWN' or (measuring and q.resumeStage=='BAND')
  local trialResume=q.resumeStage=='TRIAL_PREP' or q.resumeStage=='TRIAL_RECOVER'
  if trialResume then g.testSettle=true end
  if (trialResume and trialSettled(s,q)) or (fresh and gaps.ready and stopped(s) and diag and not diag.severe and (vertical or good)) then
   q.dwell=q.dwell or s.time
   if s.time-q.dwell>=3 then
    local nextStage=q.resumeStage
    q.y=q.resumeY or q.y;q.heading=q.resumeHeading or q.heading
    q.resumeStage=nil;q.resumeY=nil;q.resumeHeading=nil
    if nextStage=='CLIMB' then
     m.depart={x=s.x,y=s.y,z=s.z,heading=s.heading}
     m.departY=q.y
    end
    if nextStage=='UP' or nextStage=='DOWN' then q.verticalX=s.x;q.verticalZ=s.z end
    stage(q,s,nextStage)
    -- Remain on a normal hold until the next complete evaluation.
   end
  else q.dwell=nil end
  if q.stage=='REVALIDATE' and s.time-q.stageSince>300 then return abort('RESTART_REVALIDATION_TIMEOUT') end
  m.message='TEST REVALIDATE';return g
 end
 -- Active destructive pulses deliberately tolerate attitude, low clearance and
 -- loss of reserve. A real Core/pose/hardware failure still revokes authority.
 if T.experimental(q.stage) then
  if q.version~=T.version then return abort('TEST_VERSION_CHANGED') end
  if not trial then return abort('INVALID_TRIAL') end
  m.phase='ALT_HOLD'
  local g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  q.trialPeakTilt=math.max(q.trialPeakTilt or 0,s.tilt)
  q.trialPeakYaw=math.max(q.trialPeakYaw or 0,math.abs(s.yawRate))
  q.trialPeakSpeed=math.max(q.trialPeakSpeed or 0,s.speed)
  q.trialPeakSink=math.max(q.trialPeakSink or 0,-s.vyWorld)
  q.trialMinY=math.min(q.trialMinY or s.y,s.y)
  -- A near-contact reading after a substantial fall is evidence of contact,
  -- not an assertion that the mod physically destroyed the ship.
  local contact=q.trialY and q.trialY-s.y>10 and gaps.down and gaps.down<=.3
  local h=math.rad(s.heading)
  local along=s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)
  local isolatedSide=q.stage=='SIDE_PORT' or q.stage=='SIDE_STARBOARD'
  if isolatedSide then
   local lateral=s.vxWorld*math.cos(h)-s.vzWorld*math.sin(h)
   q.trialPeakLateral=math.max(q.trialPeakLateral or 0,math.abs(lateral))
   q.trialEndLateral=lateral;q.trialEndAlong=along
   if q.trialLastHeading then q.trialHeadingTravel=(q.trialHeadingTravel or 0)+A.angle(s.heading,q.trialLastHeading) end
   q.trialLastHeading=s.heading
  end
  local stoppedForward=q.stage=='FULL_BRAKE' and s.time-q.stageSince>=.2 and along<=.15
  if s.time-q.stageSince>=trial.seconds or (q.stage=='TOTAL_LOSS' and contact) or stoppedForward then
   q.faultResults=q.faultResults or {}
   q.faultResults[#q.faultResults+1]={name=q.stage,seconds=s.time-q.stageSince,peakTilt=q.trialPeakTilt,peakYaw=q.trialPeakYaw,peakSpeed=q.trialPeakSpeed,peakSink=q.trialPeakSink,drop=q.trialY-q.trialMinY,gasVolume=gas and gas.volume,contact=not not contact,startSpeed=q.trialStartSpeed,startTilt=q.trialStartTilt,startYaw=q.trialStartYaw,startVy=q.trialStartVy,startDown=q.trialStartDown,startUp=q.trialStartUp,startRadar=q.trialStartRadar,startSaturated=q.trialStartSaturated,endSpeed=s.speed,sideRPM=isolatedSide and T.motorOverride(q.stage).T1 or nil,peakLateral=isolatedSide and q.trialPeakLateral or nil,endLateral=isolatedSide and q.trialEndLateral or nil,endAlong=isolatedSide and q.trialEndAlong or nil,headingTravel=isolatedSide and q.trialHeadingTravel or nil,distance=q.trialX and A.norm(s.x-q.trialX,s.z-q.trialZ) or nil}
   if q.stage=='FULL_FORWARD' then
    -- Brake at the attained speed, without an intervening coast or recovery.
    q.trial=q.trial+1;stage(q,s,'FULL_BRAKE')
    q.trialY=s.y;q.trialMinY=s.y;q.trialPeakTilt=s.tilt;q.trialPeakYaw=math.abs(s.yawRate);q.trialPeakSpeed=s.speed;q.trialPeakSink=math.max(0,-s.vyWorld)
    q.trialX=s.x;q.trialZ=s.z;q.trialStartSpeed=s.speed;q.trialStartTilt=s.tilt;q.trialStartYaw=s.yawRate;q.trialStartVy=s.vyWorld;q.trialStartDown=gaps.down;q.trialStartUp=gaps.up;q.trialStartRadar=gaps.ready==true;q.trialStartSaturated=diag and diag.saturated==true or false
   else
    stage(q,s,'TRIAL_RECOVER')
   end
   g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  end
  m.message='TEST '..q.stage;return g
 end
 -- Best-effort recovery before the next destructive pulse. The repeat
 -- campaign gives altitude restoration extra time, not an indefinite gate.
 -- No clearance, reserve or stability prerequisite for the next pulse. The Core's pose/authority/actuator
 -- leases still decide whether a command can actually be delivered.
 if q.stage=='TRIAL_RECOVER' then
  m.phase='ALT_HOLD';local g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  local latest=q.campaign==campaign or q.priorResultsCommit==latestEvidence
  -- Restore altitude after a large drop, without making successful
  -- recovery an admission condition. Avoid descending from FULL_LIFT.
  if latest then
   q.recoveryY=q.recoveryY or math.max(C.cruiseY,A.clamp(s.y,C.minY,C.guardY))
  end
  g.y=math.max(q.recoveryY or q.y,V.floorY(s));g.climbLimit,g.descentLimit=V.limits(s,g.y,false);g.emergencyBrake=true;g.testSettle=true
  local recoveryDeadline=q.repeatLowAltitude and 180 or 90
  local recoveringHeight=latest and s.y<C.cruiseY-2 and s.time-q.stageSince<recoveryDeadline
  if trialSettled(s,q) and not recoveringHeight then
   local following=nextTrial(q)
   if not following or following>#trials then T.returnHome(m,s,'COMPLETE');return nil end
   q.trial=following;q.y=A.clamp(s.y,C.minY,C.guardY);q.recoveryY=nil;stage(q,s,'TRIAL_PREP')
  end
  m.message='TEST RECOVERY '..q.trial..'/'..#trials..(recoveringHeight and ' CLIMB' or '');return g
 end
 if q.stage=='TRIAL_PREP' then
  m.phase='ALT_HOLD';local g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  g.y=A.clamp(s.y,C.minY,C.guardY);g.climbLimit,g.descentLimit=V.limits(s,g.y,false);g.emergencyBrake=true;g.testSettle=true
  if not trial then return abort('INVALID_TRIAL') end
  if trialSettled(s,q) then
   q.y=g.y;q.trialX=s.x;q.trialZ=s.z;q.trialStartSpeed=s.speed;q.trialY=s.y;q.trialMinY=s.y
   q.trialStartTilt=s.tilt;q.trialStartYaw=s.yawRate;q.trialStartVy=s.vyWorld
   q.trialPeakLateral=0;q.trialEndLateral=nil;q.trialEndAlong=nil;q.trialHeadingTravel=0;q.trialLastHeading=s.heading
   q.trialStartDown=gaps.down;q.trialStartUp=gaps.up;q.trialStartRadar=gaps.ready==true
   q.trialStartSaturated=diag and diag.saturated==true or false
   q.trialPeakTilt=s.tilt;q.trialPeakYaw=math.abs(s.yawRate);q.trialPeakSpeed=s.speed;q.trialPeakSink=math.max(0,-s.vyWorld)
   stage(q,s,trial.name)
   -- The new stage's exact actuator authority is issued immediately.
   g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  end
  m.message='TEST '..q.stage..' '..q.trial..'/'..#trials;return g
 end
 if s.tilt>=C.hardTilt or (diag and diag.severe) then return abort('TEST_LIMIT') end
 if not fresh or not gaps.ready then
  if q.stage=='YAW_AB' and q.yawProbe then return abort('YAW_TELEMETRY_INTERRUPTED') end
  if s.time-q.stageSince<10 then
   local g=goal(s,q);g.y=s.y;g.heading=s.heading;g.descentLimit=0;g.rotationBlocked=true;g.emergencyBrake=measuring or nil;return g
  end
  return abort('TELEMETRY_OR_RESERVE')
 end
 local vertical=q.stage=='UP' or q.stage=='DOWN' or (measuring and q.stage=='BAND')
 -- Collective saturation is a useful result of a vertical performance test,
 -- not by itself a reason to cancel the rest of the experiment. Real tilt,
 -- severe controller conditions, missing telemetry and corridor checks remain.
 if not good and not vertical and q.stage~='CLIMB' and q.stage~='TRIAL_PREP' then return abort('LIFT_RESERVE') end
 if q.stage~='CLIMB' and (not room(s,gaps) or range(s)>T.radius) then
  if s.time-q.stageSince<10 then local g=goal(s,q);g.y=s.y;g.heading=s.heading;g.rotationBlocked=true;g.emergencyBrake=true;return g end
  return abort('CORRIDOR')
 end
 if not vertical and q.stage~='TRIAL_PREP' and s.time-q.stageSince>(q.stage=='CLIMB' and 480 or 240) then return abort('STAGE_TIMEOUT') end
 local g=goal(s,q)
 if q.stage=='CLIMB' then
  m.phase='DEPART';g.heading=m.depart.heading;g.x=m.depart.x;g.z=m.depart.z;g.brakeOnly=false
  g.climbLimit,g.descentLimit=V.limits(s,q.y,false)
  g.departureSettling=math.abs(s.y-q.y)<=P.departTolerance()
  if math.abs(s.y-q.y)<=.75 and stopped(s) and m.reserveReady and entryGood then
   if measuring then
    q.heading=(s.heading+180)%360;q.bandX=s.x;q.bandZ=s.z;stage(q,s,'BAND')
   else stage(q,s,q.remainingOnly and 'TRIAL_PREP' or 'TURN') end
  end
 elseif q.stage=='BAND' then
  m.phase='ALT_HOLD';g.heading=s.heading;g.rotationBlocked=true
  g.x=q.bandX or s.x;g.z=q.bandZ or s.z;g.brakeOnly=false
  local delta=q.y-s.y
  if gaps.up<math.max(0,delta)+20 or gaps.down<math.max(0,-delta)+45 then return abort('BAND_CLEARANCE') end
  if s.time-q.stageSince>=240 then return abort('BAND_TIMEOUT') end
  g.climbLimit,g.descentLimit=V.limits(s,q.y,false)
  q.admission=admission(q.admission,math.abs(delta)<=.75 and stopped(s))
  q.dwell=q.admission.since;q.prepBlocker=q.admission.reason
  if q.admission.ready then
   if q.index==1 and not q.yawResults then
    q.yawResults={};q.yawTrial=1;q.yawOrigin=s.heading%360;stage(q,s,'YAW_AB')
   else q.entry=entry(s,gaps,diag);stage(q,s,'TURN') end
  end
 elseif q.stage=='YAW_AB' then
  m.phase='REALIGN'
  if gaps.down<45 or math.abs(s.y-q.y)>2 then return abort('YAW_CLEARANCE_OR_HEIGHT') end
  local case=yawCases[q.yawTrial]
  local startHeading=(q.yawOrigin+(case.angle<0 and 170 or 0))%360
  local target=(startHeading+case.angle)%360
  local probe=q.yawProbe
  if not probe then
   -- Repeat an interrupted turn only after safely returning to its original
   -- heading. That setup turn is not included in the measured interval.
   g.heading=startHeading;g.alignTurn=true
   q.yawAdmission=admission(q.yawAdmission,stopped(s) and math.abs(A.angle(startHeading,s.heading))<=1)
   q.yawPrep=q.yawAdmission.since;q.prepBlocker=q.yawAdmission.reason
   if q.yawAdmission.ready then
    probe={started=s.time,target=target,entry=entry(s,gaps,diag),peakYaw=0,peakTilt=0,overshoot=0,maxDrift=0,assistRPM=0}
    q.yawProbe=probe
   end
  end
  if probe then
   g.heading=target;g.alignTurn=true;g.departureTurn=case.method=='T1_ASSIST'
   local err=A.angle(s.heading,target)
   probe.peakYaw=math.max(probe.peakYaw,math.abs(s.yawRate));probe.peakTilt=math.max(probe.peakTilt,s.tilt)
   if math.abs(err)<=20 then probe.overshoot=math.max(probe.overshoot,err*(case.angle>0 and 1 or -1)) end
   probe.maxDrift=math.max(probe.maxDrift,A.norm(s.x-probe.entry.x,s.z-probe.entry.z))
   if probe.maxDrift>6 then return abort('YAW_DRIFT') end
   if A.finite(diag.headingGoal) and math.abs(A.angle(diag.headingGoal,target))<.1 then
    local assist=diag.allocation and diag.allocation.assistRPM
    if A.finite(assist) then probe.assistRPM=math.max(probe.assistRPM,math.abs(assist)) end
   end
   if stopped(s) and math.abs(err)<=1 then probe.settledAt=probe.settledAt or s.time else probe.settledAt=nil end
   if probe.settledAt and s.time-probe.settledAt>=3 then
    q.yawResults[#q.yawResults+1]=yawResult(q,s)
    q.yawProbe=nil;q.yawPrep=nil;q.yawAdmission=nil
    if q.yawTrial<#yawCases then q.yawTrial=q.yawTrial+1;stage(q,s,'YAW_AB')
    else
     q.yawTrial=nil;q.entry=entry(s,gaps,diag);q.heading=(s.heading+180)%360;stage(q,s,'TURN')
    end
    g=goal(s,q);g.y=s.y;g.heading=s.heading;g.rotationBlocked=true
   end
  end
 elseif q.stage=='TURN' then
  if measuring and gaps.down<45 then return abort('FREE_AIR_CLEARANCE') end
  m.phase='REALIGN';g.alignTurn=true
  if measuring then g.departureTurn=true else g.testTurn=true;g.testTurnProfile=method.turn end
  q.turnPeakYaw=math.max(q.turnPeakYaw or 0,math.abs(s.yawRate));q.turnPeakTilt=math.max(q.turnPeakTilt or 0,s.tilt)
  if stopped(s) and math.abs(A.angle(q.heading,s.heading))<=1 then
   q.turnResult={profile=method.turn,seconds=s.time-q.stageSince,peakYaw=q.turnPeakYaw,peakTilt=q.turnPeakTilt,startHeading=q.entry and q.entry.heading,targetHeading=q.heading,finalHeading=s.heading}
   stage(q,s,'ACCEL');q.peak=0;q.capSince=nil;q.accelX=s.x;q.accelZ=s.z;q.accelPeakTilt=0;q.accelPeakRPM=0
  end
 elseif q.stage=='ACCEL' then
  m.phase='CRUISE'
  local h=math.rad(q.heading);local along=s.vxWorld*math.sin(h)+s.vzWorld*math.cos(h)
  local a=P.brake(s);local stop=P.stopDistance(s.speed,a,C.brakeDelay)
  local remaining=T.radius-range(s)
  q.peak=math.max(q.peak,s.speed);q.accelPeakTilt=math.max(q.accelPeakTilt or 0,s.tilt)
  q.accelPeakRPM=math.max(q.accelPeakRPM or 0,math.abs(diag.appliedMain or 0))
  local limit=P.stopSpeed(gaps.fore-30,a,C.brakeDelay)
  if measuring and (gaps.down<45 or math.abs(s.y-q.y)>3) then return abort('FREE_AIR_CLEARANCE') end
  local cap=math.min(targets[q.index],limit)
  if along<-.2 or math.abs(A.angle(q.heading,s.heading))>5 or math.abs(s.y-q.y)>3 then return abort('ACCEL_STABILITY') end
  if cap<1 then return abort('TEST_ROOM') end
  if s.speed>=cap-.25 then q.capSince=q.capSince or s.time else q.capSince=nil end
  if measuring then addSteady(q,s,along,gaps,diag,cap) end
  local steady=measuring and steadyResult(q.steady)
  if (measuring and steady) or (not measuring and q.capSince and s.time-q.capSince>=5) or remaining<=stop+100 or s.time-q.stageSince>=60 then
   q.accelResult={method=method.accel,seconds=s.time-q.stageSince,distance=A.norm(s.x-(q.accelX or s.x),s.z-(q.accelZ or s.z)),peakTilt=q.accelPeakTilt,peakRPM=q.accelPeakRPM,targetSpeed=cap,steady=steady or nil,cruiseQualified=measuring and steady~=nil}
   stage(q,s,'BRAKE');q.brakeX=s.x;q.brakeZ=s.z;q.brakeSpeed=s.speed;q.brakePredicted=P.stopDistance(s.speed,a,C.brakeDelay);q.brakePeakTilt=0;q.brakeFallback=false
   if measuring then g.measurementStage='BRAKE' else g.testStage='BRAKE';g.testBrakeMethod=method.brake end;g.emergencyBrake=method.brake=='EMERGENCY';g.brakeOnly=true
  else
   g.x=s.x+math.sin(h)*math.min(remaining-30,900);g.z=s.z+math.cos(h)*math.min(remaining-30,900)
   g.brakeOnly=false;g.travel=true;g.fullCruise=true;g.cruiseAltitudeHold=true;g.speedLimit=cap;if not measuring then g.testAccelMethod=method.accel end
  end
 elseif q.stage=='BRAKE' then
  m.phase='ALT_HOLD';if not measuring then g.testBrakeMethod=method.brake end
  q.brakePeakTilt=math.max(q.brakePeakTilt or 0,s.tilt)
  local elapsed=s.time-q.stageSince;local distance=A.norm(s.x-(q.brakeX or s.x),s.z-(q.brakeZ or s.z))
  local stop=P.stopDistance(s.speed,P.brake(s),C.brakeDelay)
  local fallback=(method.brake~='EMERGENCY' and diag.emergencyBrake==true) or elapsed>=35 or range(s)+stop>T.radius-100 or gaps.fore<30+stop
  if fallback and not q.brakeFallback then q.brakeFallback=true;q.brakeMeasured={seconds=elapsed,distance=distance,endSpeed=s.speed} end
  g.emergencyBrake=method.brake=='EMERGENCY' or q.brakeFallback
  if s.speed<=.15 then
   q.results[#q.results+1]={index=q.index,peak=q.peak,startSpeed=q.brakeSpeed or q.peak,seconds=elapsed,distance=distance,
    accel=q.accelResult,turn=q.turnResult,brakeMethod=method.brake,peakTilt=q.brakePeakTilt,fallback=q.brakeFallback,measurement=q.brakeMeasured,
    targetY=measuring and q.y or nil,entry=measuring and q.entry or nil,predictedBrakeDistance=measuring and q.brakePredicted or nil}
   -- Transfer ownership of the completed measurements to the result.
   q.accelResult=nil;q.turnResult=nil;q.brakeMeasured=nil;stage(q,s,'SETTLE')
  end
 elseif q.stage=='SETTLE' then
  m.phase='ALT_HOLD'
  if stopped(s) then q.dwell=q.dwell or s.time else q.dwell=nil end
  if q.dwell and s.time-q.dwell>=3 then
   if q.index<4 then nextLeg(q,s)
   else q.navResults={};q.nav=nil;stage(q,s,'NAV_PREP') end
  end
 elseif q.stage=='NAV_PREP' then
  m.phase='ALT_HOLD';g.emergencyBrake=true
  if stopped(s) then
   local previous=type(q.nav)=='table' and q.nav or {}
   local restartHeading=previous.restartHeading
   local turning=A.finite(restartHeading)
   local heading=turning and restartHeading or s.heading
   local h=math.rad(heading);local displacement=turning and -6 or 6
   q.nav={x=s.x+displacement*math.cos(h),z=s.z-displacement*math.sin(h),originX=s.x,originZ=s.z,heading=heading,started=s.time,restarted=previous.restarted==true or nil}
   stage(q,s,turning and 'NAV_TURN' or 'NAV_CRAB')
  end
 elseif q.stage=='NAV_CRAB' or q.stage=='NAV_TURN' or q.stage=='NAV_FORWARD' then
  m.phase='ALT_HOLD';local n=q.nav
  if not n then return abort('NAV_STATE') end
  local distance=A.norm(n.x-s.x,n.z-s.z)
  if q.stage=='NAV_CRAB' then
   g.x,g.z,g.heading=n.x,n.z,n.heading;g.brakeOnly=false;g.localManeuver=true;g.localTranslation=true;g.precisionDriveLimit=C.localManeuverRPM;g.speedLimit=C.localManeuverSpeed
  elseif q.stage=='NAV_TURN' then
   g.heading=math.deg(math.atan2(n.x-s.x,n.z-s.z));g.alignTurn=true
   if stopped(s) and math.abs(A.angle(g.heading,s.heading))<=1 then n.course=g.heading;stage(q,s,'NAV_FORWARD') end
  else
   g.x,g.z,g.heading=n.x,n.z,n.course or s.heading;g.brakeOnly=false;g.localManeuver=true;g.localTranslation=true;g.precisionDriveLimit=C.localManeuverRPM;g.speedLimit=C.localManeuverSpeed
  end
  if (q.stage~='NAV_TURN' and distance<=.4 and stopped(s)) or s.time-n.started>=180 then
   q.navResults[#q.navResults+1]={method=q.stage=='NAV_CRAB' and 'CRAB' or 'TURN_THEN_FORWARD',seconds=s.time-n.started,error=distance,completed=distance<=.4 and stopped(s),restarted=n.restarted}
   if q.stage=='NAV_CRAB' then
    -- Same 6-block displacement relative to the original heading, reverse direction.
    local h=math.rad(n.heading);q.nav={x=s.x-6*math.cos(h),z=s.z+6*math.sin(h),heading=n.heading,started=s.time};stage(q,s,'NAV_TURN')
   else q.nav=nil;q.heading=s.heading%360;q.verticalX=nil;q.verticalZ=nil;q.y=math.min(C.guardY-15,C.cruiseY+(measuring and 20 or 55));stage(q,s,'UP') end
   g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  end
 elseif q.stage=='UP' or q.stage=='DOWN' then
  m.phase='ALT_HOLD';g.brakeOnly=false;g.x=q.verticalX or s.x;g.z=q.verticalZ or s.z
  q.verticalX,q.verticalZ=g.x,g.z
  local distance=q.y-s.y;local factor=P.factor(s)
  g.climbLimit=math.min(2.5,math.sqrt(2*C.climbBrake*factor*math.max(0,distance)))
  g.descentLimit=math.min(2.5,math.sqrt(2*C.descentBrake*factor*math.max(0,-distance)),V.seaSinkLimit(s))
  if measuring then g.climbLimit,g.descentLimit=V.limits(s,q.y,false) end
  -- Experimental vertical target remains inside the observed corridor.
  if gaps.up<math.max(0,q.y-s.y)+10 or gaps.down<math.max(0,s.y-q.y)+15 then return abort('VERTICAL_ROOM') end
  -- An unreachable altitude is a measured outcome, not a failed mission.
  -- Require sustained near-zero vertical motion AND no meaningful progress.
  local p=q.verticalProgress
  if not p then
   p={startY=s.y,bestY=s.y,anchorY=s.y,progressSince=s.time,peakSpeed=0}
   q.verticalProgress=p
  end
  local direction=q.stage=='UP' and 1 or -1
  if direction*(s.y-p.bestY)>0 then p.bestY=s.y end
  p.peakSpeed=math.max(p.peakSpeed,direction*s.vyWorld)
  if direction*(p.bestY-p.anchorY)>=.5 then
   p.anchorY=p.bestY;p.progressSince=s.time;p.stillSince=nil
  end
  if stopped(s) and math.abs(s.vyWorld)<=.08 then p.stillSince=p.stillSince or s.time else p.stillSince=nil end
  local reached=math.abs(s.y-q.y)<=.5 and stopped(s)
  local plateau=p.stillSince and s.time-p.stillSince>=30 and s.time-p.progressSince>=30
  local expired=s.time-q.stageSince>=240
  if reached or plateau or (expired and stopped(s)) then
   q.verticalResults=q.verticalResults or {}
   q.verticalResults[#q.verticalResults+1]={stage=q.stage,reason=reached and 'TARGET_REACHED' or plateau and 'ALTITUDE_PLATEAU' or 'STAGE_TIMEOUT',
    targetY=q.y,startY=p.startY,bestY=p.bestY,endY=s.y,seconds=s.time-q.stageSince,peakSpeed=p.peakSpeed,
    gasVolume=gas.volume,gasFull=gas.full,pressure=s.pressure,collective=diag and diag.collective,saturated=diag and diag.saturated}
   if q.stage=='UP' then q.y=C.cruiseY-20;stage(q,s,'DOWN')
   elseif measuring then T.returnHome(m,s,'COMPLETE');return nil
   else q.y=C.cruiseY;q.trial=1;q.faultResults={};stage(q,s,'TRIAL_PREP') end
   -- Publish the next target, not a stale climb command, in the new generation.
   g=goal(s,q);g.heading=s.heading;g.rotationBlocked=true
  elseif expired then return abort('VERTICAL_TIMEOUT_NOT_SETTLED')
  end

 end
 if measuring and g.measurementStage~=q.stage then
  g=goal(s,q);g.y=s.y;g.heading=s.heading;g.rotationBlocked=true
 end
 m.message='TEST '..q.stage..' '..(q.yawTrial and ('SVÄNG '..q.yawTrial..'/'..#yawCases) or q.trial and (q.trial..'/'..#trials) or (q.index..'/4'))..(q.prepBlocker and (' '..q.prepBlocker) or '')
 return g
end
return T
