# Parked-position update: relocated implementation comments

## core/domination_arrival_guidance.lua

- Small final corrections can be made near the ground; substantial movement
- or a target behind the ship needs a vertical-only climb and reapproach.
- Sub-block corrections are also blocked when the local hull gap is
- below the precision-motion threshold. Climb vertically first instead
- of waiting indefinitely for a horizontal correction that cannot run.
- A completed flight is historical fact, not a new clearance request.
- Inhibit descent and revalidate the existing hold without a captain dialog.
- arrival target during descent. Raise immediately on new terrain evidence;
- permit lowering only at a bounded rate, never below the live safe bound.
- Small positive control reserve keeps ordinary tracking undershoot above
- the ordered center/hull minimum and absorbs harmless target jitter.
- Do not move an arrival away from an exact sea-floor/ceiling constraint.
- Pause the sink at a fixed height while correcting the sub-block error.
- Hysteresis prevents a correction/descent cycle at the dwell boundary.
- Gate descent on continuous final heading and stationary horizontal position. A loss
- of heading/radar/position invalidates the permission, including after ARRIVED.
- Hold a fixed altitude instead of ratcheting the target upward after
- each bounce. A small settling correction is allowed only above a fresh,
- known maneuver clearance, never as an unauthorized landing descent.
- Rotation and a transit descent can overlap only above a certified
- buffer. The final landing gate and measured clearance remain separate.
- Keep a fixed transit reference through the turn; real higher terrain

## core/domination_engine.lua

- A stationary motor on a shared overloaded network must not teach a
- Shared-network overload: shed nonessential propulsion before lift.
