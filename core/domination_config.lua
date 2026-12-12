-- Canonical configuration for LZ 01 Domination.
return {
 -- hardware
-- Current surveyed hardware: docs/hardware/lz01-domination/README.md.
-- CHECK these IDs and polarities on the parked ship before arming.
 motorPrefix='ship_Create_RotationSpeedController_',
 motors={M1=6,M2=3,T1=5,S1=10,S2=2,S3=7,S4=4},
 liftSign={S1=-1,S2=-1,S3=-1,S4=-1},
 forwardSign=-1, sideSign=-1, yawSign=1,
 -- Signed motor effectiveness multipliers. Keep the unmeasured directions
 -- at the symmetric baseline until repeatable +/- RPM trials identify them.
 motorEffect={M1={positive=1,negative=1},M2={positive=1,negative=1},T1={positive=1,negative=1}},
 -- Optional surveyed stressometers keyed by the exact read-back network ID.
 -- A row needs name and measured impact (stress units/target RPM) per motor.
 -- The RSC alone does not provide verified stress/capacity numbers.
 -- Surveyed main network. Live meter identity/values are required; provisional
 -- impact bounds can only restrict existing caps, never grant new power.
 kineticMeters={['4e21019389419076']={name='ship_Create_Stressometer_1',impact={S1=336,S2=336,S3=336,S4=336,M1=224,M2=224,T1=64},idle={T1=true},provisional=true}},kineticHeadroom=.10,
 burnerPrefix='^ship_hot_air_burner_',burnerCount=42,
 burnerZoneOrder={'FORE','MID_A','MID_B','AFT'},burnerCapacity=13500,
 burnerZones={
  FORE={capacity=5147,suffixes={'6','7','fore_0','fore_1','fore_port_0','fore_port_1','fore_starboard_0','fore_starboard_1','port_6','port_7','starboard_6','starboard_7'}},
  MID_A={capacity=1603,suffixes={'3','port_3','starboard_3','4','port_4','starboard_4','5','port_5','starboard_5'}},
  MID_B={capacity=1603,suffixes={'0','port_0','starboard_0','1','port_1','starboard_1','2','port_2','starboard_2'}},
  AFT={capacity=5147,suffixes={'aft_0','aft_1','aft_2','aft_3','aft_port_0','aft_port_1','aft_port_2','aft_port_3','aft_starboard_0','aft_starboard_1','aft_starboard_2','aft_starboard_3'}},
 },
 -- Bearing groups mapped to current surveyed mounts; verify dynamic transmission and signs in flight.
 -- A persistent near-stop limits cruise; it does not latch FAULT based on an unverified mapping.
 -- Rotation is degrees/tick. No tracking of tiny RPM discrepancies.
 bearings={}, -- optional legacy single-bearing map, not used for safety decisions
 bearingGroups={M1={'aft_port_1'},M2={'aft_starboard_2'},T1={'aft_port_0','aft_starboard_3'},
  S1={'fore_port_0','fore_port_1'},S2={'fore_starboard_0','fore_starboard_1'},
  S3={'aft_port_2','aft_port_3'},S4={'aft_starboard_0','aft_starboard_1'}},

 -- geometry
 -- Automatic names and offsets verified from active world-save survey; six down beams and one aft beam.
 -- Coordinates from down_0, bow +Z; block faces. Current 2026-12-10 survey.
 radarOrigin={20481039,101,20485128},hullBounds={{-28,0,-49},{29,41,53}},
 radarLayout={
 down_0={0,0,0},down_1={16,11,30},down_2={0,3,41},down_3={-16,11,30},
 down_4={-16,11,-30},down_5={16,11,-30},aft_0={0,7,-33},
 fore_0={0,7,45},fore_1={-10,13,33},fore_2={10,13,33},fore_3={0,30,45},
 port_0={10,8,0},port_1={28,13,39},port_2={28,13,-39},
 starboard_0={-28,13,-39},starboard_1={-28,13,39},starboard_2={-10,8,0},
 up_0={0,40,-11},up_1={0,40,11}},
 bearingLayout={aft_port_0={3,13,-36},aft_port_1={10,13,-32},aft_port_2={25,12,-30},aft_port_3={25,14,-30},aft_starboard_0={-25,12,-30},aft_starboard_1={-25,14,-30},aft_starboard_2={-10,13,-32},aft_starboard_3={-3,13,-36},fore_port_0={25,12,30},fore_port_1={25,14,30},fore_starboard_0={-25,12,30},fore_starboard_1={-25,14,30}},
 -- Current measured rotor sweep geometry is in domination_rotor_profile.lua.

 -- calibration
 -- Mixer in equivalent force units: 1=linear approximation, 2=quadratic model.
 -- Set only after measuring thrust vs RPM. Neutral RPM is not a calibrated hover point.
 thrustExponent=1,
 brakeAccel=0.45, emergencyBrakeAccel=0.60, brakeDelay=3, referenceSpeed=8, -- conservative service/emergency models; real trials 1.6-1.8 b/s^2
 -- Direct rates auto-validate world-frame rad/s vs per-tick values against pose deltas.
 -- Override with 1 or 20 only when confirmed. 'pose' disables native rates.
 nativeAngular='auto',nativeLinear='auto',
 -- CFC 0.8.5 physics observations qualify independently against pose/time.
 bodyStateMode='qualified',bodyStateMaxSkew=.10,bodyStateQualifyingSamples=3,
 -- Independent component gates: a large horizontal speed must not hide a
 -- persistent vertical bias. Absolute caps also bound source-switch steps.
 bodyLinearAgreementFloor=.025,bodyLinearAgreementFraction=.05,bodyLinearAgreementCap=.08,
 bodyAngularAgreementFloor=.10,bodyAngularAgreementFraction=.05,bodyAngularAgreementCap=.25,
 capabilityMaxAge=1.0,capabilityJournalSize=64,
 radarCacheTicks=10,simulationTicksPerSecond=20,
 rotorModelVersion='domination-aero-1.3.3-v2',rotorTickHz=20,rotorPredictionMaxAge=.85,rotorPairMaxSkew=.10,rotorPredictionMaxUncertaintyRPM=4,rotorSailPower={lift=84,main=56,side=8},
 pressureReference=1,pressureMin=0.25,
 -- LZ 01 measured: pose Y89, terrain surface Y70, radar/hull clearance 1 -> offset 18.
 seaHullOffset=18,
 -- Normalization references for calibrated braking/turn control, NOT current mass/inertia. Live API observations are authoritative.
 referenceMass=13323.75,referenceYawInertia=7409856.573736254,

 -- tuning
 pitch={kp=1.6,kd=3,ki=0.25}, roll={kp=0.85,kd=2.2,ki=0.12}, trimMax=24,
 -- Equivalent lift-mixer units at full signed forward / side command. Measure sign & size first.
 feedforward={pitchMain=1.5,rollMain=0,pitchSide=0,rollSide=0,yawSide=-0.30},
 yawKp=0.18,yawKd=60,yawKi=0.3,yawTrimMax=12,
 -- Turn in place before cruise, with a gentler rate near the target and at speed.
 alignRate=5,alignAccel=0.7,alignReaction=.8,alignAssistRPM=80,alignAssistYaw=.18,alignAssistSpeed=.22,alignEnter=35,alignExit=5,alignSettle=1,alignYawSlew=40,
 mainSlew=36,mainFall=96,sideSlew=32,yawSlew=24,
 recoveryRamp=12,limitFall=110,stableDwell=3,
 reprobeDwell=20,reprobeRamp=2,
 -- A disturbance is one episode: freeze acceleration, then reduce if it persists.
 throttleHoldDwell=1.5,throttleReduceRate=28,throttleLearnFraction=0.15,throttleLearnMin=16,
 throttleEscalateTilt=4,throttleEscalateRate=5,throttleEscalateUse=0.85,
 throttleMinSlewFraction=0.25,
 softTilt=1.5,hardTilt=8,softRate=2,hardRate=8,
 pitchSoftMax=2.6,pitchReserveUse=0.5,throttleFloorFraction=0.55,throttleFloorMin=48,throttleFloorDwell=12,
 gasRise=150,gasFall=350,gasKp=550,gasDeadband=0.035,
 -- Independent longitudinal trim: gasMidLever is a control tuning coefficient, NOT the geometric measurement.
 -- Current geometry is documented in the survey; verify the effective physics moment before retuning.
 gasIndependentZones=true,gasMidLever=1/3,gasMidShare=0.30,gasMidTrimMax=250,gasMidLagMax=80,
 gasPitchGain=4,gasPitchMax=850,gasPitchSlew=20,gasPitchRelease=45,gasPitchMainFF=250,gasPitchLagMax=120,gasPressureMin=0.35,
 gasReservePerEnd=200,gasReserveMaxCollective=54,gasReserveReentryCollective=53.5,gasReserveMaxAltitudeError=0.5,gasReserveMaxSink=0.12,
 precisionMax=24,precisionFall=70,precisionRise=30,rateBlend=0.65,
 altitudeKp=0.25,verticalKp=12,verticalKi=1.2,verticalTrimMax=15,

 -- limits
 mainMax=256, sideMax=256, yawMax=40, alignYawMax=192, degradedMax=96,
 liftMin=1, liftMax=64, liftNeutral=48, liftLow=20, liftHigh=56,
 gasMinTarget=5,gasMax=500, -- surveyed burner controller minimum
 guardY=295,minY=-64,ceilingBrake=5,climbSpeed=0.6,
 seaLevelY=63,seaClearance=1,seaBrakeDelay=1,
 takeoffRise=5,takeoffClearance=6, minTravelClearance=3,
 climbMax=1.8,verticalHighClearance=45,verticalLowClearance=6,verticalAccel=0.22,climbBrake=0.12,
 descentMax=1.5,descentBrake=0.10,descentCushion=5,descentNear=0.18,descentFinal=0.08,
 -- Local low-altitude corrections only: no reverse search or wide-angle turn.
 arrivalPrecisionDistance=1,arrivalPrecisionHeading=3,arrivalPrecisionSpeed=.15,arrivalPrecisionRPM=12,arrivalPrecisionGap=.75,
 -- Short straight reverse corrections at effective cruise altitude only.
 reverseCorrectionDistance=8,reverseCorrectionSpeed=.35,reverseCorrectionRPM=24,
 reverseCorrectionAltitude=1.5,reverseCorrectionCone=15,reverseCorrectionClearance=12,

 -- operations
 -- Stable-command readback only: ignore normal quantization and asynchronous updates.
 motorTolerance=2,motorSettle=0.6,motorMismatchDwell=1.5,motorMismatchPolls=3,driveLossDwell=1.5,
 sensorTimeout=0.6,sensorRecoveryStable=3,sensorRecoveryTimeout=10,goalTimeout=0.8,healthInterval=0.5,healthTimeout=3,
 gasInterval=0.75,pressureInterval=1,physicsMaxAge=4,
 arrivalTilt=0.8,arrivalRate=0.6,arrivalMargin=0.0,
 cruiseY=185,
 -- Optional reviewed paired steady-cruise measurements; the available Y185
 -- sample alone cannot establish a relative speed advantage at other heights.
 cruiseAltitudeEvidence=false,
 arrivalHeadingTolerance=1.5,arrivalYawRate=0.25,arrivalAlignDwell=3,arrivalAlignSpeed=0.25,arrivalAlignVertical=0.15,arrivalHoldLimit=0.10,
 arrivalHullClearance=1, -- minimum swept-hull clearance, in blocks
 arrivalTerrainTolerance=.5,arrivalConflictDwell=3, -- measurement uncertainty, never a reduction of the commanded hull margin
 -- Short forward/lateral maneuvers at observed safe height, not full cruise.
 localManeuverDistance=8,localManeuverHeading=15,localManeuverSpeed=.35,localManeuverRPM=48,localSideRPM=256,localSideKp=800,localSideSlew=96,localSideYawMax=96,
 -- Isolated T1 at Y185: about .33/.42 b/s and 1.36 deg/s residual yaw.
 -- Provisional partial drag feedforward; feedback and speed envelope win.
 localSideFFPositive=430,localSideFFNegative=540,localSideReferenceFactor=.60,localSideFFBand=.05,
 localSideYawFF=-.23,localSideYawSlew=64,localSideYawTrimMax=24,
 -- Emergency-only collective reserve; ordinary liftHigh stays 56 RPM.
 liftRecoverySink=1.5,liftRecoveryError=.6,liftRecoveryFullError=2,
 -- Let the fast vertical actuator settle; gas only offloads measured collective.
 gasFineAltitudeBand=2,gasFineSpeedBand=.5,gasFineCollectiveGain=12,gasFineRate=40,
 -- Transit profile: nominal passenger-motion limits, not new physical brake coefficients.
 transitSinkMax=.8,verticalJerk=.12,gasOffloadTau=8,gasOffloadRate=75,gasOffloadLead=100,
 -- Real-flight regulator corrections; keep baseline gains and hard limits.
 approachHeadingLockDistance=18,yawTrimReleaseRate=6,yawTrimGoalChange=3,
 arrivalTargetLowerRate=.35,arrivalControlMargin=.20,gasGoalMatchTolerance=.75,gasControlMaxAge=.35,
 -- Cruise drag compensation stays below the live stopping envelope.
 cruiseSpeedMargin=.25,cruiseSpeedIntegral=12,cruiseSpeedBiasMax=256,cruiseBiasRelease=80,
 maneuverSoftTilt=3,maneuverSoftRate=3,maneuverMinClearance=18,
 dynamicCruiseDistance=350,dynamicCruiseRolling=true,dynamicCruiseLookahead=100,dynamicCruiseBuffer=30,dynamicCruiseMinY=115,approachDescentDistance=60,approachDescentSpeed=2,
 approachCurveDistance=420,approachPlanningMax=900,approachCurveMinDistance=35,approachCurveRadius=32,approachCurveLookahead=10,
 approachCurveSpeed=1.6,approachCurveDriveMax=256,approachCurveMaxRatio=3.5,approachCurveMaxError=6,
 approachCurveMaxSpeed=5,approachFinalStraight=32,approachComfortDecel=.16,approachComfortAccel=.18,approachCaptureDistance=6,approachYawShare=.55,approachStraightMax=8,approachYawRPMPerRate=45,approachForwardRPMPerSpeed=36,
 approachCaptureTimeout=60,approachEntryDwell=.8,leaseSpeedReserve=1.2,approachCurveRetryDelay=4,approachCurveRetries=3,
 approachTerrainMargin=4,approachTerrainLowerRate=.35,approachCurveTimeAllowance=60,
 gasSinkLookahead=9,gasBrakeRise=450,gasBrakeCollective=53,gasBrakeMinStep=100,
 arrivalCorrectionEnter=.35,arrivalCorrectionExit=.20,arrivalCorrectionSettleSpeed=.08,
 emergencyBrakeFullSpeed=.6,emergencyBrakeReleaseSpeed=.15,
 radarRepeatVertical=.10,radarRepeatHorizontal=.20, -- detect reused terrain ranges during near-vertical movement
 arrivalVerifiedDwell=5,arrivalSettleTimeout=300, -- continuous central and hull evidence; bounded extra settling grace
 -- Alternative site authorization: fixed limits shown in Bridge before approval.
 searchRadius=24,searchSpacing=12,searchAttempts=8,searchSeconds=1200,searchCandidateSeconds=180,searchSpeed=.35,searchRPM=24,
 -- Local detours: bounded, low-speed, fresh radar required; no rearward search.
 avoidEnabled=true,avoidSpeed=2,avoidLeg=120,avoidProgress=40,avoidSettle=2,
 avoidMaxAttempts=4,avoidTimeout=1200,avoidTurnTimeout=240,avoidMaxDistance=600,
 liftReserveCollective=52,liftReserveMinimum=2,liftReserveDwell=5,liftPlateauDwell=30,liftAltitudeReserve=15,
 departAltitudeTolerance=1.5, -- cruise settling only; terrain and all rate/reserve limits unchanged
 requireRadarDeparture=true,
 bearingDemandMin=20,bearingStopDegPerTick=0.3,bearingGrace=3,bearingStallDwell=3,
 bearingMaxAge=4,bearingRotationPerRPM=.3,bearingMinimumFraction=.5,
 -- Raw getThrust per degree/tick from the supplied flight log; not force in SI.
 rotorForcePerDegree={lift=513.24847,main=279.37708,side=15.08494},sideBrakeRatio=.05,
 balloonCentroids={FORE={.5,27.079949485,31.019331650},AFT={.5,27.079949485,-30.019331650},MID_A={.5,30.916718653,7.116968185},MID_B={.5,30.916718653,-6.116968185}},
 -- Initial recorder resource policy; validate actual server capacity and throughput.
 recorderSegmentBytes=16*1024*1024,recorderSegmentLimit=32,
 recorderFlushInterval=1,recorderBatchSize=256,recorderNormalQueue=512,recorderCriticalQueue=256,
 recorderStorageReserve=262144,recorderStartHeadroom=65536,recorderPostFlightSeconds=10,
 buildId='flight-v2-20261211',
}
