local A={}
function A.finite(x) return type(x)=='number' and x==x and math.abs(x)<math.huge end
function A.clamp(x,a,b) return math.max(a,math.min(b,x)) end
function A.round(x) return x>=0 and math.floor(x+0.5) or math.ceil(x-0.5) end
function A.slew(x,y,r,dt) return x+A.clamp(y-x,-r*dt,r*dt) end
function A.angle(a,b) return (a-b+180)%360-180 end
function A.norm(x,y,z) return math.sqrt(x*x+y*y+(z or 0)^2) end
function A.xyz(v)
 assert(type(v)=='table','Missing vector')
 local x,y,z=v.x or v[1],v.y or v[2],v.z or v[3]
 assert(A.finite(x) and A.finite(y) and A.finite(z),'Invalid vector')
 return x,y,z
end
function A.quat(q)
 assert(type(q)=='table','Missing pose orientation')
 local w,x,y,z
 if A.finite(q.a) and type(q.v)=='table' then w=q.a;x,y,z=A.xyz(q.v)
 elseif q.w~=nil then w,x,y,z=q.w,q.x,q.y,q.z
 elseif q.r~=nil then w,x,y,z=q.r,q.i,q.j,q.k
 elseif q.i~=nil then w,x,y,z=q.a,q.i,q.j,q.k
 else w,x,y,z=q.a,q.b,q.c,q.d end
 assert(A.finite(w) and A.finite(x) and A.finite(y) and A.finite(z),'Invalid quaternion')
 local n=math.sqrt(w*w+x*x+y*y+z*z);assert(n>0 and A.finite(n),'Invalid quaternion norm')
 return {w=w/n,x=x/n,y=y/n,z=z/n}
end
function A.conj(q) return {w=q.w,x=-q.x,y=-q.y,z=-q.z} end
function A.mul(a,b)
 return {w=a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z,x=a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,y=a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,z=a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w}
end
function A.rot(q,x,y,z)
 local v=A.mul(A.mul(q,{w=0,x=x,y=y,z=z}),A.conj(q));return v.x,v.y,v.z
end
-- Shortest rotation vector in degrees; invariant to quaternion sign flips.
function A.rotation(q)
 local sign=q.w<0 and -1 or 1
 local n=A.norm(q.x,q.y,q.z)
 if n<1e-10 then return 0,0,0 end
 local k=sign*math.deg(2*math.atan2(n,math.abs(q.w)))/n
 return q.x*k,q.y*k,q.z*k
end
function A.orientation(q)
 local ux,uy,uz=A.rot(A.conj(q),0,1,0)
 local fx,_,fz=A.rot(q,0,0,1)
 return math.deg(math.atan2(-uz,uy)),math.deg(math.atan2(ux,uy)),math.deg(math.atan2(fx,fz)),math.deg(math.acos(A.clamp(uy,-1,1)))
end
return A
