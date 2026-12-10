package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config')
local M=require('domination_mission')
local R=require('domination_radar')
local V=require('domination_vertical')

-- Reproduce the Recorder case: approved direct route, departure from above
-- cruise altitude, then lift hold on the first attempt to descend.
local s={x=427,y=218,z=190,heading=177.3,tilt=0,vyWorld=0,speed=0,yawRate=0,time=1,pressure=.61,
 q={w=1,x=0,y=0,z=0},unitScale=true,pivot={20481039.5,118.854527,20485128.5},
 vxWorld=0,vzWorld=0,dt=.1,pitchRate=0,rollRate=0,
 physics={mass=C.referenceMass,time=1,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}}
local m=M.new()
assert(M.start(m,{x=433,z=63,clearance=1,heading=0,label='Base'},s))
m.flightId='regression';m.phase='ALT_HOLD';m.effectiveCruiseY=C.cruiseY
local gas={ready=true,full=false}
local diag={collective=50,saturated=false}
local function step(t,down)
 s.time=t;s.physics.time=t;gas.time=t
 local rows={}
 for n,p in pairs(R.layout) do
  local lower=n:match('^down')
  rows[n]={raw=lower and (105+p[2]-.01) or 256,range=256,kind=lower and 'terrain' or 'NO RETURN'}
 end
 s.radar=R.project(s,rows)
 if down=='missing' then s.radar.time=t-2
 elseif down=='close' then s.radar.groups.down.distance=1 end
 return M.step(m,s,gas,diag,t)
end
s.vyWorld=-.51
local g=step(10)
assert(m.liftHold and not m.reserveReady and g.y==s.y and g.descentLimit==0 and not g.travel)
s.vyWorld=0
g=step(11)
assert(m.reserveReason=='DWELL' and g.descentLimit==0 and not g.travel)
g=step(11+C.liftReserveDwell+.1)
assert(m.reserveReady and m.liftHold and g.y==C.cruiseY and g.descentLimit==.20)
assert(g.rotationBlocked and g.brakeOnly and not g.travel and not g.alignTurn)
assert(V.goal(s,g)==-.20)
g=step(11+C.liftReserveDwell+.2,'missing')
assert(not g.travel and g.descentLimit==0 and V.goal(s,g)>=0)
g=step(11+C.liftReserveDwell+.3,'close')
assert(not g.travel and g.descentLimit==0 and V.goal(s,g)>=0)
diag.collective=56
g=step(11+C.liftReserveDwell+.4)
assert(m.liftHold and not m.reserveReady and m.reserveReason=='COLLECTIVE_HIGH' and g.descentLimit==0 and not g.travel)
diag.collective=50
local t=12+C.liftReserveDwell
step(t)
g=step(t+C.liftReserveDwell+.1)
assert(m.reserveReady and m.liftHold and V.goal(s,g)==-.20)
s.y=C.cruiseY+.25;s.vyWorld=-.18
g=step(t+C.liftReserveDwell+.2)
assert(m.reserveReady and not m.liftHold and g.travel,'resume ordinary cruise only after the height recovers')
assert(m.flightId=='regression','recovery must preserve the authorized flight')
print('PASS: lift hold admits guarded vertical recovery, reblocks on poor reserve/radar, and resumes the same route')
