package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
local G=require('domination_communication');local g=G.new('session')
local function cmd(id,seq,action,data,session,utc)
 return {id=id,sequence=seq,command=action,data=data,commandVersion=3,coreSession=session or 'session',issuedAt=utc or 1000}
end
assert(g:admit(cmd('plan',1,'plan',{x=5,z=6,clearance=1,extra={secret=99}}),1000))
assert(g:admit(cmd('depart',2,'depart',{planId='plan',planRevision=1}),1000))
local accepted,urgent=g:admit(cmd('hold',3,'hold'),1000);assert(accepted and urgent)
assert(g:take(1000).id=='hold' and not g:take(1000),'priority HOLD discards older queued motion')
assert(g.cache.plan.state=='REJECTED' and g.cache.depart.state=='REJECTED')
g:complete(g.pending.hold,true,'held')
assert(not g:admit(cmd('depart',2,'depart'),1000),'duplicate returns cached rejection')
assert(not g:admit(cmd('old',1,'hold'),1000),'old sequence rejected')
assert(not g:admit(cmd('wrong',4,'hold',nil,'old'),1000),'old session rejected')
assert(not g:admit(cmd('expired',4,'hold',nil,nil,1),40000),'expired rejected')
assert(g:admit(cmd('mute',4,'set_announcements',{enabled=false}),1000));local m=g:take(1000)
assert(m.data.enabled==false,'false payload preserved')
g:complete(m,true,'muted')
for i=5,20 do assert(g:admit(cmd('q'..i,i,'ping'),1000))end
assert(not g:admit(cmd('overflow',21,'ping'),1000),'bounded queue')
assert(g:admit(cmd('urgent',22,'hold'),1000))
assert(g:take(1000).id=='urgent' and not g:take(1000))
print('PASS: communication admission, bounded queues, priority HOLD, duplicates and expiry')
