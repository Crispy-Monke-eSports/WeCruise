# Flight v2 physical model

Private mod archives and decompiled implementations are excluded from this
repository. This document contains derived engineering assumptions and original
WeCruise implementation only.

The installed Aeronautics version uses a first-order tick-based rotor response.
For Domination the surveyed lift/main/side sail counts are 84/56/8. The raw
API force is linear in actual rotor angle rate; the existing force coefficient
is independently supported by recorded bearing samples. The response is
not the same as a target RPM readback. A fixed-command prediction over N
simulation ticks is now available in the mixer and recorded at bearing polls.
It does not include applied pressure/airflow forces, contact, drag or the
kinetic transmission delay; it grants no new motion authority.

CFC 0.8.5 supplies independent physics-handle velocity through
createfc.getBodyState(). The sensor reads it with an independent acquisition
interval and validates finite vectors, mass and skew. The world/body angular
vectors and pose-derived motion remain distinct. The reference point, signs
and unit scaling must be verified with actual mixed-axis motion before
promotion; no direct CFC force/impulse methods are used.

Next: coherent source/command/kinetic envelope, unified route and continuous
reference, independent local swept safety, and physical plant/allocator.

## Capability interval and allocation integration

A separate validation of 326 coherent motor-health records from the supplied flight log found measured stress exceeding the sum of the configured target-magnitude contributions by 960–1408 SU (median 1408 SU). This supports conservative use of these coefficients for the recorded configuration; it is not proof of capacity under every network topology or operating load. The live interval uses measured stress, charges the worst possible increase over the observation window and retains a reserve. Incomplete history, unknown sources, external commands and stale evidence cannot qualify a new interval. The older shadow-only command envelope has been removed in favour of this shared interval implementation.

The predictive wrench optimizer compares candidates with the existing allocation over a 20-tick horizon. It uses signed per-rotor response, observed raw thrust, COM-relative force application and hard command/kinetic limits. It remains shadow-only pending applied-force and closed-loop flight verification; a lower model cost does not constitute authority to fly.

## Active V2 controller

The previous allocation comparison has been replaced by one active solver (version 2). The controller uses signed surveyed force/moment projection, hard actuator and network limits, and bounded predictive rotor correction when fresh, compatible evidence is available. The static part of the same model supplies conservative control under incomplete rotor feedback; the old allocator is not a fallback. CFC linear/angular observations are eligible for active selection only with live point/frame/time qualification and consecutive pose agreement. Calibration and physical flight acceptance are still required.
