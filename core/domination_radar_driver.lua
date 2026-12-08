-- Radar hardware driver. No hull, navigation or collision policy.
local A=require('domination_math')
local D={}
function D.read(n)
 local row={name=n,started=os.clock(),kind='UNKNOWN'}
 local ok,c,r=pcall(function()
  local name='ship_radar_'..n;assert(peripheral.getType(name)=='radar','radar unavailable')
  local p=assert(peripheral.wrap(name),'radar missing')
  row.contactStarted=os.clock();local contact=p.getContact();row.contactFinished=os.clock()
  row.rangeStarted=os.clock();local range=p.getRange();row.rangeFinished=os.clock()
  return contact,range
 end)
 row.finished=os.clock()
 if not ok or not A.finite(r) or r<2 then row.error=not ok and tostring(c) or 'Invalid range';return row end
 row.range=r
 if c==nil then row.raw=r;row.kind='NO RETURN';return row end
 if type(c)~='table' or not A.finite(c.distance) or c.distance<0 or c.distance>r+.01 or (c.kind~='terrain' and c.kind~='ship') then
  row.error='Invalid contact';return row
 end
 row.raw=c.distance;row.rawDistance=c.distance;row.kind=c.kind
 return row
end
function D.scan(layout)
 local rows,jobs={},{}
 for n in pairs(layout)do local name=n;jobs[#jobs+1]=function()rows[name]=D.read(name)end end
 if parallel and parallel.waitForAll then parallel.waitForAll(table.unpack(jobs)) else for _,job in ipairs(jobs)do job()end end
 return rows
end
return D
