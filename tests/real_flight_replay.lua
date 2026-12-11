-- Reduced real-flight input replay from the operator's 2026-12-08 recorder.
-- Coordinates translated by destination X/Z; numbers rounded to 10 significant
-- digits. Departure scan lacked the exact pose row, so its scan position/q
-- and nearest (50 ms later) logged rates are used. Other poses matched exactly.
-- This re-evaluates recorded inputs, NOT simulated Minecraft dynamics.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math')
local R=require('domination_radar');local M=require('domination_mission');local E=require('domination_estimator')
local L=require('domination_arrival');local F=require('domination_control');local Z=require('domination_balloons');local V=require('domination_vertical')
local names={'aft_0','down_0','down_1','down_2','down_3','down_4','down_5','fore_0','fore_1','fore_2','fore_3','port_0','port_1','port_2','starboard_0','starboard_1','starboard_2','up_0','up_1'}
local fields={'time','x','y','z','heading','tilt','pitch','roll','yawRate','pitchRate','rollRate','rate','speed','vxWorld','vyWorld','vzWorld','pressure','dt'}
local cases={
 departure={pose={143.55,1.349884033,95.16968536,-3.414871216,8.85182972,0.03381704022,-0.03369068297,0.002920632595,-0.001243428102,0.0011590833,0.0599672019,0.05999129013,0.005493164062,0,-0.0003051757812,-0.005493164062,0.8790336404,0.05},q={-0.9970178652,0.0002936865333,-0.07717052423,-2.205108346e-05},pivot={20481039.58,118.854527,20485128.76},raw={197.5940895,7.305103428,41.32102873,30.3291053,18.32270505,17.28736338,42.28556591,256,256,256,256,256,256,256,88.10669373,256,81.81800437,256,256},kinds='TTTTTTTNNNNNNNTNTNN',old={185,0.011,0.001752234006,88.88388643}},
 rate_limited_turn={pose={259.9,1.4894104,184.4354553,-3.486625671,-9.605409237,0.02613501014,-0.02584769507,0.003864636932,-1.558373955,0.01256487537,-0.0006162879901,1.55842473,0.02214365226,0.02197265625,-0.1501464844,-0.002746582031,0.6138282848,0.1},q={-0.9964888829,0.0002275953624,0.08372487243,-1.472161259e-05},pivot={20481039.58,118.854527,20485128.76},raw={256,96.58631823,129.5781364,99.6442396,106.648456,123.616857,130.5517499,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={258.75,13527.625,7451125.96},old={185,0.1411361694,-12,88.81456012}},
 first_descent={pose={373.05,0.08480834961,185.9020233,0.0192489624,0.2775334967,0.03428467958,-0.01181006843,0.03218635731,-0.05370419649,-0.01225904859,0.0650578308,0.0852463861,0,0,-0.1373291016,0,0.6108680471,0.05},q={-0.9999970223,0.0001023816963,-0.002421963123,-0.0002811277358},pivot={20481039.58,118.854527,20485128.76},raw={256,98.07226483,131.0651467,119.0392671,109.0346136,108.022246,132.0534198,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={372.75,13527.625,7451125.956},old={89.90286919,-0.077,1.77577995,88.88785809}},
 max_sink={pose={381.8,0.08480834961,177.7165833,-0.006843566895,0.1434478099,0.07775100324,-0.07748784599,-0.00639158258,-0.001224058183,0.003617313426,-0.02149962659,0.02183614477,0.01098632812,0,-1.832885742,-0.01098632812,0.6276609738,0.05},q={-0.9999989863,0.0006762782575,-0.001251779962,5.49305332e-05},pivot={20481039.58,118.854527,20485128.76},raw={256,89.85181969,123.5384546,111.2749182,101.3487509,100.265203,124.4541369,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={381.15,13527.625,7451134.979},old={89.65518197,-1.5,1.26213749,88.47419314}},
 terrain_high={pose={406.5,0.07162475586,142.6363068,-0.0157699585,0.04829315803,0.1183383261,-0.01019884365,0.117898022,-0.0004427637654,-0.003892162556,0.04722905593,0.04739123013,0.002746582031,0,-1.350708008,-0.002746582031,0.7255514265,0.15},q={-0.9999993779,8.856785977e-05,-0.0004215286393,-0.001028891565},pivot={20481039.58,118.854527,20485128.76},raw={256,54.97395137,87.81002953,75.57633029,65.60752785,64.59620724,88.79935146,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={406.35,13527.625,7451125.995},old={89.5362939,-1.5,0.6326477063,89.0851276}},
 terrain_low={pose={406.65,0.07162475586,142.3648529,-0.0163192749,0.04835566391,0.1269354581,-0.01145732259,0.1264173293,0.0007896804182,-0.00658067423,0.0278516498,0.02862941258,0.002746582031,0,-1.361083984,-0.002746582031,0.7255514265,0.05},q={-0.9999992974,9.951815706e-05,-0.0004220928042,-0.001103241178},pivot={20481039.58,118.854527,20485128.76},raw={256,54.97395137,87.81002953,75.57633029,65.60752785,64.59620724,88.79935146,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={406.35,13527.625,7451125.995},old={90.09232328,-1.5,0.6304723113,88.8178365}},
 last={pose={428,0.03866577148,116.5293579,0.008743286133,0.03046602948,0.02246240664,0.01332136398,0.01808593377,-0.007657014662,0.03455135777,0.2212406359,0.2240532195,0.002746582031,0,-0.8670043945,0.002746582031,0.8032803558,0.1},q={-0.9999999455,-0.0001162927811,-0.0002658479062,-0.0001577986318},pivot={20481039.58,118.854527,20485128.76},raw={256,28.83823826,61.70524849,50.00625387,39.60761542,38.62246276,62.71831987,256,256,256,256,256,256,256,256,256,256,256,256},kinds='NTTTTTTNNNNNNNNNNNN',physics={426.85,13527.625,7451125.963},old={89.56659001,-0.9266042817,0.3414375658,88.92397014}},
}
local function decode(c)
 local s={unitScale=true,pivot=c.pivot,q=A.quat({w=c.q[1],x=c.q[2],y=c.q[3],z=c.q[4]})}
 for i,k in ipairs(fields)do s[k]=c.pose[i] end
 s.observedAt=s.time
 if c.physics then s.physics={time=c.physics[1],mass=c.physics[2],inertia={{1,0,0},{0,c.physics[3],0},{0,0,1}}} end
 local rows={}
 for i,n in ipairs(names) do rows[n]={raw=c.raw[i],range=256,kind=c.kinds:sub(i,i)=='T' and 'terrain' or 'NO RETURN'} end
 s.radar=R.project(s,rows)
 return s
end
local dest={x=0,z=0,heading=0,clearance=1}
local d=decode(cases.departure);local m=M.new()
assert(M.start(m,dest,d) and m.localManeuver and m.departY<97,'recorded short flight should not climb to 185')
local turn=decode(cases.rate_limited_turn);local f=F.new()
local heading=math.deg(math.atan2(-turn.x,-turn.z));f.yawHeading=heading;f.yTrim=cases.rate_limited_turn.old[3]
local _,diag=F.step(f,turn,{x=turn.x,z=turn.z,y=185,heading=heading,alignTurn=true,brakeOnly=true,testTurn=true,testTurnProfile='LEGACY'})
assert(diag.yawRateLimited and math.abs(f.yTrim)<12,'recorded rate-limited yaw releases integral')
for _,name in ipairs({'first_descent','max_sink','terrain_high','terrain_low','last'}) do
 local s=decode(cases[name]);local a=L.assess(s,dest,0,s.time)
 assert(a.assessmentStatus=='SAFE' and not a.requiresCaptain,name..': recorded terrain should not request captain: '..a.reason)
 assert(a.approvedArrivalY>=a.knownLowerBoundY,'one-block swept hull margin')
end
local first=decode(cases.first_descent)
m=M.new();assert(M.start(m,dest,first));m.phase='DESCEND';m.arrivalAligned=true
local goal=M.step(m,first,{ready=true},{collective=54,saturated=false})
assert(goal.arrivalAligned and goal.y>88 and goal.y<92,'recorded arrival target stays near known safe terrain')
local zones={MID_B={commanded=1308,volume=1300.9130777914438},MID_A={commanded=1348,volume=1340.5404801824786},FORE={commanded=4324,volume=4300.32047487183},AFT={commanded=4204,volume=4180.874655646269}}
local gas={zones=zones,totalTarget=11184}
local _,plan=Z.plan(gas,first,goal,{collective=54,pitchDemand=0,desiredV=cases.first_descent.old[2],goalY=cases.first_descent.old[1],controlTime=first.time,verticalMode='ARRIVAL'},nil,.8)
-- The old recorded box-derived Y can now differ by more than the gas
-- goal-match tolerance. It must either follow the fresh ramp or wait for
-- a matching sample, never deflate immediately against an obsolete goal.
assert((plan.followedFastRamp or plan.waitingFastRamp) and plan.total>=gas.totalTarget,'recorded first gas cycle no longer commands immediate deflation')
_,plan=Z.plan(gas,first,goal,{collective=54,pitchDemand=0,desiredV=cases.first_descent.old[2],goalY=goal.y,controlTime=first.time,verticalMode='ARRIVAL'},nil,.8)
assert(plan.followedFastRamp and plan.total>=gas.totalTarget,'fresh matching local-profile target follows fast ramp')
-- Last radar and matching pose of the follow-up recording: the previous
-- box assumption invented a 2.793-block clearance under down_4 even though
-- its actual ray was 13.911 blocks. Test both authorized five-block and
-- original one-block orders against exactly these observations.
local latest=decode({
 pose={438.6,-.0223083496094,92.7369232178,.264530181885,-.0076907522375,.114748086574,.009857887758,-.114323864249,-.001129232613,-.001250727786,.014449745017,.014547667076,.00274658203125,0,.00030517578125,.00274658203125,.887659347852,.1},
 q={.99999949638673,.000086093042651,-.000067028615401,-.000997657977340},
 pivot={20481039.582686048,118.85452703264471,20485128.755045723},
 raw={256,4.872556778877415,37.8336098035125,25.86549627688738,15.900360178269036,13.911053933175317,38.84467501379331,168.48214613033144,186.48299207834017,256,256,256,237.60913706810075,256,256,83.3712809331527,256,256,256},
 kinds='NTTTTTTTTNNNTNNTNNN',physics={437.85,13527.625,7451125.961406537}
})
assert(math.abs(latest.radar.clearance-2.793120154)<.04,'old box clearance reproduced with updated global envelope')
assert(latest.radar.localClearance>4.5,'local model no longer invents flat hull below down_4')
local a=L.assess(latest,dest,0,latest.time)
assert(a.assessmentStatus=='SAFE' and not a.requiresCaptain,'same terrain permits one-block order under local profile: '..a.reason)
assert(a.effectiveCenterClearance>=1 and a.effectiveCenterClearance<1.3,'one-block order only needs limited conservative tilt/sweep margin')
assert(a.localTerrain.down_4.final.exactStaticOffset> -8,'separate static geometry')
assert(a.localTerrain.down_4.final.exactRotorOffset==nil,'measured rotor does not extend to exact down_4 terrain point')
local five=L.assess(latest,{x=0,z=0,clearance=5},0,latest.time)
assert(five.assessmentStatus=='SAFE' and math.abs(five.effectiveCenterClearance-5)<.001,'five-block order remains feasible')
-- Latest real flight settled below its one-block order; that must not
-- qualify as ARRIVED even though the old +/- .25 tolerance accepted it.
local center=R.hoverClearance(latest)
assert(not R.arrivalEvidence(latest,center+.135,.25,false),'undershoot is not completion evidence')
local high=decode(cases.terrain_high);local low=decode(cases.terrain_low);local e=E.new()
local ref=e:publishPose(high,high.time,high.time)
assert(e:publishRadar(high.radar,ref,1,1,high.time,high.time+.1))
local acceptedTime=e:radarView().time;local worldY=e:radarView().surfaceWorldY
ref=e:publishPose(low,low.time,low.time)
local ok,why=e:publishRadar(low.radar,ref,1,1,low.time,low.time+.05)
assert(ok and why=='REPEATED_DOWN_RANGES_RETAINED','duplicate downward readings retain only old downward evidence')
assert(e:radarView().downSource.time==acceptedTime and e:radarView().time==low.time and e:radarView().surfaceWorldY==worldY,'old ground projection not overwritten or marked fresh')
-- A new obstacle can arrive in exactly the scan containing duplicate down ranges.
local state=require('domination_state')
local changed=state.copy(low.radar.readings)
changed.fore_0.raw=1;changed.fore_0.kind='terrain'
local mixed=R.project(low,changed)
assert(e:publishRadar(mixed,ref,1,1,low.time,low.time+.05))
local view=e:view()
assert(view.radar.hits.fore_0 and view.radar.hits.fore_0.kind=='terrain' and view.radar.downSource.time==acceptedTime)
assert(V.protect(view,{x=view.x,z=view.z+100,y=view.y,heading=view.heading,travel=true}).radarHold,'new obstacle must stop travel')
local expired=state.copy(low);expired.time=acceptedTime+1.1
ref=e:publishPose(expired,expired.time,expired.time)
assert(e:publishRadar(R.project(expired,changed),ref,1,1,expired.time,expired.time))
local expiredView=e:view();local gaps=R.clearances(expiredView)
assert(not expiredView.radar.ready and not gaps.down and gaps.fore and not R.centerClearance(expiredView),'old ground expires while new fore contact survives')
-- Constant readings at rest are valid; recovery when ranges change must work.
local stationary=decode(cases.terrain_high);stationary.time=acceptedTime+1.2
stationary.radar=R.project(stationary,stationary.radar.readings)
ref=e:publishPose(stationary,stationary.time,stationary.time)
assert(e:publishRadar(stationary.radar,ref,1,1,stationary.time,stationary.time))
low.radar.readings.down_0.raw=low.radar.readings.down_0.raw+.01
low.radar=R.project(low,low.radar.readings);low.time=stationary.time+.1
ref=e:publishPose(low,low.time,low.time)
assert(e:publishRadar(low.radar,ref,1,1,low.time,low.time),'changed terrain range resumes normal projection')
-- Subthreshold increments must not slide the duplicate-range baseline.
local anchor=decode(cases.terrain_high);local est=E.new()
local function submit(q)
 local ref=est:publishPose(q,q.time,q.time)
 return est:publishRadar(R.project(q,anchor.radar.readings),ref,2,2,q.time,q.time)
end
assert(submit(anchor))
for i=1,3 do
 local q=state.copy(anchor);q.time=anchor.time+i*.1;q.y=anchor.y+i*.04
 local ok,reason=submit(q);assert(ok)
 if i==3 then assert(reason=='REPEATED_DOWN_RANGES_RETAINED' and est:radarView().downSource.time==anchor.time) end
end
print('PASS: recorded real-flight inputs for local departure, yaw trim, arrival feasibility, gas slew and duplicate radar ranges (open-loop)')
