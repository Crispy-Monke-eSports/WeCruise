-- Route identity survives leg changes; no geometry is duplicated or
-- created merely by an execution pause. A new destination invalidates it.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local B=require('domination_approach_path')
local m={dest={x=0,z=700,clearance=10},arrivalHeading=90,started=1,flightId='test'}
local s={x=0,y=185,z=0,heading=90,time=1,speed=0}
local route=B.route(m,s);assert(route.stage=='CLEARANCE' and route.directLength==700)
local p=B.plan(s,{x=0,z=280,heading=0},64);assert(p)
B.installLeg(m,s,'DEPARTURE',p)
local ref=B.track(p,s);local speed=B.reference(p,ref,s,2,.08,.45,3,256)
assert(speed.speed>=0 and speed.speed<=2 and speed.remaining==p.length-p.progress)
B.describeRoute(m,s,{brakeOnly=true})
assert(m.routeV2.id==route.id and m.routeV2.execution=='SERVICE_STOP' and m.departCurve==p)
B.releaseLeg(m,'DEPARTURE','JOINED');m.phase='CRUISE'
B.describeRoute(m,s,{travel=true})
assert(m.routeV2.id==route.id and m.routeV2.stage=='TRANSIT' and not m.departCurve)
local terminal=B.plan({x=0,z=300,heading=0},m.dest and {x=0,z=700,heading=90},64)
B.installLeg(m,s,'TERMINAL',terminal)
assert(m.routeV2.legRevision==2 and m.routeV2.id==route.id and not m.departCurve and m.approachCurve==terminal)
m.dest.x=1;assert(B.route(m,s).id~=route.id)
m.dest=nil;assert(not B.route(m,s) and not m.routeV2)
print('PASS: shared route lifecycle, reference and destination revision')
