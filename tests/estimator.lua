package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');C.fixedRadarLayout=false
local E=require('domination_estimator');local e=E.new()
local raw={time=1,x=0,y=100,z=0,q={w=1,x=0,y=0,z=0}}
local first=e:publishPose(raw,.9,1.05);raw.q.w=9
assert(first.q.w==1 and first.poseRevision==1 and first.sensorRevision==1)
local scan={kind='terrain',ready=true,surfaceRefY=90,measured=10}
assert(not e:publishRadar(scan,first,1,2,1.05,1.1))
assert(not e:radarView())
assert(e:publishRadar(scan,first,2,2,1.05,1.1))
scan.surfaceRefY=0
local second=e:view();assert(second.radar.time==1 and second.radar.clearance==10 and second.radar.poseRevision==1)
assert(not first.radar,'published pose not mutated')
local third=e:publishPose({time=1.2,y=105},1.15,1.25)
assert(third.radar.clearance==15 and third.radar.measured==10 and third.radar.time==1)
assert(third.radar.measurementFinished==1.1 and third.radarRevision==1)
assert(second.radar.clearance==10,'old snapshot remains unchanged')
local invalid=e:invalidatePose('lost',1.3)
assert(not E.fresh(invalid,1.31) and E.fresh(third,1.31) and not E.fresh(third,2))
e:publishPerformance(.5,true,1.3);assert(e:view().brakeFactor==.5 and third.brakeFactor==nil)
print('PASS: estimator snapshot isolation, acquisition timestamps, staleness and generation checks')
