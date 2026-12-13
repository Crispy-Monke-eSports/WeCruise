# Recoverable checkpoint acknowledgement

A historical checkpoint failure is no longer a permanent acknowledgement interlock. With fresh pose, functional hardware and level regulation, the captain can acknowledge; Core archives checkpoint artifacts, saves a valid latched fault checkpoint, and only then clears the fault into HOLD. A previously validated suspended route stays suspended. For a boot-time quarantined checkpoint with no incomplete transaction, a validated previous route can be offered for explicit continuation; ambiguous or invalid data never grant authority. Actual failed writes reject acknowledgement and leave the fault latched. Generic degraded estimates, navigation error text and missing legacy yaw-test telemetry no longer block acknowledgement by themselves. Actual drive/gyro/burner failures remain checked. The Pocket home/plan pages display the blocking reason. No live ship acknowledgement was verified.

## Relocated core/domination_environment.lua comments

-- A partial scan may still provide independent vertical protection, but never
-- authorizes translation or yaw. Local scan time is not a source timestamp.
-- The central radar and the swept hull minimum describe different locations.
-- Keep the conservative hull clearance for protection; never silently use it
-- as evidence that the central underside is at the requested landing height.
-- Keep raw center clearance for diagnostics and expose the actual hover reference.
-- any conservative floor/obstacle margin. Never accept arbitrary excess height.

## Relocated core/domination_vertical_regulator.lua comments

-- Integrate only if the allocator delivered the requested collective and the integrator can help.

## Relocated core/domination_estimator.lua comments

-- A new peripheral call timestamp does not prove that the simulator produced
-- a new contact. In the actual flight all six terrain distances were exactly
-- individual sub-threshold scans are accepted. Reset on genuinely new evidence.

## Relocated core/domination_runtime.lua comments

-- Owner callback must revoke unsafe work before this worker is restarted.

## Relocated core/domination_yaw.lua comments

-- Decelerate based on remaining angle; heading gain still softens the final degrees.
-- Moving reference: tangent rate feedforward plus ordinary error feedback.
