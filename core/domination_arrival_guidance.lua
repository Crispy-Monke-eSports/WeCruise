-- Arrival sequencing: assessment, reapproach, descent permission and completion dwell.
-- Mission state is owned by Flight Manager; this module mutates only its supplied draft.
local A=require('domination_math');local C=require('domination_config')
local finite,clamp=A.finite,A.clamp
local V=require('domination_vertical');local P=require('domination_performance');local R=require('domination_radar');local L=require('domination_arrival')
local G={}
local function profile(s,g,arrival)
 g.climbLimit,g.descentLimit=V.limits(s,g.y,arrival);g.vlimit=math.max(g.climbLimit,g.descentLimit);return g
end
function G.waitDecision(m,s,a)
 if a.requiresCaptain then
  local radarTime=a.radarTime
  if not m.arrivalConflictRadarTime or not finite(radarTime) or radarTime<m.arrivalConflictRadarTime or radarTime-m.arrivalConflictRadarTime>1.01 then
   m.arrivalConflictSince=s.time
  end
  m.arrivalConflictSince=m.arrivalConflictSince or s.time
  m.arrivalConflictRadarTime=radarTime
 else m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil end
 local confirmed=a.requiresCaptain and finite(a.radarTime) and a.radarTime-m.arrivalConflictSince>=C.arrivalConflictDwell
 if confirmed and not m.arrivalDecisionId then
  m.arrivalDecisionSerial=(m.arrivalDecisionSerial or 0)+1
  m.arrivalDecisionId=(m.flightId or 'flight')..':'..m.arrivalDecisionSerial
 end
 if not confirmed then m.arrivalDecisionId=nil end
 m.phase=confirmed and 'WAIT_CAPTAIN_DECISION' or 'ALIGN';m.arrivalAssessment=a;m.arrivalBlocker=a.reason
 m.message=(confirmed and 'Arrival needs captain decision: ' or 'Holding for automatic arrival reassessment: ')..a.reason
 m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.arrivalY=nil;m.arrivalCommandY=nil;m.arrivalCommandTime=nil
 m.waitHoldY=m.waitHoldY or math.min(C.guardY,s.y+math.max(0,-s.vyWorld)*2)
 return {x=s.x,z=s.z,y=math.max(s.y,m.waitHoldY),heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
end
function G.step(M,m,s,g,d,dist,radar,ground,floor,target,seaLimited,validTarget,gap,parked,centerOK,centerReason)
 local function atHeight(tolerance)
  return validTarget and s.y>=floor and math.abs(gap)<=tolerance
 end
 g.arrivalX,g.arrivalZ,g.arrivalHeading=d.x,d.z,m.arrivalHeading
 local headingError=math.abs(A.angle(m.arrivalHeading,s.heading))
 local headingOK=math.abs(A.angle(m.arrivalHeading,s.heading))<=C.arrivalHeadingTolerance and math.abs(s.yawRate)<=C.arrivalYawRate
 local poseOK=validTarget and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
 if not parked then
  local gaps=R.clearances(s)
  local reposition=dist>C.arrivalPrecisionDistance
  local large=reposition or headingError>C.arrivalPrecisionHeading
  local correction=m.arrivalCorrectionY and dist>C.arrivalCorrectionExit or dist>C.arrivalCorrectionEnter
  local localGap=gaps.localDown or gaps.down
  local fineBlocked=correction and finite(localGap) and localGap<C.arrivalPrecisionGap
  if m.arrivalRecoveryY or (ground and gaps.ready and gaps.down and
      ((gaps.down<C.takeoffClearance and large) or fineBlocked)) then
   if not m.arrivalRecoveryY then m.arrivalRecoveryY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1)) end
   m.phase='ALIGN';m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.holdY=nil;m.arrivalCorrectionY=nil
   if ground and gaps.ready and gaps.down and gaps.down>=C.takeoffClearance and math.abs(s.vyWorld)<=C.arrivalAlignVertical then
    m.arrivalRecoveryY=nil
    if reposition then m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1));m.alignSince=nil;m.aligned=false end
   else
    g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=math.max(s.y,m.arrivalRecoveryY);g.brakeOnly=true;g.rotationBlocked=true;g.arrivalRecovery=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
    m.arrivalBlocker='MANEUVER_HEIGHT';m.message='Climbing vertically for safe arrival corrections';return g
   end
   if m.arrivalReposition then
    g.heading=s.heading;g.x,g.z=s.x,s.z;g.y=math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1);g.brakeOnly=true;g.rotationBlocked=true;g.arrivalRecovery=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
    m.message='Reapproaching arrival position';return g
   end
  elseif ground and reposition and gaps.ready and gaps.down and gaps.down>=C.takeoffClearance then
   m.phase='REALIGN';m.arrivalReposition=true;m.arrivalRepositionY=math.min(C.guardY,math.max(s.y,radar.surfaceRefY+C.takeoffClearance+1));m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil;m.alignSince=nil;m.aligned=false
   g.x,g.z,g.heading=s.x,s.z,s.heading;g.y=s.y;g.brakeOnly=true;g.rotationBlocked=true;g.descentLimit=0;g.climbLimit=.35;g.vlimit=.35
   m.message='Reapproaching arrival position';return g
  end
 end
 if headingOK and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2 then
  local a=L.assess(s,d,m.arrivalHeading,s.time);m.arrivalAssessment=a
  if a.assessmentStatus~='SAFE' then
   if parked then
    m.arrivalAligned=false;m.arrivalAlignSince=nil;m.dwell=nil
    m.arrivalBlocker=a.reason;m.message='Parked arrival - waiting for safe observations'
    m.arrivalDecisionId=nil;m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil
    return {x=s.x,z=s.z,y=math.max(s.y,floor),heading=s.heading,brakeOnly=true,rotationBlocked=true,descentLimit=0,climbLimit=.35,vlimit=.35}
   end
   return G.waitDecision(m,s,a)
  end
  m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil;m.waitHoldY=nil;m.arrivalDecisionId=nil
  local rawY=a.approvedArrivalY
  if not a.seaLimited and not (a.hoverReference=='SEA_LEVEL' and rawY<=floor+1e-6) then rawY=math.min(M.guard,rawY+C.arrivalControlMargin) end
  local dt=m.arrivalCommandTime and clamp(s.time-m.arrivalCommandTime,0,1) or 0
  target=math.max(rawY,(m.arrivalCommandY or rawY)-C.arrivalTargetLowerRate*dt)
  m.arrivalCommandY=target;m.arrivalCommandTime=s.time
  a.commandedArrivalY=target;a.commandedCenterClearance=d.clearance+target-a.requestedArrivalY
  seaLimited=a.seaLimited==true
  gap=s.y-target;validTarget=target<=M.guard and target>=floor
  poseOK=validTarget and dist<=1 and s.speed<=C.arrivalAlignSpeed and s.tilt<=2
  centerOK,centerReason=R.arrivalEvidence(s,a.commandedCenterClearance,M.clearanceTolerance,false,d.clearance)
 else m.arrivalConflictSince=nil;m.arrivalConflictRadarTime=nil end
 g.arrivalPrecision=ground and dist<=C.arrivalPrecisionDistance and headingError<=C.arrivalPrecisionHeading
 if not parked and g.arrivalPrecision and headingOK and poseOK and m.arrivalAssessment and m.arrivalAssessment.assessmentStatus=='SAFE' then
  if dist>C.arrivalCorrectionEnter and (m.arrivalAligned or m.phase=='DESCEND' or m.phase=='ALIGN') then
   m.arrivalCorrectionY=m.arrivalCorrectionY or math.max(target,s.y)
  end
  if m.arrivalCorrectionY and dist<=C.arrivalCorrectionExit and s.speed<=C.arrivalCorrectionSettleSpeed and math.abs(s.vyWorld)<=C.arrivalAlignVertical then m.arrivalCorrectionY=nil end
  if m.arrivalCorrectionY then
   if s.y>target+3 and math.abs(s.vyWorld)<=C.arrivalAlignVertical then
    m.arrivalAlignSince=m.arrivalAlignSince or s.time
    if m.arrivalAligned or s.time-m.arrivalAlignSince>=C.arrivalAlignDwell then
     local combined={};for k,value in pairs(g) do combined[k]=value end
     combined.y=target+2;combined.arrivalRequestedY=target;combined.arrivalClearance=d.clearance
     combined.arrivalAligned=true;combined.arrivalCorrection=true;combined.verticalCoordinated=true
     profile(s,combined,true);combined.descentLimit=math.min(.12,combined.descentLimit)
     local safe=V.protect(s,combined)
     if safe.arrivalAligned and not safe.radarHold and not safe.noTranslate and safe.descentLimit>0 then
      m.phase='DESCEND';m.arrivalAligned=true;m.arrivalY=target;m.arrivalCorrectionY=s.y;m.dwell=nil
      m.arrivalBlocker='POSITION_AND_DESCENT';m.message='Coordinated arrival';return combined
     end
    end
   end
   m.arrivalCorrectionY=math.max(target,math.min(s.y,m.arrivalCorrectionY))
   m.phase='ALIGN';m.arrivalAligned=false;if s.y<=target+3 or math.abs(s.vyWorld)>C.arrivalAlignVertical then m.arrivalAlignSince=nil end;m.dwell=nil;m.holdY=nil
   g.y=math.max(floor,target,m.arrivalCorrectionY);g.climbLimit=.35;g.descentLimit=0;g.vlimit=.35
   g.alignmentHold=true;g.arrivalCorrection=true;g.arrivalAligned=false
   m.arrivalBlocker='POSITION_CORRECTION';m.message='Precision correction at arrival height';return g
  end
 else m.arrivalCorrectionY=nil end
 if m.phase=='ARRIVED' and m.arrivalAligned and headingOK and poseOK and atHeight(0.6) and centerOK
  and m.arrivalAssessment and finite(m.arrivalAssessment.observedHullClearance) and m.arrivalAssessment.observedHullClearance>=C.arrivalHullClearance-1e-6 then
  m.arrivalY=target;g.y=target;g.vlimit=C.arrivalHoldLimit;g.climbLimit=C.arrivalHoldLimit;g.descentLimit=math.min(C.arrivalHoldLimit,C.descentFinal);g.arrivalAligned=true;g.arrivalClearance=d.clearance;g.arrivalRequestedY=target
  m.message=seaLimited and 'Holding arrival at sea-level limit' or 'Holding arrival position';return g
 end
 if not headingOK or not poseOK then m.arrivalAligned=false;m.arrivalAlignSince=nil end
 if not m.arrivalAligned and headingOK and poseOK and math.abs(s.vyWorld)<=C.arrivalAlignVertical then
  m.arrivalAlignSince=m.arrivalAlignSince or s.time
  if s.time-m.arrivalAlignSince>=C.arrivalAlignDwell then m.arrivalAligned=true end
 elseif not m.arrivalAligned then m.arrivalAlignSince=nil end
 if not m.arrivalAligned then
  m.phase='ALIGN';m.dwell=nil
  m.holdY=m.holdY or (s.y+math.max(0,-s.vyWorld)*2)
  g.y=clamp(math.max(m.holdY,s.y),C.minY,C.guardY);g.vlimit=0.35;g.climbLimit=0.35;g.descentLimit=0
  g.alignmentHold=true
  local gaps=R.clearances(s)
  if gaps.ready and finite(gaps.down) and s.y>m.holdY and gaps.down>=C.takeoffClearance+(s.y-m.holdY) then
   g.y=clamp(math.max(m.holdY,floor),C.minY,C.guardY);g.descentLimit=C.descentNear
  end
  g.travel=false;g.alignTurn=ground and radar.clearance>=C.takeoffClearance and not g.arrivalPrecision or false
  g.arrivalAligned=false
  local transitY=ground and validTarget and math.max(radar.surfaceRefY+C.dynamicCruiseBuffer,
   floor+C.dynamicCruiseBuffer,target+C.maneuverMinClearance) or nil
  local turnDescent=not parked and not m.testFlight and not m.avoid and not m.avoidBlocked
   and not m.arrivalRecoveryY and not m.arrivalReposition and dist<=1
   and s.speed<=.3 and s.tilt<2 and transitY and s.y>transitY+1
   and gaps.ready and gaps.radius and finite(gaps.up) and gaps.up>10
   and finite(gaps.down) and gaps.down>=s.y-transitY+C.maneuverMinClearance
   and (g.alignTurn or m.turnDescent or headingError>C.arrivalHeadingTolerance and math.abs(s.vyWorld)<=C.arrivalAlignVertical)
  if turnDescent then
   for _,n in ipairs({'fore','aft','port','starboard'}) do
    if not finite(gaps[n]) or gaps[n]<gaps.radius+10 then turnDescent=false;break end
   end
  end
  if turnDescent then
   m.turnDescent=true;m.turnTransitY=math.max(transitY,m.turnTransitY or transitY)
   m.holdY=m.turnTransitY;g.y=m.turnTransitY;g.transitDescent=true
   profile(s,g,false);g.verticalCoordinated=true
  elseif m.turnDescent then
   m.turnDescent=nil;m.turnTransitY=nil;m.holdY=math.max(s.y,floor);g.y=m.holdY;g.descentLimit=0
  end
  m.arrivalBlocker=not validTarget and 'RADAR' or not headingOK and 'HEADING/YAW' or dist>1 and 'POSITION' or s.speed>C.arrivalAlignSpeed and 'HORIZONTAL_SPEED' or s.tilt>2 and 'TILT' or math.abs(s.vyWorld)>C.arrivalAlignVertical and 'VERTICAL_SPEED' or 'ALIGN_DWELL'
  m.message=not validTarget and 'Waiting for valid terrain radar' or not headingOK and 'Aligning final heading - descent inhibited' or 'Holding for stable arrival alignment'
  return g
 end
 m.turnDescent=nil;m.turnTransitY=nil
 m.phase,m.message='DESCEND',seaLimited and 'Controlled arrival - sea-level limit' or 'Controlled arrival';m.holdY=nil;m.arrivalY=target
 g.y=target;g.arrivalAligned=true;g.arrivalClearance=d.clearance;g.arrivalRequestedY=target
 profile(s,g,true)
 g.climbLimit=math.min(g.climbLimit,C.descentNear)
 g.vlimit=math.max(g.climbLimit,g.descentLimit)
 local localGap=m.arrivalAssessment and m.arrivalAssessment.observedHullClearance
 local measuredOK=finite(localGap) and localGap>=C.arrivalHullClearance-1e-6
 local strictVertical=math.abs(s.vyWorld)<=.06
 local verticalSettled=strictVertical or m.dwell and math.abs(s.vyWorld)<=C.arrivalHoldLimit
 local settled=atHeight(M.clearanceTolerance) and measuredOK and centerOK
  and verticalSettled and dist<=0.35 and s.speed<=0.10 and math.abs(A.angle(m.arrivalHeading,s.heading))<=1.5
  and math.abs(s.yawRate)<=0.25 and s.tilt<=C.arrivalTilt and math.abs(s.pitchRate)<=C.arrivalRate and math.abs(s.rollRate)<=C.arrivalRate
 m.arrivalBlocker=not atHeight(M.clearanceTolerance) and 'HEIGHT' or not measuredOK and 'RADAR_MEASURED' or not centerOK and centerReason or not verticalSettled and 'VERTICAL_SPEED' or dist>.35 and 'POSITION' or s.speed>.10 and 'HORIZONTAL_SPEED' or math.abs(s.yawRate)>.25 and 'YAW_RATE' or (s.tilt>C.arrivalTilt or math.abs(s.pitchRate)>C.arrivalRate or math.abs(s.rollRate)>C.arrivalRate) and 'ATTITUDE' or 'ARRIVAL_DWELL'
 m.dwell=settled and (m.dwell or s.time) or nil
 if atHeight(M.clearanceTolerance) and not centerOK then
  m.message='Arrival not confirmed - '..tostring(centerReason)
 end
 if m.dwell and strictVertical and s.time-m.dwell>=C.arrivalVerifiedDwell then m.phase,m.message='ARRIVED',seaLimited and 'Holding arrival at sea-level limit' or 'Holding arrival position' end
 return g
end
return G
