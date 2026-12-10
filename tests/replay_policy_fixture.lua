-- Generate a synthetic but real Lua policy/recorder-context fixture for the
-- Python replay integration. Not a real measured flight.
if arg[1]~='emit' then print('SKIP: fixture generator for Python replay test');return end
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local A=require('domination_math');local C=require('domination_config');local Est=require('domination_estimator')
local Flight=require('domination_flight_manager');local Safety=require('domination_safety')
local Context=require('domination_replay_context');local E=require('domination_environment');local R=require('domination_radar')
local State=require('domination_state');local Z=require('domination_balloons')
local function json(v)
 local t=type(v)
 if t=='nil' or (t=='number' and not A.finite(v)) then return 'null'
 elseif t=='number' then return string.format('%.17g',v)
 elseif t=='boolean' then return tostring(v)
 elseif t=='string' then return '"'..v:gsub('[%z\1-\31\\"]',function(c)return string.format('\\u%04x',c:byte())end)..'"' end
 assert(t=='table')
 local n,count=#v,0;local array=true
 for k in pairs(v)do count=count+1;if type(k)~='number' or k%1~=0 or k<1 or k>n then array=false end end
 local out={}
 if array and n==count and n>0 then for i=1,n do out[i]=json(v[i])end;return '['..table.concat(out,',')..']' end
 for k,x in pairs(v)do if not (type(x)=='number' and not A.finite(x)) then out[#out+1]=json(tostring(k))..':'..json(x) end end
 return '{'..table.concat(out,',')..'}'
end
local sequence=0;local session='s';local now=1
local function emit(stream,data)
 sequence=sequence+1
 print(json({flightId='fixture',sessionId=session,sequence=sequence,time=now,stream=stream,data=data}))
end
local braking={version=1,main=.6,side=.4,coefficient=.2}
local est=Est.new(function() return braking end);local flight=Flight.new();local sv=Safety.new()
local pose={time=1,x=0,y=185,z=0,heading=0,tilt=0,pitch=0,roll=0,pitchRate=0,rollRate=0,yawRate=0,speed=0,rate=0,
 vxWorld=0,vyWorld=0,vzWorld=0,dt=.1,pressure=1,q={w=1,x=0,y=0,z=0},pivot={20481039.5,118.854527,20485128.5},unitScale=true,poseValid=true}
local gas={ready=true,full=false,time=1};local diag={collective=48,saturated=false}
local gasState={zones={},totalTarget=0,degraded=false};local previous
for _,k in ipairs(Z.order) do local volume=math.floor(Z.zones[k].capacity*.8);gasState.zones[k]={volume=volume,commanded=volume};gasState.totalTarget=gasState.totalTarget+volume end
local function sample(i)
 now=i;pose.time=i;pose.physics={time=i,mass=C.referenceMass,inertia={{1,0,0},{0,C.referenceYawInertia,0},{0,0,1}}}
 local s=est:publishPose(pose,i,i)
 local raw={};for k,p in pairs(R.layout)do local down=k:match('^down');raw[k]={raw=down and 100+p[2]-.01 or 256,range=256,kind=down and 'terrain' or 'NO RETURN'}end
 local scan=E.project(s,raw);assert(est:publishRadar(scan,s,flight.generation,flight.generation,i,i))
 s=est:view()
 local plain=State.copy(s);plain.radar=nil;plain.physics=nil;emit('pose',plain)
 emit('radar',{snapshot=est:radarView(),poseTime=s.time,poseRevision=s.poseRevision,measurementStarted=i,measurementFinished=i,generation=flight.generation,discarded=false})
 emit('physics',{physics=s.physics,braking=s.braking})
 return s
end
local s=sample(1)
assert(flight:plan({x=0,z=4000,clearance=1,heading=0},s,'fixture'))
assert(flight:clearance({planId='fixture',planRevision=1},s))
for i=2,6 do
 s=sample(i);gas.time=i
 if i==5 then flight:hold(s,'fixture HOLD',true) end
 local before=Context.navigation(flight,s,gas,diag,now,nil);before.ordinal=i-1
 local goal,_,proposal=flight:step(s,gas,diag,now)
 before.goal=State.copy(goal);before.proposal=State.copy(proposal);before.afterGeneration=flight.generation
 -- Post-state intentionally lives only in the normal mission field.
 assert(flight:publishIntent(goal,flight.generation,now,s.sensorRevision,proposal))
 emit('navigation',{replay=before,mission=flight:view(),intent=flight:intent(now),generation=flight.generation})
 local contract=flight:contract()
 local ctx={generation=contract.generation,movementAuthorized=contract.movementAuthorized,activeRoute=flight:view().dest~=nil,
  bootResume=flight.bootResume,holdPending=flight.holdPending,faultLatched=flight.faultLatched,hasIntent=flight:hasIntent(),health={}}
 local intent=flight:intent(now)
 local input=Context.safety(s,intent,ctx,now);local _,decision=sv:evaluate(s,intent,ctx,now)
 ctx.health.blockDrive=true -- proves detached context
 assert(not input.context.health.blockDrive)
 emit('safety',{replay=input,decision=decision})
 local g={x=s.x,z=s.z,y=s.y+(i%2==0 and 1 or -1),heading=s.heading,alignmentHold=true}
 local fast={collective=45+i,saturated=false,severe=false,goalY=g.y,desiredV=.1,verticalMode='ALIGN_HOLD',controlTime=s.time,pitchDemand=i,appliedMain=0}
 local replay=Context.gas(gasState,s,g,fast,previous,.5,now)
 local targets,plan=Z.plan(gasState,s,g,fast,previous,.5);assert(targets)
 replay.targets=targets;previous=plan
 emit('balloons',{replay=replay,plan=plan})
end
