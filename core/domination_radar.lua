-- Compatibility entrypoint; one implementation per responsibility.
local C=require('domination_config')
local G=require('domination_geometry')
local D=require('domination_radar_driver')
local E=require('domination_environment')
local K=require('domination_collision')
local R={}
for _,k in ipairs({'origin','hullBounds','layout','bearings','bounds','envelope','lowest','worldPoint','centerReference','ray'})do R[k]=G[k] end
for _,k in ipairs({'clearances','centerClearance','hoverClearance','arrivalEvidence','project'})do R[k]=E[k] end
for _,k in ipairs({'arrivalPrecision','reverseAllowed','protect'})do R[k]=K[k] end
function R.sample(s)
 if not C.fixedRadarLayout then return E.legacy(s,D.read('down_0')) end
 if not G.lowest(s) or s.tilt>8 then return E.project(s,{}) end
 return E.project(s,D.scan(G.layout))
end
return R
