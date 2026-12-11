package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local G=require('domination_geometry');local C=require('domination_config');local H=require('domination_static_hull')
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
assert(near(p.exactRotorOffset,13.5-math.sqrt(32.5)-18),'main rotor vertical sweep')
p=point(4.5,-35.5)
assert(near(p.exactRotorOffset,13.5-math.sqrt(6.5)-18),'side rotor signed slab')
assert(H.occupiedBlocks==32715 and H.occupiedColumns==3502)
assert(H.sourceSha256==G.profileSourceSha256)
assert(H.column(33,31)==nil,'unoccupied current static column must not become a collision')
assert(H.column(10,-33)==7,'current lower static face')
for name,p in pairs(C.radarLayout) do if name:match('^down') then
 local q=point(p[1]+.5,p[3]+.5);assert(q.exactStaticOffset and q.exactStaticOffset<=p[2]-18)
end end
-- Logical rotation point is live, not fixed to the original hull's COM.
local old=point(25.5,30.5)
s.pivot[2]=s.pivot[2]+2
local moved=point(25.5,30.5)
assert(near(moved.rotorOffset,old.rotorOffset-2),'moving COM transforms rotor geometry')
local zero=assert(G.yawSweep(s,0,0))
for _,v in pairs(zero) do assert(v<1e-8) end
local a=assert(G.yawSweep(s,0,10));local b=assert(G.yawSweep(s,0,90))
for n,v in pairs(a) do assert(v>=0 and b[n]+1e-8>=v,'sweep support grows monotonically with interval') end
local reverse=assert(G.yawSweep(s,-90,0));assert(reverse.port>0 and b.starboard>0)
local before=G.sweepStats();reverse.port=-999
local copy=G.yawSweep(s,-90,0);assert(copy.port>0 and G.sweepStats().hits==before.hits+1,'pure cached result detached')
s.pivot[1]=s.pivot[1]+1;G.yawSweep(s,-90,0);assert(G.sweepStats().misses==before.misses+1,'pivot mutation invalidates')
local start=os.clock();local stats=G.sweepStats()
for i=1,500 do G.yawSweep(s,-90,0) end
local elapsed=os.clock()-start;assert(G.sweepStats().hits-stats.hits==500)
print(string.format('Geometry cache: 500 repeated calls, 0 recomputations, %.6f s host CPU',elapsed))
print('PASS: measured signed rotor sweeps, current static faces and empty columns, current radar mounts and live pivot')
