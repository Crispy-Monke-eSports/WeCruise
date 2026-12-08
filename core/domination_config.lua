-- Single hardware truth. Source: engine in supplied archive (comment says physically verified v0.6.4).
-- CHECK these IDs and polarities on the parked ship before arming.
return {
 motorPrefix='ship_Create_RotationSpeedController_',
 motors={M1=6,M2=3,T1=5,S1=10,S2=2,S3=7,S4=4},
 liftSign={S1=-1,S2=-1,S3=-1,S4=-1},
 forwardSign=-1, sideSign=-1, yawSign=1,
 mainMax=256, sideMax=128, yawMax=40, alignYawMax=80, degradedMax=96,
 liftMin=1, liftMax=64, liftNeutral=48, liftLow=20, liftHigh=56,
 -- Mixer in equivalent force units: 1=linear approximation, 2=quadratic model.
 -- Set only after measuring thrust vs RPM. Neutral RPM is not a calibrated hover point.
 thrustExponent=1,
 pitch={kp=1.6,kd=3,ki=0.25}, roll={kp=0.85,kd=2.2,ki=0.12}, trimMax=24,
 -- Equivalent lift-mixer units at full signed forward / side command. Measure sign & size first.
 feedforward={pitchMain=1.5,rollMain=0,pitchSide=0,rollSide=0,yawSide=-0.30},
 yawKp=0.18,yawKd=60,yawKi=0.3,yawTrimMax=12,
 -- Turn in place before cruise, with a gentler rate near the target and at speed.
 alignRate=3,alignAccel=0.7,alignEnter=35,alignExit=5,alignSettle=1,alignYawSlew=40,
 -- Stable-command readback only: ignore normal quantization and asynchronous updates.
 motorTolerance=2,motorSettle=0.6,motorMismatchDwell=1.5,motorMismatchPolls=3,driveLossDwell=1.5,
 mainSlew=24,mainFall=96,sideSlew=32,yawSlew=24,
 recoveryRamp=8,limitFall=110,stableDwell=3,
 reprobeDwell=20,reprobeRamp=2,
 -- A disturbance is one episode: freeze acceleration, then reduce if it persists.
 throttleHoldDwell=1.5,throttleReduceRate=28,throttleLearnFraction=0.15,throttleLearnMin=16,
 throttleEscalateTilt=4,throttleEscalateRate=5,throttleEscalateUse=0.85,
 throttleMinSlewFraction=0.25,
 softTilt=1.5,hardTilt=8,softRate=2,hardRate=8,
 pitchSoftMax=2.6,pitchReserveUse=0.5,throttleFloorFraction=0.55,throttleFloorMin=48,throttleFloorDwell=12,
 brakeAccel=0.18, brakeDelay=3, referenceSpeed=8, -- conservative until measured
 -- Direct rates auto-validate world-frame rad/s vs per-tick values against pose deltas.
 -- Override with 1 or 20 only when confirmed. 'pose' disables native rates.
 nativeAngular='auto',nativeLinear='auto',
 sensorTimeout=0.6,sensorRecoveryStable=3,sensorRecoveryTimeout=10,goalTimeout=0.8,healthInterval=0.5,healthTimeout=3,
 pressureReference=1,pressureMin=0.25,
 burnerPrefix='^ship_hot_air_burner_',burnerCount=42,gasMax=500,
 gasInterval=0.75,gasRise=150,gasFall=350,gasKp=550,gasDeadband=0.035,
 -- Independent longitudinal trim: middle lever arm is an uncalibrated ratio of end lever arm.
 -- Set false to restore the v1.5.1 allocator and identical middle-zone commands.
 gasIndependentZones=true,gasMidLever=1/3,gasMidShare=0.30,gasMidTrimMax=250,gasMidLagMax=80,
 gasPitchGain=4,gasPitchMax=850,gasPitchSlew=20,gasPitchRelease=45,gasPitchMainFF=250,gasPitchLagMax=120,gasPressureMin=0.35,
 gasReservePerEnd=200,gasReserveMaxCollective=54,gasReserveReentryCollective=53.5,gasReserveMaxAltitudeError=0.5,gasReserveMaxSink=0.12,
 precisionMax=24,precisionFall=70,precisionRise=30,rateBlend=0.65,pressureInterval=1,
 arrivalTilt=0.8,arrivalRate=0.6,arrivalDwell=3,arrivalMargin=0.0,
 altitudeKp=0.25,verticalKp=12,verticalKi=1.2,verticalTrimMax=15,
 cruiseY=185,guardY=295,minY=-64,ceilingBrake=5,climbSpeed=0.6,
 -- LZ 01 measured: pose Y89, terrain surface Y70, radar/hull clearance 1 -> offset 18.
 seaLevelY=63,seaClearance=1,seaHullOffset=18,seaBrakeDelay=1,
 takeoffRise=5,takeoffClearance=6, minTravelClearance=3,
 climbMax=1.4,verticalHighClearance=45,verticalLowClearance=6,verticalAccel=0.22,climbBrake=0.12,
 descentMax=1.5,descentBrake=0.10,descentCushion=5,descentNear=0.18,descentFinal=0.08,
 arrivalHeadingTolerance=1.5,arrivalYawRate=0.25,arrivalAlignDwell=3,arrivalAlignSpeed=0.25,arrivalAlignVertical=0.15,arrivalHoldLimit=0.10,
 -- Local low-altitude corrections only: no reverse search or wide-angle turn.
 arrivalPrecisionDistance=1,arrivalPrecisionHeading=3,arrivalPrecisionSpeed=.15,arrivalPrecisionRPM=12,arrivalPrecisionGap=.75,
 arrivalVerifiedDwell=5, -- continuous central and hull evidence, not a transient reading
 -- Short straight reverse corrections at effective cruise altitude only.
 reverseCorrectionDistance=8,reverseCorrectionSpeed=.35,reverseCorrectionRPM=24,
 reverseCorrectionAltitude=1.5,reverseCorrectionCone=15,reverseCorrectionClearance=12,
 -- Updated automatic names and offsets in domination_radar.lua; six down beams and one aft beam.
 fixedRadarLayout=true,
 -- Local detours: bounded, low-speed, fresh radar required; no rearward search.
 avoidEnabled=true,avoidSpeed=2,avoidLeg=120,avoidProgress=40,avoidSettle=2,
 avoidMaxAttempts=4,avoidTimeout=1200,avoidTurnTimeout=240,avoidMaxDistance=600,
 -- Survey reference and conservative provisional sweep envelope; verify in-game.
 referenceMass=13323.75,referenceYawInertia=7409856.573736254,physicsMaxAge=4,
 liftReserveCollective=52,liftReserveDwell=5,liftPlateauDwell=30,liftAltitudeReserve=15,
 departAltitudeTolerance=1.5, -- cruise settling only; terrain and all rate/reserve limits unchanged
 rotorLiftRadius=16,rotorMainRadius=12,rotorSideRadius=8,rotorAxialMargin=3,
 requireRadarDeparture=true,
 -- Candidate bearing groups reconstructed from names and command/rotation time series of session_0001.
 -- A persistent near-stop limits cruise; it does not latch FAULT based on an unverified mapping.
 -- Rotation is degrees/tick. No tracking of tiny RPM discrepancies.
 bearings={}, -- optional legacy single-bearing map, not used for safety decisions
 bearingGroups={M1={'aft_port_1'},M2={'aft_starboard_2'},T1={'aft_port_0','aft_starboard_3'},
  S1={'fore_port_0','fore_port_1'},S2={'fore_starboard_0','fore_starboard_1'},
  S3={'aft_port_2','aft_port_3'},S4={'aft_starboard_0','aft_starboard_1'}},
 bearingDemandMin=20,bearingStopDegPerTick=0.3,bearingGrace=3,bearingStallDwell=3,
 bearingMaxAge=4,
}
