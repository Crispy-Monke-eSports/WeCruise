# Coordinated arrival

Bridge presents ALIGN and DESCEND as the same captain-facing Anländer status. Internally retain these two protocol states for checkpoint and legacy-client compatibility, but verified precision position correction can now share a single vertical goal during descent: above the final target by more than three blocks, after existing pose and alignment dwell, descend at at most .12 b/s toward target+2 while making the bounded body-axis correction. Live protection must authorize both motions; if it does not, finish the correction at the current height. No restoration of a previous high correction target. Fine yaw alignment also qualifies for existing high-clearance turn-and-descent admission. Final measured clearance, dwell, captain obstruction decisions and emergency rules unchanged. This is a conservative first coordination step, not a fully merged internal state machine. Live flight validation pending.

## Relocated core/domination_mixer.lua comments

-- Controller units are normalized by the surveyed moment arms. Derive
-- Current regulators are calibrated in RPM-equivalent setpoints. Convert
-- Normalize the physical T1 yaw arm to the calibrated main differential
-- Native thrust is opposite the mounted bearing's outward normal.
-- Independent rotor dynamics model. The observed thrust is signed in the
-- Time-qualified raw rotor pair. The two API calls are independently
-- Tick quantization: either adjacent tick count is possible. Include
-- Reject missing/contradictory samples instead of inventing a rotor.
-- Start from a balanced projection, then optimize actual wrench error
-- The two main columns have a two-dimensional signed feasible polygon.
-- One-step bounded lag correction within the SAME command feasible set.
-- No new axis, reversal or unsupported actuator. Near a guard limit
-- Under shared pressure, reduce ordinary drive to retain the requested
-- The fast vertical regulator queries the very same lift projection for

## Relocated core/domination_geometry.lua comments

-- Geometry is independent of route authority and time. Cache only the
-- Extra support of the surveyed hull+rotor enclosing box over a signed
-- The result is a conservative swept extension, not a certificate that
-- Transform the observed terrain point into the intended level hull.
-- horizontal patch. At radius=0 this is exact for the cylinder model.
-- Exact numeric local coordinates and offset are the entire geometry
-- input. Never cache clearance permissions, radar age or a world hit.
