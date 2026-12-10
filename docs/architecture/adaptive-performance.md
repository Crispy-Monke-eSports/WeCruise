# Domination: kinetic calibration and adaptive estimates

## Kinetic ceilings

Core still owns the live grouped RPM ceilings (`lift`, `main`, `side`). The
calibration record in `/data/kinetic_calibration.json` retains only ceilings
below the configured hard maximum. It is not part of the voyage checkpoint,
cannot restore a route, and is not copied into a new flight's Recorder session.
Identity includes the configured controller names and limits, each reported
network ID, and each anchor ID when reported. A missing network identity
prevents an increase or save; when a prior record exists or a read is corrupt,
unknown or changed identity requires a conservative restart before probing.
A fresh installation with no prior record uses the existing calibrated defaults.

The unchanged overload reduction uses verified target readback, not demand or
network RPM. Following a restart with matching identity, probing cannot begin
until a new 60-second quiet window and is limited to 1 RPM/s. Ordinary hard caps
and separately authorized test outputs remain distinct. The Recorder worker
attempts one bounded write per 15 seconds at most, after 3 seconds of stable
values or 60 seconds of advancing values. The previous fully written record is
kept as a backup and the writer does not consume the checkpoint reserve. A disk
failure leaves live control and its current ceilings unchanged. Browser/Bridge
and replay tooling should use `motor_health.calibration` to distinguish a
matching restore, a mismatch, unverified identity and a write failure.

## Response and drag estimates

The existing performance module learns only after comparing fresh pose rates
with independently read rotation-controller targets, without additional
peripheral reads. A healthy drive is required; matching target RPM is not a
claim that shaft thrust was directly measured. A sample is rejected for
expired leases, stale radar, gas or physics, readback mismatch, test commands,
stress, saturation, collision-limited motion, inconsistent time or changes in
generation, mass, pressure, gas or allocation. Consecutive samples of the same
motion regime are required. Fits are bounded, require six consistent
observations, expire after 45 seconds without supporting evidence, and retain
only the mean, absolute residual, observation time and bounded sample count.

- Acceleration, counter-yaw and vertical response are observation-only until
  confirmed by independent flight evidence. Conservative braking can only
  lower the acceleration credited by translation's stopping envelope.
- A qualified forward steady-state fit replaces the cruise bias's fallback
  integral (it does not add another integral). The compensation fades before
  the protected speed, uses the allocated command for anti-windup, and cannot
  override the speed guard or existing roll, yaw and motor limits.
- A qualified signed T1 fit may reduce the existing local side feedforward.
  Unknown or expired fits keep the current calibrated fallback.
- `physics.flightModel` records the fit version, residual and sample count;
  `control.health.flightModel` records only the exact compact values used by
  replay. Earlier recordings without these fields retain the previous
  behavior.

Unit fixtures check determinism, pressure/load and generation boundaries,
out-of-order and missing samples, cap, readback, fault and saturation behavior.
Original recorder bundles for 0bfd307 and 163df9c are not checked into this
repository. Their checked-in summaries cannot identify all coefficients or
validate a per-flight train/holdout split. No Minecraft restart, A/B gain,
same-route speed or efficiency improvement has been measured for this change.
Verify those in an authorized test flight before claiming an improvement.

For a local cost check, run `lua5.3 tests/adaptive_model.lua benchmark`.
On the development runner (Lua 5.3.6), 20,001 synthetic fixture-and-fit calls
consumed 0.325 s CPU and retained 2.35 KiB of additional Lua heap after GC.
This includes fixture construction and is not a CraftOS tick-budget
measurement.

## Shared stopping envelope

One horizontal stopping model in `domination_performance.lua` now drives
route costs, ETA, collision protection and Translation. Each pose has a
read-only versioned view of available main and side authority. The estimate
combines normal hard limits, learned RPM ceilings, lost or degraded motors,
and the remaining measured kinetic room using the same limiter as allocation.
A proposed command does not claim credit for pending motor reductions. Unknown
meter readings do not add authority; stale health gives no braking credit.
The independent service and emergency calibration values remain ceilings; one
readback-validated learner may lower both, and expiry of the descriptive fit
does not forget a weak or absent braking response. A weaker envelope can
revoke a lease without waiting for a new radar sweep.

New replay inputs contain the exact braking envelope used for the decision.
Older recordings retain their available degradation and control-model data;
no later or simulated measurement is backfilled into an old decision. The
tests compare the same pose and radar before and after a main RPM cap change:
the expected stopping distance and ETA increase, and the radar speed limit
decreases. These are deterministic safety checks, not new Minecraft results.
