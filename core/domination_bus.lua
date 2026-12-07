local B={protocol='wecruise.lz01.fcs.2',ship='LZ 01 Domination',operator='WeCruise',group='A part of WeAB group'}
-- Dedicated raw modem channel, separate from Rednet. Same command IDs on both transports.
local CHANNEL=47821
local RAW_TAG='WECRUISE_LZ01_RAW_V1'
local links={}
function B.open()
 local wireless,wired={},{}
 for _,side in ipairs({'left','right','top','bottom','front','back'}) do
  if peripheral.getType(side)=='modem' then
   local m=peripheral.wrap(side)
   if m.isWireless() then wireless[#wireless+1]=side else wired[#wired+1]=side end
  end
 end
 local chosen=#wireless>0 and wireless or wired
 assert(#chosen>0,'Attach a modem directly to this computer')
 -- Rednet telemetry must reach both wireless clients and the wired audio PC.
 for _,side in ipairs(wireless) do rednet.open(side) end
 for _,side in ipairs(wired) do rednet.open(side) end
 links={}
 for _,side in ipairs(chosen) do
  local m=peripheral.wrap(side);m.open(CHANNEL);links[side]=m
 end
 if #wireless>0 and #wired>0 then return 'MIXED' end
 return #wireless>0 and 'WIRELESS' or 'WIRED'
end
function B.packet(kind,body,to)return {system='LZ01_DOMINATION',version=2,kind=kind,body=body,to=to} end
function B.valid(p,k)return type(p)=='table' and p.system=='LZ01_DOMINATION' and p.version==2 and p.kind==k and type(p.body)=='table' and (p.to==nil or p.to==os.getComputerID()) end
-- Addressed broadcast fallback: same command ID, receiver deduplicates.
-- Keep telemetry protocol unchanged for existing passenger displays.
function B.send(id,k,b)
 local packet=B.packet(k,b,id)
 local called,ok=pcall(rednet.send,id,packet,B.protocol)
 local broadcastOK=pcall(rednet.broadcast,packet,B.protocol)
 local rawOK=false
 for _,m in pairs(links) do
  local sent=pcall(m.transmit,CHANNEL,CHANNEL,{tag=RAW_TAG,from=os.getComputerID(),packet=packet})
  rawOK=rawOK or sent
 end
 return (called and ok) or broadcastOK or rawOK
end
-- Normalize the two event formats; only our raw channel/envelope is accepted.
function B.decode(ev,a,b,c,d)
 if ev=='rednet_message' and c==B.protocol then return a,b,'REDNET' end
 if ev=='modem_message' and links[a] and b==CHANNEL and c==CHANNEL and type(d)=='table' and d.tag==RAW_TAG and type(d.from)=='number' and type(d.packet)=='table' then
  return d.from,d.packet,'RAW'
 end
end
function B.broadcast(k,b)rednet.broadcast(B.packet(k,b),B.protocol)end
function B.num(n,fmt)return type(n)=='number' and string.format(fmt or '%.1f',n) or '--' end
function B.time(n)if type(n)~='number' then return '--' end;n=math.max(0,math.floor(n+0.5));return string.format('%02d:%02d',math.floor(n/60),n%60)end
function B.clip(t,n)return tostring(t or ''):sub(1,math.max(0,n))end
function B.write(w,x,y,t,fg,bg)
 local W,H=w.getSize();if y<1 or y>H or x>W then return end
 t=tostring(t);if x<1 then t=t:sub(2-x);x=1 end
 if fg then w.setTextColor(fg) end;if bg then w.setBackgroundColor(bg) end
 w.setCursorPos(x,y);w.write(B.clip(t,W-x+1))
end
return B
