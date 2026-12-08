return {
 -- Mixer in equivalent force units: 1=linear approximation, 2=quadratic model.
 -- Set only after measuring thrust vs RPM. Neutral RPM is not a calibrated hover point.
 thrustExponent=1,
 brakeAccel=0.18, brakeDelay=3, referenceSpeed=8, -- conservative until measured
 -- Direct rates auto-validate world-frame rad/s vs per-tick values against pose deltas.
 -- Override with 1 or 20 only when confirmed. 'pose' disables native rates.
 nativeAngular='auto',nativeLinear='auto',
 pressureReference=1,pressureMin=0.25,
 -- LZ 01 measured: pose Y89, terrain surface Y70, radar/hull clearance 1 -> offset 18.
 seaHullOffset=18,
 -- Reference survey values; not a new physical measurement.
 referenceMass=13323.75,referenceYawInertia=7409856.573736254,
}
