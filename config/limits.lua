return {
 mainMax=256, sideMax=128, yawMax=40, alignYawMax=80, degradedMax=96,
 liftMin=1, liftMax=64, liftNeutral=48, liftLow=20, liftHigh=56,
 gasMax=500,
 guardY=295,minY=-64,ceilingBrake=5,climbSpeed=0.6,
 seaLevelY=63,seaClearance=1,seaBrakeDelay=1,
 takeoffRise=5,takeoffClearance=6, minTravelClearance=3,
 climbMax=1.4,verticalHighClearance=45,verticalLowClearance=6,verticalAccel=0.22,climbBrake=0.12,
 descentMax=1.5,descentBrake=0.10,descentCushion=5,descentNear=0.18,descentFinal=0.08,
 -- Local low-altitude corrections only: no reverse search or wide-angle turn.
 arrivalPrecisionDistance=1,arrivalPrecisionHeading=3,arrivalPrecisionSpeed=.15,arrivalPrecisionRPM=12,arrivalPrecisionGap=.75,
 -- Short straight reverse corrections at effective cruise altitude only.
 reverseCorrectionDistance=8,reverseCorrectionSpeed=.35,reverseCorrectionRPM=24,
 reverseCorrectionAltitude=1.5,reverseCorrectionCone=15,reverseCorrectionClearance=12,
}
