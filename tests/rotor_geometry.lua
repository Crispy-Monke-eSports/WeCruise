package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local G=require('domination_geometry');local C=require('domination_config');local H=require('domination_static_hull');local Old=require('domination_hull_profile')
local s={x=0,y=120,z=0,pivot={C.radarOrigin[1],C.radarOrigin[2]+18,C.radarOrigin[3]},q={w=1,x=0,y=0,z=0},unitScale=true,heading=0,tilt=0}
local function point(x,z)
 return G.terrainLocal(s,{x=x,y=100,z=z},0,0,0)
end
local function near(a,b)return math.abs(a-b)<1e-8 end
local n=0
for name,b in pairs(G.rotorProfile) do n=n+1;assert(b.radiusSquared>0 and b.axialMax-b.axialMin==1) end
assert(n==12)
local p=point(25.5,30.5)
assert(near(p.rotorOffset,11-18),'signed downward lift slab')
p=point(16.5,30.5)
assert(p.exactRotorOffset==nil and p.rotorOffset~=nil,'uncertainty patch intersects measured lift sweep')
p=point(15.5,30.5)
assert(p.rotorOffset==nil,'old inflated lift radius is not used')
p=point(10.5,-32.5)
assert(near(p.exactRotorOffset,13.5-math.sqrt(42.5)-18),'main rotor vertical sweep')
p=point(4.5,-35.5)
assert(near(p.exactRotorOffset,13.5-math.sqrt(48.5)-18),'side rotor signed slab')
local changed=0
for z,row in pairs(H.lowerRows) do for x=-33,33 do
 local a,b=Old.column(x,z),H.column(x,z)
 if a~=b then
  changed=changed+1
  assert(a and (not b or b>a),'removing rotor blocks never lowers static underside')
  local v=point(x+.5,z+.5)
  assert(v.exactRotorOffset and v.exactRotorOffset<=a-18+1e-8,'removed static face still covered by sweep')
 end
end end
assert(changed>0)
for name,p in pairs(C.radarLayout) do if name:match('^down') then
 local q=point(p[1]+.5,p[3]+.5);assert(q.exactStaticOffset and q.exactStaticOffset<=p[2]-18)
end end
-- Logical rotation point is live, not fixed to the original hull's COM.
local old=point(25.5,30.5)
s.pivot[2]=s.pivot[2]+2
local moved=point(25.5,30.5)
assert(near(moved.rotorOffset,old.rotorOffset-2),'moving COM transforms rotor geometry')
print('PASS: measured signed rotor sweeps, removed lower faces still protected, current radar mounts and live pivot')
