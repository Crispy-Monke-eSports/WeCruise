-- Geometry-specific zone map from the 42-burner survey. MID chambers share commands,
-- but are kept as two candidate sensor groups; never assume which one is forward.
local A=require('domination_math');local C=require('domination_config');local V=require('domination_vertical')
local Z={order={'FORE','MID_A','MID_B','AFT'},zones={},lookup={}}
local function group(key,cap,suffixes)
 local g={capacity=cap,names={}};Z.zones[key]=g
 for _,suffix in ipairs(suffixes) do local n='ship_hot_air_burner_'..suffix;g.names[#g.names+1]=n;Z.lookup[n]=key end
end
group('FORE',5147,{'6','7','fore_0','fore_1','fore_port_0','fore_port_1','fore_starboard_0','fore_starboard_1','port_6','port_7','starboard_6','starboard_7'})
group('AFT',5147,{'aft_0','aft_1','aft_2','aft_3','aft_port_0','aft_port_1','aft_port_2','aft_port_3','aft_starboard_0','aft_starboard_1','aft_starboard_2','aft_starboard_3'})
for j=0,1 do
 local suffixes={};for i=j*3,j*3+2 do for _,prefix in ipairs({'','port_','starboard_'}) do suffixes[#suffixes+1]=prefix..i end end
 group(j==0 and 'MID_A' or 'MID_B',1603,suffixes)
end
Z.capacity=13500
-- Equal fractional fill baseline; transfer volume from one end to the other.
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
-- Exact integer distribution, with at most 1 m3 difference within a chamber.
function Z.targets(key,volume)
 local g=Z.zones[key];local n=#g.names;local total=A.clamp(A.round(volume),0,math.min(g.capacity,n*C.gasMax))
 local base=math.floor(total/n);local extra=total-base*n;local out={}
 for i,name in ipairs(g.names) do out[name]=base+(i<=extra and 1 or 0) end
 return out
end
-- MID must have identical per-index command distributions regardless of physical ordering.
function Z.plan(state,s,g,diag,previous,dt)
 local p=previous or {};local total=state.totalTarget
 -- Integrate the nominal lift request, not the intentionally withheld trim volume.
 if g and g.fullCruise and p.total and ((p.reserveCut or 0)>0 or p.recoverReserve) then total=p.total end
 if not total then return nil,p end
 if not g or not g.y then return nil,p end
 local desired=V.goal(s,g)
 if diag and diag.goalY==g.y and A.finite(diag.desiredV) then
  -- Respect any newer safety cap even if fast-loop output is one sample old.
  desired=desired>=0 and A.clamp(diag.desiredV,0,desired) or A.clamp(diag.desiredV,desired,0)
 end
 local error=desired-s.vyWorld
 -- Anticipate overshoot even when a full balloon has a long fill/empty time.
 local projected=s.y+s.vyWorld*C.ceilingBrake
 if s.vyWorld>0 and projected>g.y then error=math.min(error,-C.altitudeKp*(projected-g.y)) end
 if s.vyWorld<0 and projected<g.y then error=math.max(error,C.altitudeKp*(g.y-projected)) end
 local pressure=math.max(s.pressure or C.pressureReference,C.gasPressureMin)
 local step=math.abs(error)>C.gasDeadband and C.gasKp*error/pressure or 0
 if diag and diag.collective and math.abs(error)<=0.15 then step=step+12*(diag.collective-C.liftNeutral) end
 if diag and diag.saturated and step>0 then step=0 end
 total=A.clamp(total+A.clamp(step,-C.gasFall,C.gasRise)*dt,0,Z.capacity)
 -- Slow transfer integrates sustained actual fast pitch effort, not the instantaneous angle.
 -- Positive p raises aft in the mixer. Positive transfer also raises aft.
 local trim=p.trim or 0
 local main=diag and diag.appliedMain or 0
 local mainFF=C.gasPitchMainFF*A.clamp(main*C.forwardSign/C.mainMax,-1,1)
 local bias=p.bias or (trim-(p.mainFF or 0))
 local actual=(A.finite(state.zones.FORE.volume) and A.finite(state.zones.AFT.volume)) and (state.zones.AFT.volume-state.zones.FORE.volume)/2 or nil
 local lag=actual and trim-actual or nil
 local filtered=p.filtered or 0
 local effort=diag and diag.pitchDemand or 0
 if effort*filtered<0 then filtered=0 end
 filtered=filtered+(effort-filtered)*dt/(5+dt)
 local reserve=0
 local maxCollective=(p.reserveAllowed or 0)>0 and C.gasReserveMaxCollective or C.gasReserveReentryCollective
 -- A full balloon can only create pitch moment by giving up some lift. Never
 -- trade that lift away while climbing, sinking, or close to collective saturation.
 if g.fullCruise and not g.brakeOnly and s.pressure and s.pressure>=C.gasPressureMin and diag and not diag.severe and not diag.saturated
  and diag.collective and diag.collective<maxCollective and math.abs(g.y-s.y)<=C.gasReserveMaxAltitudeError
  and s.vyWorld>=-C.gasReserveMaxSink and error<=0.12 and s.tilt<2 then
  reserve=C.gasReservePerEnd
 end
 local _,available=Z.allocate(total,trim,reserve)
 trim=available
 local change=filtered*C.gasPitchGain
 local unloading=math.abs(mainFF)<math.abs(p.mainFF or mainFF)-1 or mainFF*(p.mainFF or mainFF)<0
 if diag and not diag.severe and not unloading and s.tilt<2 and math.abs(s.pitchRate)<0.6 and (not lag or math.abs(lag)<C.gasPitchLagMax or lag*change<0) then
  bias=A.clamp(bias+A.clamp(change,-C.gasPitchSlew,C.gasPitchSlew)*dt,-C.gasPitchMax,C.gasPitchMax)
 end
 local wantedTrim=A.clamp(mainFF+bias,-C.gasPitchMax,C.gasPitchMax)
 local release=math.abs(wantedTrim)<math.abs(trim) or wantedTrim*trim<0
 trim=A.slew(trim,wantedTrim,release and C.gasPitchRelease or C.gasPitchSlew,dt)
 local volumes,allocatedBias,cut=Z.allocate(total,trim,reserve)
 -- Track allocation limits to avoid accumulating an unreachable differential.
 if math.abs(allocatedBias-trim)>0.01 then bias=A.clamp(allocatedBias-mainFF,-C.gasPitchMax,C.gasPitchMax) end
 -- Do not abruptly rebalance a pre-existing nonuniform fill. Rate limit each chamber
 -- from actual commanded volume, with a larger emergency deflation allowance.
 local targets={};local applied={}
 for _,key in ipairs(Z.order) do
  local z=state.zones[key];local fraction=Z.zones[key].capacity/Z.capacity
  local delta=volumes[key]-z.commanded
  local lim=(delta>=0 and C.gasRise or C.gasFall)*dt*fraction+(release and C.gasPitchRelease or C.gasPitchSlew)*dt
  local nextVol=z.commanded+A.clamp(delta,-lim,lim)
  -- MID shared command: both chambers have equal count and capacity. If commanded
  -- amounts differ (e.g. manual change), move both gradually toward the same mean.
  applied[key]=nextVol
 end
 local mid=(applied.MID_A+applied.MID_B)/2
 -- Limit individual burner change in hardware as well, so manual mismatches converge gently.
 applied.MID_A,applied.MID_B=mid,mid
 for _,key in ipairs(Z.order) do for n,v in pairs(Z.targets(key,applied[key])) do targets[n]=v end end
 local recovering=cut==0 and g.fullCruise and ((p.reserveCut or 0)>0 or p.recoverReserve) and state.totalTarget<total-5
 return targets,{trim=allocatedBias,bias=bias,mainFF=mainFF,actualTrim=actual,trimLag=lag,filtered=filtered,wanted=volumes,error=error,total=total,reserveCut=cut,reserveAllowed=reserve,allocatedTotal=total-cut,recoverReserve=recovering}
end
return Z
