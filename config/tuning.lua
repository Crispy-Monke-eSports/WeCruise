return {
 pitch={kp=1.6,kd=3,ki=0.25}, roll={kp=0.85,kd=2.2,ki=0.12}, trimMax=24,
 -- Equivalent lift-mixer units at full signed forward / side command. Measure sign & size first.
 feedforward={pitchMain=1.5,rollMain=0,pitchSide=0,rollSide=0,yawSide=-0.30},
 yawKp=0.18,yawKd=60,yawKi=0.3,yawTrimMax=12,
 -- Turn in place before cruise, with a gentler rate near the target and at speed.
 alignRate=3,alignAccel=0.7,alignEnter=35,alignExit=5,alignSettle=1,alignYawSlew=40,
 mainSlew=24,mainFall=96,sideSlew=32,yawSlew=24,
 recoveryRamp=8,limitFall=110,stableDwell=3,
 reprobeDwell=20,reprobeRamp=2,
 -- A disturbance is one episode: freeze acceleration, then reduce if it persists.
 throttleHoldDwell=1.5,throttleReduceRate=28,throttleLearnFraction=0.15,throttleLearnMin=16,
 throttleEscalateTilt=4,throttleEscalateRate=5,throttleEscalateUse=0.85,
 throttleMinSlewFraction=0.25,
 softTilt=1.5,hardTilt=8,softRate=2,hardRate=8,
 pitchSoftMax=2.6,pitchReserveUse=0.5,throttleFloorFraction=0.55,throttleFloorMin=48,throttleFloorDwell=12,
 gasRise=150,gasFall=350,gasKp=550,gasDeadband=0.035,
 -- Independent longitudinal trim: middle lever arm is an uncalibrated ratio of end lever arm.
 -- Set false to restore the v1.5.1 allocator and identical middle-zone commands.
 gasIndependentZones=true,gasMidLever=1/3,gasMidShare=0.30,gasMidTrimMax=250,gasMidLagMax=80,
 gasPitchGain=4,gasPitchMax=850,gasPitchSlew=20,gasPitchRelease=45,gasPitchMainFF=250,gasPitchLagMax=120,gasPressureMin=0.35,
 gasReservePerEnd=200,gasReserveMaxCollective=54,gasReserveReentryCollective=53.5,gasReserveMaxAltitudeError=0.5,gasReserveMaxSink=0.12,
 precisionMax=24,precisionFall=70,precisionRise=30,rateBlend=0.65,
 altitudeKp=0.25,verticalKp=12,verticalKi=1.2,verticalTrimMax=15,
}
