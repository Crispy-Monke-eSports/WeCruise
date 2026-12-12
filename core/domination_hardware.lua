-- Read-only HAL for the seven rotation controllers, bearings and 42 burners.
-- No actuator writes or health/mission decisions. The caller owns timestamps
-- around the complete device/revision observation and partial row on error.
local C=require('domination_config')
local H={}
local function optional(dev,k)
 if not dev or type(dev[k])~='function' then return nil,'unsupported' end
 local ok,v=pcall(dev[k]);if not ok then return nil,tostring(v) end;return v
end
local function parallelJobs(jobs)
 if #jobs>0 then parallel.waitForAll(table.unpack(jobs)) end
end
function H.motor(motor,row)
 local dev=peripheral.wrap(C.motorPrefix..C.motors[motor])
 row.connected=not not dev
 row.commandable=not not (dev and type(dev.setTargetSpeed)=='function')
 assert(dev,'not connected')
 parallelJobs({function() row.target,row.targetError=optional(dev,'getTargetSpeed') end,
  function() row.speed=optional(dev,'getSpeed') end,
  function() row.overstress=optional(dev,'isOverstressed') end,
  function() row.hasSource=optional(dev,'hasSource') end,
  function() row.network=optional(dev,'getNetworkId') end,
  function() row.anchor=optional(dev,'getSubnetworkAnchorId') end})
end
function H.kineticMeters()
 local rows,jobs={},{}
 for id,spec in pairs(C.kineticMeters) do
  local net,meter=id,spec
  jobs[#jobs+1]=function()
   local ok,dev=pcall(peripheral.wrap,meter.name)
   if ok and dev then
    local started=os.clock();local id=optional(dev,'getNetworkId')
    if id~=nil then
     local used,capacity
     parallelJobs({function() used=optional(dev,'getStress') end,function() capacity=optional(dev,'getStressCapacity') end})
     if optional(dev,'getNetworkId')==id then
      rows[id]={used=used,capacity=capacity,impact=meter.impact,idle=meter.idle,provisional=meter.provisional,surveyNetwork=net,started=started,finished=os.clock()}
     end
    end
   end
  end
 end
 parallelJobs(jobs)
 return rows
end
function H.motorBearing(name,row)
 local b=assert(peripheral.wrap(name),'configured bearing missing')
 row.rotation=optional(b,'getRotationSpeed');row.thrust=optional(b,'getThrust')
end
function H.bearingRows()
 local jobs,rows={},{}
 for _,n in ipairs(peripheral.getNames()) do if n:match('^ship_propeller_bearing_') then
  local bn=n;jobs[#jobs+1]=function()
   local b=peripheral.wrap(bn);local r={started=os.clock()};rows[bn]=r
   parallelJobs({function() r.rotationStarted=os.clock();r.rotation=optional(b,'getRotationSpeed');r.rotationFinished=os.clock() end,
    function() r.thrustStarted=os.clock();r.thrust=optional(b,'getThrust');r.thrustFinished=os.clock() end,
    function() r.anchor=optional(b,'getSubnetworkAnchorId') end})
   r.finished=os.clock()
  end
 end end
 parallelJobs(jobs)
 return rows
end
function H.burnerNames()
 local found={};for _,n in ipairs(peripheral.getNames()) do if n:match(C.burnerPrefix) then found[#found+1]=n end end
 table.sort(found);return found
end
local function chamber(b,row)
 row.sharedStarted=os.clock()
 parallelJobs({function() row.volume=optional(b,'getBalloonFilledVolume') end,
  function() row.volumeTarget=optional(b,'getBalloonTargetVolume') end,
  function() row.capacity=optional(b,'getBalloonCapacity') end,
  function() row.lift=optional(b,'getBalloonLift') end,
  function() row.change=optional(b,'getBalloonVolumeChange') end})
 row.sharedFinished=os.clock()
end
function H.burnerChamber(name,row)
 local b=assert(peripheral.wrap(name),'missing');chamber(b,row)
end
function H.burner(name,row,onTarget,acceptTarget,shared)
 local b=assert(peripheral.wrap(name),'missing')
 local ok,target=pcall(b.getTargetAmount)
 if not ok or (acceptTarget and not acceptTarget(target)) then
  row.targetRetried=true
  ok,target=pcall(b.getTargetAmount)
 end
 if not ok then error(target,0) end
 row.target=target
 -- Preserve the previous validation/readback ordering; onTarget is a pure
 -- caller-side policy callback and receives no peripheral handle.
 if onTarget then onTarget(row.target) end
 parallelJobs({function() row.active=optional(b,'isActive') end,
  function() row.attached=optional(b,'hasBalloon') end,
  function() row.signal=optional(b,'getSignalStrength') end,
  function() row.output=optional(b,'getGasOutput') end,
  function() if shared~=false then chamber(b,row) end end})
end
return H
