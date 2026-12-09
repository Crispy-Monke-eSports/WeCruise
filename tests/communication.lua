package.path='core/?.lua;'..package.path;table.unpack=table.unpack or unpack;math.atan2=math.atan2 or math.atan
os.getComputerID=function()return 2 end
local B=require('domination_bus')
local G=require('domination_communication');local g=G.new('session')
local function cmd(id,seq,action,data,session,utc,started)
 return {id=id,sequence=seq,command=action,data=data,commandVersion=B.commandVersion,coreSession=session or 'session',issuedAt=utc or 1000,clientStartedUtc=started or 1}
end
assert(g:admit(cmd('plan',1,'plan',{x=5,z=6,clearance=1,extra={secret=99}}),1000,0))
assert(g:admit(cmd('depart',2,'depart',{planId='plan',planRevision=1}),1000,0))
local accepted,urgent=g:admit(cmd('hold',3,'hold'),1000,0);assert(accepted and urgent)
assert(g:take(1000).id=='hold' and not g:take(1000),'priority HOLD discards older queued motion')
assert(g.cache["0:plan"].state=='REJECTED' and g.cache["0:depart"].state=='REJECTED')
g:complete(g.pending["0:hold"],true,'held')
assert(not g:admit(cmd('depart',2,'depart'),1000,0),'duplicate returns cached rejection')
assert(not g:admit(cmd('old',1,'hold'),1000,0),'old sequence rejected')
assert(not g:admit(cmd('wrong',4,'hold',nil,'old'),1000,0),'old session rejected')
assert(not g:admit(cmd('expired',4,'hold',nil,nil,1),40000,0),'expired rejected')
assert(g:admit(cmd('mute',4,'set_announcements',{enabled=false}),1000,0));local m=g:take(1000)
assert(m.data.enabled==false,'false payload preserved')
g:complete(m,true,'muted')
for i=5,20 do assert(g:admit(cmd('q'..i,i,'ping'),1000,0))end
assert(not g:admit(cmd('overflow',21,'ping'),1000,0),'bounded queue')
assert(g:admit(cmd('urgent',22,'hold'),1000,0))
assert(g:take(1000).id=='urgent' and not g:take(1000))
assert(g:admit(cmd('search',23,'arrival.authorize_search',{planId='p',planRevision=4,arrivalDecisionId='p:1',radius=9999}),1000,0))
local search=g:take(1000);assert(search.data.planId=='p' and search.data.planRevision==4 and search.data.arrivalDecisionId=='p:1' and search.data.radius==nil)
print('PASS: communication admission, bounded queues, priority HOLD, duplicates and expiry')

local multi=G.new('session')
assert(multi:admit(cmd('same',5,'ping'),1000,10))
assert(multi:admit(cmd('same',1,'ping'),1000,11),'independent sender sequences')
local a=multi:take(1000);local b=multi:take(1000);assert(a.source==10 and b.source==11)
multi:complete(a,true,'A');multi:complete(b,true,'B')
for i=1,4 do local r=assert(multi:nextResponse());assert(r.to==((i%2==1) and 10 or 11),'reply addressed to originating Bridge') end
assert(not multi:admit(cmd('same',5,'ping'),1000,10),'duplicate is not executed')
assert(multi:admit(cmd('queued',6,'plan'),1000,10))
assert(multi:admit(cmd('hold-other',2,'hold'),1000,11))
assert(multi:take(1000).source==11 and not multi:take(1000),'HOLD clears global queue')
print('PASS: independent Bridge sequences, request namespaces and addressed replies')

local rebooted=G.new('session')
assert(rebooted:admit(cmd('first',50,'ping'),1000,12))
local f=assert(rebooted:take(1000));rebooted:complete(f,true)
assert(rebooted:admit(cmd('new-boot',1,'ping',nil,nil,2000,2000),2000,12))
assert(not rebooted:admit(cmd('in-flight-old-boot',51,'hold',nil,nil,1500),2000,12))
assert(rebooted:take(2000).command=='ping')
assert(not rebooted:admit(cmd('future',2,'hold',nil,nil,9000,2000),2000,12))
assert(not rebooted:admit(cmd('invalid-sender',2,'hold'),2000,nil))

local sends,broadcasts,modems=0,0,{}
peripheral={getType=function(side)return (side=='back' or side=='top') and 'modem' end,
 wrap=function(side)return {isWireless=function()return side=='back'end}end}
rednet={open=function(side)modems[side]=true end,
 send=function(id,p,proto)sends=sends+1;assert(id==9 and p.to==id and proto==B.protocol);return true end,
 broadcast=function(p,proto)broadcasts=broadcasts+1;assert(p.to==nil and proto==B.protocol)end}
assert(B.open()=='MIXED' and modems.back and modems.top)
assert(B.send(9,'ack',{}) and sends==1 and broadcasts==0,'one addressed Rednet message')
B.broadcast('status',{})
assert(sends==1 and broadcasts==1,'one Rednet status broadcast')
assert(not B.decode('modem_message','back',47821,47821,{}))
print('PASS: Bridge incarnation replay fence and one Rednet transport')
