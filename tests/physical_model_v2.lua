-- Own model derived from verified physical/API behaviour. No mod code or
-- binaries. Raw force and simulated response are not flight authorization.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local C=require('domination_config');local A=require('domination_math')
local Mix=require('domination_mixer');local S=require('domination_sensors')
local profile=require('domination_rotor_profile').rotors
local function near(a,b,t) assert(math.abs(a-b)<t, tostring(a)..' ~= '..tostring(b)) end
for _,kind in ipairs({'lift','main','side'}) do
 local gain=C.rotorForcePerDegree[kind]
 near(gain,(2/3)*C.rotorSailPower[kind]^1.5,.0001)
 assert(Mix.rotorResponse(kind,0,100,0)==0)
 local one=Mix.rotorResponse(kind,0,100,20)
 assert(one>0 and one<100)
 near(Mix.rotorResponse(kind,Mix.rotorResponse(kind,0,100,8),100,12),one,1e-10)
 local reversed=Mix.rotorResponse(kind,100,-100,20)
 assert(reversed<0 and reversed>-100)
end
assert(Mix.rotorResponse('side',0,100,20)>Mix.rotorResponse('main',0,100,20))
assert(Mix.rotorResponse('main',0,100,20)>Mix.rotorResponse('lift',0,100,20))
local rows,commands={},{}
for n,suffixes in pairs(C.bearingGroups) do
 local kind=C.liftSign[n] and 'lift' or n=='T1' and 'side' or 'main'
 commands[n]=C.liftSign[n] and -48 or 0
 for _,suffix in ipairs(suffixes) do
  local normal=profile[suffix].axialMin>0 and 1 or -1
  local force=C.liftSign[n] and 10*C.rotorForcePerDegree[kind] or 0
  rows['ship_propeller_bearing_'..suffix]={rotation=force/C.rotorForcePerDegree[kind],thrust=-normal*force}
 end
end
local pred=Mix.rotorForecast(rows,commands,20,nil,1,1.1)
assert(pred.quality=='MODEL_SHADOW' and not pred.usableForMotion)
local n=0
for _,row in pairs(pred.rows) do n=n+1;if row.kind=='lift' then assert(row.predicted>row.actual and row.predicted<row.steady) end end
assert(n==12)
rows.ship_propeller_bearing_fore_port_0.thrust=0
assert(Mix.rotorForecast(rows,commands,20,nil,1,1.1).quality=='PARTIAL')
assert(Mix.rotorForecast(rows,commands,20,nil,1,6).quality=='UNKNOWN')
local s={time=2,x=3,y=4,z=5,q={w=1,x=0,y=0,z=0},physics={mass=13152.125}}
local body={vWorld={x=1,y=2,z=3},wWorld={x=0,y=.1,z=0},position={x=3,y=4,z=5},mass=13152.125}
local b=S.bodyEvidence(body,s,1.98,2.01)
assert(b.quality=='OBSERVED_SHADOW' and not b.usableForMotion)
near(b.angularBodyDegrees[2],math.deg(.1),1e-10)
assert(S.bodyEvidence(body,s,1,2).reason=='TIME_SKEW')
body.mass=100
assert(S.bodyEvidence(body,s,1.98,2.01).reason=='MASS_MISMATCH')
print('PASS: independent body evidence and signed rotor dynamics')
