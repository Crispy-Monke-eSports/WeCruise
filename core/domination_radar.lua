-- One downward Radar Mk.1 at the lowest hull block. Read-only.
-- Avionics 0.7.0: getContact() returns nil or {kind,distance,closingSpeed}; 10 ticks/sweep.
local R={}
local name,dev,lastPoll,lastSearch,reading,lastDistance,lastY,lastChange,lastTarget,range
local function finite(x)return type(x)=='number' and x==x and math.abs(x)<math.huge end
local function isRadar(n)
 local ok,t=pcall(peripheral.getType,n)
 return ok and t=='radar' and n:match('^ship_radar_down_%d+$')~=nil
end
local function find(now)
 lastSearch=now
 local matches={}
 for _,n in ipairs(peripheral.getNames()) do if isRadar(n) then matches[#matches+1]=n end end
 if #matches~=1 then return nil,#matches==0 and 'NO DOWN RADAR' or 'MULTIPLE DOWN RADARS' end
 local p=peripheral.wrap(matches[1]);if not p or type(p.getContact)~='function' or type(p.getRange)~='function' then return nil,'INVALID RADAR API' end
 local ok,r=pcall(p.getRange);if not ok or not finite(r) or r<2 then return nil,'INVALID RANGE' end
 name,dev,range=matches[1],p,r;lastDistance,lastY,lastChange,lastTarget=nil,nil,nil,nil
 return true
end
function R.sample(s)
 local now=s.time
 if s.tilt>8 then reading=nil;lastPoll=nil;lastDistance,lastY,lastChange,lastTarget=nil,nil,nil,nil;return {ready=false,kind="RADAR TILT"} end
 if dev and not peripheral.isPresent(name) then dev=nil;reading=nil;lastSearch=nil end
 if not dev then
  if lastSearch and now-lastSearch<2 and reading then return reading end
  local ok,why=find(now);if not ok then reading={ready=false,kind=why};return reading end
  lastPoll=nil
 end
 if lastPoll and now-lastPoll<0.15 and reading then
  -- Pose advances between radar sweeps; do not repeatedly integrate an old distance.
  if reading.kind=='terrain' then reading.clearance=s.y-reading.surfaceRefY end
  return reading
 end
 lastPoll=now
 local ok,c=pcall(dev.getContact)
 local function invalid(kind,ready)
  lastDistance,lastY,lastChange,lastTarget=nil,nil,nil,nil
  reading={ready=ready,kind=kind,name=name,range=range};return reading
 end
 if not ok then dev=nil;lastSearch=nil;return invalid('RADAR ERROR',false) end
 if c==nil then return invalid('NO RETURN',true) end
 if type(c)~='table' or not finite(c.distance) or c.distance<0 or c.distance>range+0.01 then return invalid('INVALID RETURN',false) end
 if c.kind~='terrain' then return invalid(tostring(c.kind or 'INVALID KIND'),true) end
 -- Ray starts 0.01 blocks outside block face; vertical projection, not slant range.
 local measured=(c.distance+0.01)*math.cos(math.rad(s.tilt))
 if lastDistance==nil or math.abs(c.distance-lastDistance)>0.00001 then
  lastDistance=c.distance;lastY=s.y;lastChange=now;lastTarget=s.y-measured
 elseif now-lastChange>2 and math.abs(s.y-lastY)>0.65 then
  reading={ready=false,kind='STALE RETURN',name=name,range=range};return reading
 end
 reading={ready=true,kind='terrain',name=name,range=range,raw=c.distance,measured=measured,
  surfaceRefY=lastTarget,clearance=s.y-lastTarget,closing=finite(c.closingSpeed) and c.closingSpeed or nil}
 return reading
end
return R
