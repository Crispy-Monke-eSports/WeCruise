package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_guidance');local P=require('domination_performance')
local H=dofile('tests/fixtures/fixed_flight.lua')
local s={x=0,z=0,y=115,time=1,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,rate=0,
 speed=0,vyWorld=0,vxWorld=0,vzWorld=0,pressure=.65,dt=.1}
local function scan() H.pose(s);H.scan(s,70) end
scan()
local long={x=0,z=330,heading=0,clearance=1}
local short={x=0,z=12,heading=0,clearance=1}
local function choose(d,minimum,maximum) return P.cruiseChoice(s,d,0,minimum or 115,maximum or 185,85) end
assert(choose(long)==115,'unpaired altitude conditions cannot produce a speed advantage')
local function row(y,pressure,speed)
 return {y=y,yMin=y-1,yMax=y+1,pressureMin=pressure-.02,pressureMax=pressure+.02,speed=speed,forwardRuns=2,returnRuns=2}
end
-- Deliberately synthetic relative speeds. Do not copy fixture calibration into production.
local original=C.cruiseAltitudeEvidence
local rows={row(115,.65,1.8),row(130,.6,6),row(160,.55,6.1),row(185,.50,6.1)}
C.cruiseAltitudeEvidence={commit=string.rep('1',40),massMin=C.referenceMass*.995,massMax=C.referenceMass*1.005,rows=rows}
assert(choose(long)==130,'compares all observed safe heights, not just extrema')
assert(choose(short)==115,'a higher transit speed cannot erase the climb/descent cost')
assert(choose(long,115,125)==115,'observed overhead still bounds the candidate')
assert(choose(long,118)==118,'never extrapolate the safe minimum from a nearby band')
assert(G.dynamicAltitude(s,long)==130,'guidance chooses only a proven cost advantage within guarded altitude')
s.radar.groups.up.ready=false
assert(not G.dynamicAltitude(s,long),'curve cannot loosen a missing radar gate')
scan()
s.pressure=.70
assert(choose(long)==115,'unmatched live pressure uses the default')
s.pressure=.65;s.physics.mass=C.referenceMass*1.01
assert(choose(long)==115,'unmatched load uses the default')
s.physics.time=-100
assert(choose(long)==115,'stale mass uses the default')
scan();rows[3].forwardRuns=1
assert(choose(long)==115,'insufficient directional holdout rejects the profile')
rows[3].forwardRuns=2;rows[3].yMin=130
assert(choose(long)==115,'overlapping or excessively broad bands reject the profile')
rows[3].yMin=159
local slow=P.routeSeconds(s,long,0,'forward',1.8)
assert(slow>P.routeSeconds(s,long,0,'forward'),'measured speed can bound ETA, not increase physical authority')
local active={dest=long,phase='CRUISE',arrivalHeading=0}
local goal={y=115}
local measuredETA=assert(P.remaining(active,s,goal,85))
C.cruiseAltitudeEvidence=original
assert(measuredETA>assert(P.remaining(active,s,goal,85)),'Core ETA reuses the matched altitude estimate')
print('PASS: observed altitude candidates, matched conditions, conservative fallback and radar cap')
