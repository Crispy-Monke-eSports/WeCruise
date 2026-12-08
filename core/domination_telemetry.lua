-- Role-specific read-only views. Keep the existing detailed Bridge snapshot
-- as a compatible envelope; neither client derives authority from telemetry.
local Events=require('domination_flight_events');local T={version=1}
local function pick(s,keys)
 local out={};for _,k in ipairs(keys) do out[k]=s[k] end;return out
end
function T.passenger(s)
 local out=pick(s,{'phase','flightId','departurePending','recovering','returning','radarReady',
 'arrivalHeading','centerClearance','clearanceModel','cruiseY','departureY','distanceRemaining',
 'elapsed','etaSeconds','gasVolume','groundClearance','heading','hoverClearance','progress','speed','x','y','z'})
 if s.destination then out.destination=pick(s.destination,{'x','z','label','clearance','heading'}) end
 if s.effectiveTarget then out.effectiveTarget=pick(s.effectiveTarget,{'x','z','label','clearance','heading'}) end
 if s.siteSearch then out.siteSearch=pick(s.siteSearch,{'stage','index','attempts'}) end
 if s.motors then out.motors=pick(s.motors,{'M1','M2','T1','S1','S2','S3','S4'}) end
 if s.gasZones then
  out.gasZones={};for _,n in ipairs({'FORE','MID_A','MID_B','AFT'}) do
   if s.gasZones[n] then out.gasZones[n]=pick(s.gasZones[n],{'capacity','volume'}) end
  end
 end
 return out
end
function T.audio(s)
 local out=pick(s,{'phase','flightId','departurePending','announcementsEnabled','audioRevision','audioBoot','audioSkipFlightId','audioSilent'})
 out.audioSkipEvents=Events.audioLedger({announcements=s.audioSkipEvents})
 out.domainEvents=Events.domainLedger(s.flightId,s.announcements)
 return out
end
function T.attach(s)
 s.clientStatusVersion=T.version;s.passengerView=T.passenger(s);s.audioView=T.audio(s);return s
end
return T
