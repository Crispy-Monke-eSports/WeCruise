-- World-backed evidence: actual starboard proximity at base versus a
-- hypothetical exhaustion of signed stopping distance. Diagnostic only.
package.path='core/?.lua;'..package.path;math.atan2=math.atan2 or math.atan
local P=require('domination_performance')
local Motion=P.motionPolicy
local rows={}
for _,n in ipairs({'fore','aft','port','starboard','up','down'}) do rows[n]={available=100,standOff=4,velocity=0,serviceStop=0} end
-- be64014, session 570.35: raw side contact at world (396,80.969,62.518);
-- corrected gap and outward velocity from actual safetyResult.
rows.starboard={available=3.24727364820364,standOff=4,velocity=0,serviceStop=0}
local a=Motion.axisEvidence(rows,true)
assert(a.axes.starboard.grade=='STANDOFF_RESTRICTED' and a.axes.starboard.stoppingMargin>3 and #a.threats==0 and not a.usableForMotion)
-- Actual down constraint at 557.8 (required=3.72827 includes 3 block reserve).
rows.down={available=2.9305694623469765,standOff=3,velocity=.2816162109375,serviceStop=.7282720039243564}
a=Motion.axisEvidence(rows,true)
assert(a.axes.down.grade=='STANDOFF_RESTRICTED' and #a.restrictions==2)
rows.down.serviceStop=3.1
a=Motion.axisEvidence(rows,true)
assert(a.axes.down.grade=='STOP_MARGIN_EXHAUSTED' and a.threats[1]=='down')
rows.port.available=nil
a=Motion.axisEvidence(rows,true)
assert(a.quality=='UNKNOWN' and a.axes.port.grade=='UNKNOWN' and not a.usableForMotion)
a=Motion.axisEvidence(rows,false)
assert(#a.unknown==6 and not a.usableForMotion)
print('PASS: independent signed observed margins; no new authority')
