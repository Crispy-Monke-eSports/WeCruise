-- Central height, surrounding obstruction and unknown observations remain distinct.
package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local G=require('domination_geometry');local E=require('domination_environment');local L=require('domination_arrival')
local s={x=0,y=120,z=0,time=1,observedAt=1,tilt=0,heading=0,yawRate=0,speed=0,vyWorld=0,
 q={w=1,x=0,y=0,z=0},pivot={20481039.5,119,20485128.5},unitScale=true,
 physics={time=1,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}}
local rows={}
local function terrain(center,outside)
 for name,p in pairs(G.layout)do
  local down=name:match('^down');local gap=name=='down_2' and outside or center
  rows[name]={kind=down and 'terrain' or 'NO RETURN',raw=down and gap+p[2]-.01 or 256,range=256}
 end
 s.radar=E.project(s,rows)
end
local target={x=0,z=0,clearance=1}
terrain(4,-2)
local a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='BLOCKED' and math.abs(a.requestedArrivalY-117)<.001 and math.abs(a.minimumSafeY-120)<.001)
assert(a.limitingSensors[1]=='down_2' and not a.approvedArrivalY)
assert(a.requiresCaptain)
terrain(2,-2);a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='SAFE' and not a.requiresCaptain and math.abs(a.approvedArrivalY-120)<.001 and math.abs(a.effectiveCenterClearance-2)<.001)
terrain(4,-2);target.clearance=4;a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='SAFE' and math.abs(a.approvedArrivalY-120)<.001)
rows.down_2=nil;s.radar=E.project(s,rows);a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='UNKNOWN' and not a.requiresCaptain and not a.minimumSafeY and a.knownLowerBoundY)
terrain(50,50);target.clearance=1;a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='SAFE' and a.hoverReference=='SEA_LEVEL' and not a.requiresCaptain)
assert(math.abs(a.approvedArrivalY-82)<.001 and math.abs(a.effectiveCenterClearance-1)<.001)
assert(math.abs(a.rawCenterTerrainClearance-50)<.001 and math.abs(a.centerClearance-39)<.001)
target.clearance=3;a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='SAFE' and a.reason=='SEA_SURFACE_CLEARANCE_OK' and not a.requiresCaptain)
assert(math.abs(a.approvedArrivalY-84)<.001 and math.abs(a.effectiveCenterClearance-3)<.001)
s.y=84;terrain(14,14)
assert(E.arrivalEvidence(s,3,.1,false))
assert(not E.arrivalEvidence(s,1,.1,true),'overshoot cannot satisfy effective clearance')
s.y=120;terrain(50,50);target.clearance=1
-- A floor adjustment must not bypass incomplete observations or genuine
-- terrain penetration above the adjusted level.
rows.down_2=nil;s.radar=E.project(s,rows);a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='UNKNOWN' and not a.approvedArrivalY)
terrain(50,30);a=L.assess(s,target,0,1)
assert(a.assessmentStatus=='BLOCKED' and a.requiresCaptain and not a.approvedArrivalY)
assert(L.assess(s,target,0,3).assessmentStatus=='UNKNOWN')
terrain(2,-2);s.radar.x=2
local stale=L.assess(s,target,0,1);assert(stale.assessmentStatus=='UNKNOWN' and stale.reason=='RADAR_SOURCE_POSE_UNSETTLED' and not stale.requiresCaptain)
s.radar.x=0;s.radar.q={w=math.cos(math.rad(10)/2),x=0,y=math.sin(math.rad(10)/2),z=0}
stale=L.assess(s,target,0,1);assert(stale.assessmentStatus=='UNKNOWN' and stale.reason=='RADAR_SOURCE_POSE_UNSETTLED')
print('PASS: central arrival Y, known hull limit, captain height, unknown observations and sea floor')
