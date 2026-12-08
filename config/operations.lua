return {
 -- Stable-command readback only: ignore normal quantization and asynchronous updates.
 motorTolerance=2,motorSettle=0.6,motorMismatchDwell=1.5,motorMismatchPolls=3,driveLossDwell=1.5,
 sensorTimeout=0.6,sensorRecoveryStable=3,sensorRecoveryTimeout=10,goalTimeout=0.8,healthInterval=0.5,healthTimeout=3,
 gasInterval=0.75,pressureInterval=1,physicsMaxAge=4,
 arrivalTilt=0.8,arrivalRate=0.6,arrivalDwell=3,arrivalMargin=0.0,
 cruiseY=185,
 arrivalHeadingTolerance=1.5,arrivalYawRate=0.25,arrivalAlignDwell=3,arrivalAlignSpeed=0.25,arrivalAlignVertical=0.15,arrivalHoldLimit=0.10,
 arrivalHullClearance=1, -- minimum swept-hull clearance, in blocks
 arrivalTerrainTolerance=.5,arrivalConflictDwell=3, -- measurement uncertainty, never a reduction of the commanded hull margin
 -- Short forward/lateral maneuvers at observed safe height, not full cruise.
 localManeuverDistance=8,localManeuverCone=45,localManeuverHeading=15,localManeuverSpeed=.35,localManeuverRPM=24,
 -- Let the fast vertical actuator settle; gas only offloads measured collective.
 gasFineAltitudeBand=2,gasFineSpeedBand=.5,gasFineCollectiveGain=12,gasFineRate=40,
 -- Real-flight regulator corrections; keep baseline gains and hard limits.
 approachHeadingLockDistance=18,yawTrimReleaseRate=6,yawTrimGoalChange=3,
 arrivalTargetLowerRate=.35,gasGoalMatchTolerance=.75,gasControlMaxAge=.35,
 -- Cruise drag compensation stays below the live stopping envelope.
 cruiseSpeedMargin=.3,cruiseSpeedIntegral=8,cruiseSpeedBiasMax=220,cruiseBiasRelease=80,
 arrivalCorrectionEnter=.35,arrivalCorrectionExit=.20,arrivalCorrectionSettleSpeed=.08,
 emergencyBrakeFullSpeed=.6,emergencyBrakeReleaseSpeed=.15,
 radarRepeatVertical=.10,radarRepeatHorizontal=.20, -- detect reused terrain ranges during near-vertical movement
 arrivalVerifiedDwell=5, -- continuous central and hull evidence, not a transient reading
 -- Alternative site authorization: fixed limits shown in Bridge before approval.
 searchRadius=24,searchSpacing=12,searchAttempts=8,searchSeconds=1200,searchCandidateSeconds=180,searchSpeed=.35,searchRPM=24,
 -- Local detours: bounded, low-speed, fresh radar required; no rearward search.
 avoidEnabled=true,avoidSpeed=2,avoidLeg=120,avoidProgress=40,avoidSettle=2,
 avoidMaxAttempts=4,avoidTimeout=1200,avoidTurnTimeout=240,avoidMaxDistance=600,
 liftReserveCollective=52,liftReserveDwell=5,liftPlateauDwell=30,liftAltitudeReserve=15,
 departAltitudeTolerance=1.5, -- cruise settling only; terrain and all rate/reserve limits unchanged
 requireRadarDeparture=true,
 bearingDemandMin=20,bearingStopDegPerTick=0.3,bearingGrace=3,bearingStallDwell=3,
 bearingMaxAge=4,
 -- Initial recorder resource policy; validate actual server capacity and throughput.
 recorderFlushInterval=1,recorderBatchSize=256,recorderNormalQueue=512,recorderCriticalQueue=64,
 recorderStorageReserve=262144,recorderStartHeadroom=65536,recorderPostFlightSeconds=10,
 buildId='migration-flightfix-20261208',
}
