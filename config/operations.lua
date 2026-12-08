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
 arrivalVerifiedDwell=5, -- continuous central and hull evidence, not a transient reading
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
 recorderStorageReserve=262144,recorderPostFlightSeconds=10,
}
