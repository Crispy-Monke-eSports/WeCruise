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
