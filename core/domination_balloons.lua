-- Geometry-specific zone map from the 42-burner survey. MID_A forward, MID_B aft.
-- Both middle chambers have independent targets when gasIndependentZones is enabled.
local A=require('domination_math');local C=require('domination_config');local V=require('domination_vertical')
local Z={order=C.burnerZoneOrder,zones={},lookup={}}
local function group(key,cap,suffixes)
 local g={capacity=cap,names={}};Z.zones[key]=g
 for _,suffix in ipairs(suffixes) do local n='ship_hot_air_burner_'..suffix;g.names[#g.names+1]=n;Z.lookup[n]=key end
end
for _,key in ipairs(Z.order) do local spec=assert(C.burnerZones[key],'Missing burner zone '..key);group(key,spec.capacity,spec.suffixes) end
Z.capacity=C.burnerCapacity
-- Geometry and effective buoyancy calibration are different quantities.
-- Retain the proven control coefficient until a better physical fit exists.
local centers=C.balloonCentroids
local endLever=centers.FORE[3]-centers.AFT[3]
Z.geometricLever=(centers.MID_A[3]-centers.MID_B[3])/endLever
-- Fresh per-chamber raw lift/volume establishes the relative effectiveness
-- of the two pairs. The geometric arm alone is not a measured force.
function Z.effectiveLever(state,previous,dt)
 local fallback=C.gasMidLever or Z.geometricLever
 local coefficients={};local valid=not state.degraded and not state.fault
 for _,key in ipairs(Z.order) do
  local z=state.zones[key]
  if not z or not A.finite(z.volume) or z.volume<100 or not A.finite(z.lift) or z.lift<=0 then valid=false;break end
  coefficients[key]=z.lift/z.volume
 end
 local target=fallback
 if valid then
  local ratio=(coefficients.MID_A+coefficients.MID_B)/(coefficients.FORE+coefficients.AFT)
  -- Pair agreement is essential; individual/partial burner reads must not
  -- silently become a new physical coefficient.
  valid=math.abs(coefficients.FORE-coefficients.AFT)<=.1*math.max(coefficients.FORE,coefficients.AFT)
   and math.abs(coefficients.MID_A-coefficients.MID_B)<=.1*math.max(coefficients.MID_A,coefficients.MID_B)
   and ratio>=.75 and ratio<=1.25
  if valid then target=Z.geometricLever*ratio end
 end
 local old=previous and previous.effectiveLever
 if not A.finite(old) then old=fallback end
 return A.clamp(A.slew(old,target,.02,dt),.05,.95),valid and 'MEASURED_LIFT_GEOMETRY' or 'FALLBACK'
end
function Z.moments(volumes,s,lever)
 local com=require('domination_mixer').localCOM(s)
 if not com then return nil end
 local moment,volume=0,0
 for _,key in ipairs(Z.order) do local v=volumes[key];if not A.finite(v) then return nil end
  moment=moment-v*(centers[key][3]-com[3]);volume=volume+v
 end
 return {volume=volume,pitchVolumeMoment=moment,geometricLever=Z.geometricLever,effectiveLever=lever or C.gasMidLever or Z.geometricLever,units='m3*block (not force moment)'}
end

-- Legacy equal fractional fill baseline; transfer volume from one end to the other.
-- At high fill the available trim shrinks naturally; attitude always owns the fast mixer.
function Z.allocate(total,trim,reserve)
 total=A.clamp(total,0,Z.capacity)
 local v=total*5147/Z.capacity;local mid=total*1603/Z.capacity
 local cut=0
 -- Only remove volume when upper headroom is the limiting factor. MID remains unchanged.
 if reserve and reserve>0 then
  cut=math.min(reserve,math.max(0,math.min(math.abs(trim),C.gasPitchMax)-(5147-v)),math.max(0,v-2573.5))
  v=v-cut
 end
 local room=math.min(v,5147-v,C.gasPitchMax)
 local bias=A.clamp(trim,-room,room)
 return {FORE=v-bias,MID_A=mid,MID_B=mid,AFT=v+bias},bias,2*cut
end
-- Four longitudinal chambers, two pitch-transfer pairs. The equivalent trim is
-- endTransfer + middleLever * middleTransfer, measured in end-pair m3.
-- At a given total and trim, solve a bounded one-dimensional allocation:
-- e = trim - lever*m. Both pairs preserve volume unless reserve is authorized.
-- Reserve is the existing per-side budget, SHARED by the two pairs (not doubled).
-- Prefer no lift sacrifice; when necessary use only bounded, above-half headroom.
function Z.allocateIndependent(total,trim,reserve,effectiveLever)
 total=A.clamp(total,0,Z.capacity)
 local endCap,midCap=Z.zones.FORE.capacity,Z.zones.MID_A.capacity
 local e0,m0=total*endCap/Z.capacity,total*midCap/Z.capacity
 local lever=A.clamp(effectiveLever or C.gasMidLever or Z.geometricLever,0.05,0.95)
 local maxEnd,maxMid=C.gasPitchMax,A.clamp(C.gasMidTrimMax or 250,0,midCap/2)
 local er=math.min(e0,endCap-e0,maxEnd);local mr=math.min(m0,midCap-m0,maxMid)
 local em=er+math.min(math.max(0,e0-endCap/2),maxEnd-er)
 local mm=mr+math.min(math.max(0,m0-midCap/2),maxMid-mr)
 local t=math.min(math.abs(trim),maxEnd);local sign=trim<0 and -1 or 1
 local budget=A.clamp(reserve or 0,0,C.gasReservePerEnd)
 -- The sum of positive headroom deficits may not exceed budget. Its three
 -- linear inequalities intersect with per-pair headroom and nonnegativity.
 local function interval(q,b)
  local lo=math.max(0,(q-em)/lever,(q-er-b)/lever)
  local hi=math.min(mm,q/lever,mr+b,(b+er+mr-q)/(1-lever))
  return lo,hi
 end
 local lo,hi=interval(t,0)
 if lo>hi then
  lo,hi=interval(t,budget)
  if lo>hi then
   local low,high=0,t
   for _=1,36 do local q=(low+high)/2;local l,h=interval(q,budget);if l<=h then low=q else high=q end end
   t=low;lo,hi=interval(t,budget)
  end
 end
 local m=A.clamp(t*A.clamp(C.gasMidShare or .30,0,1),lo,hi)
 local e=math.max(0,t-lever*m)
 local ce,cm=math.max(0,e-er),math.max(0,m-mr)
 e,m=e*sign,m*sign
 return {FORE=e0-ce-e,MID_A=m0-cm-m,MID_B=m0-cm+m,AFT=e0-ce+e},e+lever*m,2*(ce+cm),e,m,ce,cm
end
-- Exact integer distribution, with at most 1 m3 difference within a chamber.
function Z.targets(key,volume)
 local g=Z.zones[key];local n=#g.names;local total=A.clamp(A.round(volume),0,math.min(g.capacity,n*C.gasMax))
 local base=math.floor(total/n);local extra=total-base*n;local out={}
 for i,name in ipairs(g.names) do out[name]=base+(i<=extra and 1 or 0) end
 return out
end
-- Round the four setpoints together so a pitch-only redistribution cannot
-- introduce a one- or two-m3 collective error on every control iteration.
function Z.roundZones(volumes)
 local out,rank,total,base={},{},0,0
 for i,key in ipairs(Z.order) do
  local v=A.clamp(volumes[key],0,Z.zones[key].capacity)
  local b=math.floor(v);out[key]=b;total=total+v;base=base+b
  rank[#rank+1]={key=key,remainder=v-b,index=i}
 end
 table.sort(rank,function(a,b) if a.remainder==b.remainder then return a.index<b.index end;return a.remainder>b.remainder end)
 local extra=A.round(total)-base
 for _,r in ipairs(rank) do
  if extra>0 and out[r.key]<Z.zones[r.key].capacity then out[r.key]=out[r.key]+1;extra=extra-1 end
 end
 return out
end
-- Near departure height, let the fast lift loop correct height and the slow
-- gas loop unload the sustained collective demand instead of chasing every
-- small vertical oscillation with delayed balloon volume changes.
function Z.departureGasStep(s,g,diag,previous,dt,step,projected)
 if not g.departureSettling or g.radarClimbBlocked or g.radarDescentBlocked or g.seaRecovery
  or not diag or not A.finite(diag.collective) or diag.saturated or diag.severe or s.tilt>=2
  or not A.finite(s.pressure) or s.pressure<C.gasPressureMin or math.abs(s.vyWorld)>.25
  or math.abs(s.y-g.y)>C.departAltitudeTolerance then return step,nil end
 local effort=diag.collective-C.liftNeutral
 local filtered=previous or effort
 filtered=filtered+(effort-filtered)*dt/(5+dt)
 local trim=12*filtered
 -- Do not trim lift in a direction that would worsen predicted altitude error.
 if projected>g.y+C.departAltitudeTolerance then trim=math.min(0,trim)
 elseif projected<g.y-C.departAltitudeTolerance then trim=math.max(0,trim) end
 return trim,filtered
end
-- One qualification contract for the live gas worker. Legacy offline fixtures
-- without a generation are not treated as live authority.
function Z.validDiag(diag,s,g,generation,now)
 if not diag or not s or not g or not A.finite(diag.controlTime) or not A.finite(now)
  or now<diag.controlTime or now-diag.controlTime>C.gasControlMaxAge
  or (generation~=nil and diag.generation~=generation) or not A.finite(diag.goalY)
  or math.abs(diag.goalY-g.y)>C.gasGoalMatchTolerance then return nil end
 local mode=g.arrivalAligned and 'ARRIVAL' or g.alignmentHold and 'ALIGN_HOLD' or 'OTHER'
 if diag.verticalMode~=mode then return nil end
 return diag
end
-- Slow outer loop: collective lift plus independently allocated pitch trim.
function Z.plan(state,s,g,diag,previous,dt)
 if g then g=V.protect(s,g) end
 local mode=g and g.testActuation and require('domination_test_flight').gasMode(g.testActuation)
 if mode=='HOLD' then return nil,previous or {} end
 if mode=='DRAIN' or mode=='FILL' then
  local targets={};local total=0
  for _,key in ipairs(Z.order) do
   local amount=mode=='FILL' and Z.zones[key].capacity or 0
   for name,value in pairs(Z.targets(key,amount)) do targets[name]=value;total=total+value end
  end
  return targets,{testActuation=g.testActuation,total=total,allocatedTotal=total}
 end -- never integrate a stale target below the sea floor
 local p=previous or {};local total=state.totalTarget
 local independent=C.gasIndependentZones==true
 local lever,leverQuality=Z.effectiveLever(state,p,dt)
 local allocate=independent and function(total,trim,reserve)return Z.allocateIndependent(total,trim,reserve,lever)end or Z.allocate
 -- Integrate the nominal lift request, not the intentionally withheld trim volume.
 if g and g.fullCruise and p.total and ((p.reserveCut or 0)>0 or p.recoverReserve) then total=p.total end
 if not total then return nil,p end
 if not g or not g.y then return nil,p end
 local desired=V.goal(s,g)
 local mode=g.arrivalAligned and 'ARRIVAL' or g.alignmentHold and 'ALIGN_HOLD' or 'OTHER'
 local freshDiag=diag and A.finite(diag.controlTime) and s.time>=diag.controlTime and s.time-diag.controlTime<=C.gasControlMaxAge
 local sameGoal=freshDiag and A.finite(diag.goalY) and math.abs(diag.goalY-g.y)<=C.gasGoalMatchTolerance and (diag.verticalMode==nil or diag.verticalMode==mode)
 local recentArrival=mode~='OTHER' and diag and diag.verticalMode==mode
  and A.finite(diag.controlTime) and s.time>=diag.controlTime and s.time-diag.controlTime<=C.gasControlMaxAge
  and A.finite(diag.goalY) and math.abs(diag.goalY-g.y)<=C.gasGoalMatchTolerance
 local waitFastRamp=mode=='ARRIVAL' and g.arrivalRequestedY and not (recentArrival and A.finite(diag.desiredV))
 if diag and (sameGoal or recentArrival) and A.finite(diag.desiredV) and not waitFastRamp then
  -- Small radar target changes must not bypass the fast loop's acceleration
  -- ramp; preserve the newest safety cap and reject stale mode changes.
  desired=desired>=0 and A.clamp(diag.desiredV,0,desired) or A.clamp(diag.desiredV,desired,0)
 end
 if waitFastRamp then desired=math.max(0,desired) end
 local error=desired-s.vyWorld
 -- Anticipate overshoot even when a full balloon has a long fill/empty time.
 local projected=s.y+s.vyWorld*(s.vyWorld<0 and C.gasSinkLookahead or C.ceilingBrake)
 if s.vyWorld>0 and projected>g.y then error=math.min(error,-C.altitudeKp*(projected-g.y)) end
 if s.vyWorld<0 and projected<g.y then error=math.max(error,C.altitudeKp*(g.y-projected)) end
 local pressure=math.max(s.pressure or C.pressureReference,C.gasPressureMin)
 local step=math.abs(error)>C.gasDeadband and C.gasKp*error/pressure or 0
 local cruiseFine=mode=='OTHER' and g.cruiseAltitudeHold and freshDiag and (diag.verticalMode==nil or diag.verticalMode=='OTHER')
  and A.finite(diag.goalY) and math.abs(diag.goalY-g.y)<=C.gasGoalMatchTolerance
 local matchingDiag=sameGoal or recentArrival or cruiseFine
 -- Explicitly timestamped diagnostics that fail qualification may not feed
 -- the other trim paths either (including replay of live inputs).
 if diag and diag.controlTime~=nil and not matchingDiag then diag=nil end
 -- Realized RPM alone is not lift demand: clipping can hide unmet lift.
 local shortfall=diag and (diag.collectiveShortfall or (A.finite(diag.requestedCollective) and A.finite(diag.collective) and diag.requestedCollective-diag.collective))
 local liftLimited=diag and (diag.saturated or A.finite(shortfall) and shortfall>.65) or false
 local needsLift=liftLimited and (error>.03 or s.y<g.y-.15 and s.vyWorld<=.05)
 local protectLift=needsLift or (s.y<g.y-.15 and s.vyWorld<-.05 and not g.transitDescent and not g.arrivalAligned)
 if matchingDiag and A.finite(diag.collective) and math.abs(error)<=0.15 then step=step+12*(diag.collective-C.liftNeutral) end
 local arrivalGasHold=V.arrivalGasHold(s,g)
 local fineSettling=not arrivalGasHold and (g.alignmentHold or (g.arrivalAligned and g.arrivalRequestedY) or cruiseFine)
  and not g.radarDescentBlocked and not g.radarClimbBlocked and not g.seaRecovery and not g.recovery
  and (sameGoal or recentArrival or cruiseFine) and A.finite(diag.collective) and not diag.saturated and not diag.severe
  and math.abs(g.y-s.y)<=C.gasFineAltitudeBand+(p.fineSettling and p.fineMode==mode and .25 or 0)
  and math.abs(s.vyWorld)<=C.gasFineSpeedBand+(p.fineSettling and p.fineMode==mode and .05 or 0)
 if fineSettling then
  -- The fast lift motors control velocity. Avoid pumping hundreds of
  -- cubic meters per second in response to every small settling oscillation.
  local effort=diag.collective-C.liftNeutral
  -- Average collective only in the fine regime; reset on entry from a
  -- different flight mode. Avoid chasing quantization and fast-loop noise.
  local filtered=p.fineSettling and p.fineMode==mode and A.finite(p.fineEffort) and p.fineEffort or effort
  filtered=filtered+(effort-filtered)*dt/(4+dt)
  step=A.clamp(C.gasFineCollectiveGain*filtered,-C.gasFineRate,C.gasFineRate)
  if math.abs(filtered)<.5 then step=0 end
  -- Limit fine-hover target lead while the measured buoyancy catches up.
  local measured=0
  for _,key in ipairs(Z.order) do
   local zone=state.zones[key];local vol=zone and zone.volume
   if not A.finite(vol) then measured=nil;break end
   measured=measured+vol
  end
  if measured and not state.degraded and mode=='ARRIVAL' then
   local lead=C.gasFineRate*C.gasInterval
   if step>0 then step=math.min(step,math.max(0,measured+lead-total)/dt)
   elseif step<0 then step=math.max(step,-math.max(0,total-measured+lead)/dt) end
  end
  p={};for key,value in pairs(previous or {}) do p[key]=value end
  p.fineEffort=filtered
 end
 local departureEffort;step,departureEffort=Z.departureGasStep(s,g,diag,p.departureEffort,dt,step,projected)
 if diag and diag.saturated and step>0 and (error<=.1 or s.tilt>=2) then step=0 end
 -- Do not command a further gas reduction while sinking inside the floor's braking envelope.
 local sink=math.max(0,-s.vyWorld)
 local permitted=math.max(0,-desired)
 local protectedY=g.arrivalApprovedY or g.y
 local _,stopping=V.stopping(s,s.y-math.max(V.floorY(s),protectedY),false,C.seaBrakeDelay+C.gasInterval)
 local verticalBrake=sink>.12 and (g.recoveryFillOnly or (g.arrivalAligned and stopping) or sink>math.max(.5,permitted+.15) or g.radarDescentBlocked or g.arrivalBraking or V.seaSinkLimit(s)==0 or (g.arrivalAligned and projected<=g.y))
 if waitFastRamp or verticalBrake or g.recoveryFillOnly or arrivalGasHold then step=math.max(0,step) end
 if g.radarClimbBlocked then step=math.min(0,step) end
 -- Reinflate before the altitude target is reached. A high collective or
 -- actual overspeed is evidence of missing lift, even if the commanded
 -- gas target has already started rising. Never deflate during this episode.
 if verticalBrake and not g.radarClimbBlocked then
  step=math.max(step,C.gasBrakeMinStep, C.gasKp*math.max(0,sink-permitted)/pressure)
  if diag and diag.collective and diag.collective>=C.gasBrakeCollective then
   step=math.max(step,C.gasBrakeRise*.6)
  end
 end
 -- If the ship is still sinking below the approved height, cancel
 -- pending venting and support the fast lift motors even at a slow sink.
 -- An obstructed climb still forbids adding buoyancy.
 local restoringClearance=g.arrivalClearanceRecovery and s.vyWorld<=0 and not g.radarClimbBlocked
 if restoringClearance then step=math.max(step,C.gasBrakeMinStep) end
 local rise=verticalBrake and C.gasBrakeRise or C.gasRise
 -- The observed volume follows the target slowly. During final descent
 -- don't keep venting several gas cycles ahead of the actual fill.
 local volume
 local landing=g.arrivalAligned and g.arrivalRequestedY and desired<0
 if (landing or g.recoveryArrestOnly) and not state.degraded then
  volume=0
  for _,key in ipairs(Z.order) do
   local v=state.zones[key] and state.zones[key].volume
   if not A.finite(v) or v<0 or v>Z.zones[key].capacity+.1 then volume=nil;break end
   volume=volume+v
  end
 end
 local descentLagLimited,arrestFillLimited
 if landing and step<0 and volume then
  local headroom=math.max(0,total-volume+C.gasFall*C.gasInterval)
  if -step*dt>headroom then step=-headroom/dt;descentLagLimited=true end
 elseif g.recoveryArrestOnly and step>0 and volume and recentArrival
  and A.finite(diag.collective) and diag.collective<C.gasBrakeCollective and not diag.saturated and not diag.severe then
  -- With measured fast lift in reserve, arresting a mild sink can cancel
  -- pending venting without adding net gas above the observed fill.
  local headroom=math.max(0,volume-total)
  if step*dt>headroom then step=headroom/dt;arrestFillLimited=true end
 end
 -- Fast lift motors own velocity. Gas is slow collective offload during
 -- ordinary flight, not a second high-gain velocity regulator. Keep the
 -- explicit emergency and takeoff paths separate.
 local coordinated=(g.transitDescent or g.cruiseAltitudeHold or g.alignmentHold or g.arrivalAligned)
  and not g.departureSettling and not g.testStage and not g.recoveryHold and not g.seaRecovery
 local offload=p.offloadEffort
 if coordinated and not fineSettling and not verticalBrake and not arrivalGasHold and not restoringClearance then
  step=0
  if matchingDiag and diag and A.finite(diag.collective) and not diag.severe and not diag.saturated and not waitFastRamp then
   local effort=diag.collective-C.liftNeutral
   offload=A.finite(offload) and offload or 0
   offload=offload+(effort-offload)*dt/(C.gasOffloadTau+dt)
   step=A.clamp(C.gasFineCollectiveGain*offload,-C.gasOffloadRate,C.gasOffloadRate)
   if math.abs(offload)<.5 then step=0 end
   -- Do not unload lift when already sinking faster than the shared
   -- reference, or add lift during excessive ascent.
   if s.vyWorld<desired-.10 then step=math.max(0,step) end
   if s.vyWorld>desired+.10 then step=math.min(0,step) end
  end
 elseif not coordinated then offload=nil end
 if protectLift then
  -- Cancel negative offload and pending vent demand; support unmet lift.
  offload=math.max(0,offload or 0)
  local measured=0
  for _,key in ipairs(Z.order) do local z=state.zones[key];if not z or not A.finite(z.volume) then measured=nil;break end;measured=measured+z.volume end
  step=math.max(0,step)
  if needsLift and not g.radarClimbBlocked then
   step=math.max(step,math.min(C.gasOffloadRate,C.gasFineCollectiveGain*math.max(1,A.finite(shortfall) and shortfall or 0)))
  end
  if measured and not state.degraded and not g.radarClimbBlocked then step=math.max(step,math.min(C.gasOffloadRate,math.max(0,measured-total)/dt)) end
 end
 if coordinated or g.recoveryArrestOnly or protectLift then
  local measured=0
  for _,key in ipairs(Z.order) do local z=state.zones[key];if not z or not A.finite(z.volume) then measured=nil;break end;measured=measured+z.volume end
  if measured and not state.degraded then
   local lead=C.gasOffloadLead
   if step<0 then step=math.max(step,-math.max(0,total-measured+lead)/dt)
   elseif step>0 and not restoringClearance and not (verticalBrake and not g.recoveryArrestOnly
    and (sink>=C.liftRecoverySink or g.arrivalBraking or g.radarDescentBlocked or g.seaRecovery)) then
    -- Mild arrest cancels outstanding venting first. Add new buoyancy
    -- only on a verified high collective / genuine emergency sink.
    local liftNeeded=diag and A.finite(diag.collective) and diag.collective>=C.gasBrakeCollective
    if g.recoveryArrestOnly and not liftNeeded then lead=0 end
    step=math.min(step,math.max(0,measured+lead-total)/dt)
   end
  elseif not verticalBrake then step=0 end
 end
 if g.radarClimbBlocked then step=math.min(step,0) end
 if g.radarDescentBlocked or g.recoveryFillOnly or arrivalGasHold or waitFastRamp then step=math.max(step,0) end
 total=A.clamp(total+A.clamp(step,-C.gasFall,rise)*dt,0,Z.capacity)
 -- Slow transfer integrates sustained actual fast pitch effort, not the instantaneous angle.
 -- Positive p raises aft in the mixer. Positive transfer also raises aft.
 local trim=p.trim or 0
 local main=diag and diag.appliedMain or 0
 local mainFF=diag and C.gasPitchMainFF*A.clamp(main*C.forwardSign/C.mainMax,-1,1) or p.mainFF or 0
 local bias=p.bias or (trim-(p.mainFF or 0))
 local actualEnd=(A.finite(state.zones.FORE.volume) and A.finite(state.zones.AFT.volume)) and (state.zones.AFT.volume-state.zones.FORE.volume)/2 or nil
 local actualMid=(A.finite(state.zones.MID_A.volume) and A.finite(state.zones.MID_B.volume)) and (state.zones.MID_B.volume-state.zones.MID_A.volume)/2 or nil
 local actual=actualEnd
 if independent then actual=actualEnd and actualMid and (actualEnd+lever*actualMid) or nil end
 local lag=actual and trim-actual or nil
 local filtered=p.filtered or 0
 local effort=diag and diag.pitchDemand or 0
 if effort*filtered<0 then filtered=0 end
 filtered=filtered+(effort-filtered)*dt/(5+dt)
 local reserve=0
 local maxCollective=(p.reserveAllowed or 0)>0 and C.gasReserveMaxCollective or C.gasReserveReentryCollective
 -- A full balloon can only create pitch moment by giving up some lift. Never
 -- trade that lift away while climbing, sinking, or close to collective saturation.
 if not protectLift and not liftLimited and g.fullCruise and not g.brakeOnly and s.pressure and s.pressure>=C.gasPressureMin and diag and not diag.severe and not diag.saturated
  and diag.collective and diag.collective<maxCollective and math.abs(g.y-s.y)<=C.gasReserveMaxAltitudeError
  and s.vyWorld>=-C.gasReserveMaxSink and error<=0.12 and s.tilt<2
  and (not independent or (not state.degraded and A.finite(actualEnd) and A.finite(actualMid))) then
  reserve=C.gasReservePerEnd
 end
 local _,available=allocate(total,trim,reserve)
 trim=available
 local change=filtered*C.gasPitchGain
 local unloading=math.abs(mainFF)<math.abs(p.mainFF or mainFF)-1 or mainFF*(p.mainFF or mainFF)<0
 -- Each transfer pair has its own tracking gate: a slow middle pair must not
 -- be hidden by an opposite error at the ends. Freeze integration on missing
 -- feedback or saturation; retain fast propeller stabilization.
 local function tracking(wanted,measured,limit)
  if not A.finite(measured) then return false end
  local delta=(wanted or measured)-measured
  return math.abs(delta)<limit or delta*change<0
 end
 local pairReady=not independent or (not state.degraded and not (diag and diag.saturated)
  and tracking(p.endTrim,actualEnd,C.gasPitchLagMax) and tracking(p.midTrim,actualMid,C.gasMidLagMax or 80))
 if not protectLift and diag and not diag.severe and not unloading and pairReady and s.tilt<2 and math.abs(s.pitchRate)<0.6 and (not lag or math.abs(lag)<C.gasPitchLagMax or lag*change<0) then
  bias=A.clamp(bias+A.clamp(change,-C.gasPitchSlew,C.gasPitchSlew)*dt,-C.gasPitchMax,C.gasPitchMax)
 end
 local wantedTrim=A.clamp(mainFF+bias,-C.gasPitchMax,C.gasPitchMax)
 local release=math.abs(wantedTrim)<math.abs(trim) or wantedTrim*trim<0
 trim=A.slew(trim,wantedTrim,release and C.gasPitchRelease or C.gasPitchSlew,dt)
 local volumes,allocatedBias,cut,endTrim,midTrim,endCut,midCut=allocate(total,trim,reserve)
 endTrim,midTrim,endCut,midCut=endTrim or allocatedBias,midTrim or 0,endCut or cut/2,midCut or 0
 -- Track allocation limits to avoid accumulating an unreachable differential.
 if math.abs(allocatedBias-trim)>0.01 then bias=A.clamp(allocatedBias-mainFF,-C.gasPitchMax,C.gasPitchMax) end
 -- Do not abruptly rebalance a pre-existing nonuniform fill. Rate limit each chamber
 -- from actual commanded volume, with a larger emergency deflation allowance.
 local targets={};local applied={};local alpha=1
 for _,key in ipairs(Z.order) do
  local z=state.zones[key];local fraction=Z.zones[key].capacity/Z.capacity
  local delta=volumes[key]-z.commanded
  local lim=(delta>=0 and rise or C.gasFall)*dt*fraction+(release and C.gasPitchRelease or C.gasPitchSlew)*dt
  local nextVol=z.commanded+A.clamp(delta,-lim,lim)
  applied[key]=nextVol
  if independent and math.abs(delta)>1e-9 then alpha=math.min(alpha,lim/math.abs(delta)) end
 end
 if independent then
  -- A common interpolation fraction keeps the commanded total on the line
  -- between old and new totals, rather than losing lift from unequal clipping.
  for _,key in ipairs(Z.order) do local old=state.zones[key].commanded;applied[key]=old+alpha*(volumes[key]-old) end
 else
  local mid=(applied.MID_A+applied.MID_B)/2
  applied.MID_A,applied.MID_B=mid,mid
 end
 if protectLift then
  -- Freeze decreases without turning trim redistribution into extra net fill.
  local increase=0
  for _,key in ipairs(Z.order) do increase=increase+math.max(0,applied[key]-state.zones[key].commanded) end
  local allowed=g.radarClimbBlocked and 0 or math.max(0,total-state.totalTarget)
  local scale=increase>0 and math.min(1,allowed/increase) or 0
  for _,key in ipairs(Z.order) do
   local old=state.zones[key].commanded
   applied[key]=old+scale*math.max(0,applied[key]-old)
  end
 end
 if arrivalGasHold then
  for _,key in ipairs(Z.order) do
   local commanded=state.zones[key].commanded
   applied[key]=step>0 and math.max(applied[key],commanded) or commanded
  end
 end
 local integerApplied=independent and Z.roundZones(applied) or applied
 for _,key in ipairs(Z.order) do for n,v in pairs(Z.targets(key,integerApplied[key])) do targets[n]=v end end
 local recovering=cut==0 and g.fullCruise and ((p.reserveCut or 0)>0 or p.recoverReserve) and state.totalTarget<total-5
 return targets,{liftShortfall=shortfall,liftDeficitProtected=protectLift or nil,arrivalGasHold=arrivalGasHold or nil,restoringClearance=restoringClearance or nil,descentLagLimited=descentLagLimited,arrestFillLimited=arrestFillLimited,verticalBrake=verticalBrake,gasRiseLimit=rise,predictedY=projected,followedFastRamp=not not ((sameGoal or recentArrival) and not waitFastRamp and diag and A.finite(diag.desiredV)),waitingFastRamp=not not waitFastRamp,desiredV=desired,arrivalBraking=g.arrivalBraking or false,fineSettling=not not fineSettling,fineEffort=fineSettling and p.fineEffort or nil,fineMode=fineSettling and mode or nil,coordinated=coordinated or nil,offloadEffort=offload,departureEffort=departureEffort,trim=allocatedBias,bias=bias,mainFF=mainFF,actualTrim=actual,trimLag=lag,filtered=filtered,wanted=volumes,error=error,total=total,reserveCut=cut,reserveAllowed=reserve,allocatedTotal=total-cut,recoverReserve=recovering,independent=independent,endTrim=endTrim,midTrim=midTrim,actualEndTrim=actualEnd,actualMidTrim=actualMid,endReserveCut=2*endCut,midReserveCut=2*midCut,applied=applied,integerApplied=integerApplied,trackingReady=pairReady,effectiveLever=lever,leverQuality=leverQuality,geometry=Z.moments(applied,s,lever)}
end
return Z
