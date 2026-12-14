# Independent arrival descent, 2026-12-14

Latest available recorder capture bd977bc7981c1165d785698ab3513bf2e186bbef: t755.45 Y90.01257, target 89.15258, starboard gap 3.32253 vs requested horizontal margin 4.000008, toward-starboard speed .00000267, horizontal speed .00824. The 4-block transit stopping margin halted vertical descent despite no significant lateral movement. At t758.20 DESCEND reverted to ALIGN; resumed t778.55. At t787.20 SOURCE_OR_TOPOLOGY revoked arrival permission, generated artificial climb target Y90.573 at Y90.381, speed .00275, sink .096, yaw .003; ALIGN to DESCEND again at 790.30. Arrival finally 841.00.

Separate stationary vertical arrival authorization from optional horizontal maneuver authority. Require fresh full landing assessment, strict existing arrival pose gate, <=.10 b/s conservative horizontal speed, yaw within existing limit, actual overhead clearance and horizontal hull margin plus nominal stopping distance. Disable horizontal and yaw outputs while permitting existing validated vertical target, braking and gas interlocks. Recheck on each protection evaluation; real contact or failed assessment still revokes. Missing kinetic prediction alone no longer revokes this vertical-only lease. Keep prior filtered arrival height on actual revalidation; ordinary precision correction arrests at current height rather than adding a speculative climb target. Existing final dwell/tolerances unchanged. This is not a relaxation of terrain clearance. Tests cover observed side gap, estimate loss, repeated guard evaluation, roof and actual hull clearance. Live verification pending.

## Relocated core/domination_arrival_guidance.lua comments

-- Sub-block error behind the bow is a precision correction, not a
-- reason to climb and turn the entire ship through 180 degrees.
-- The recorded stationary terrain produced a .86-block oscillating
-- still raises it, and every new scan is checked by V.protect.
-- Slow correction upwards when below requested arrival height.

## Relocated core/domination_kinetic.lua comments

-- The meter can account for a pending start from a surveyed idle

## Relocated core/domination_balloons.lua comments

-- If the ship is still sinking below the approved height, cancel

## Relocated core/domination_engine.lua comments

-- One reduction, then wait for the lower target to actually be
-- An unreadable RSC is not an observed quiet kinetic network.
-- Sample the meter concurrently with the RSC reads. This shortens
-- A meter and its charged targets must describe the same command
-- A lease includes the constraints used by the allocator, not just
-- Raw test overrides can exceed normal hard caps, never evade a

## Relocated core/domination_vertical_regulator.lua comments

-- The ten-second power cut produced 5.276 b/s sink; FULL_LIFT showed
-- additional authority above the 56-RPM ordinary collective limit.
-- Use the reserve only to arrest an excessive sink, never for normal
-- Keep calibrated level/cruise behavior; at extreme angles allocate
-- attitude first and never divide by an almost-horizontal lift axis.

## Relocated core/domination_test_flight.lua comments

-- Do not advance to another experimental pulse while a network is
-- Remain on a normal hold until the next complete evaluation.
-- Restore altitude after a large drop, without making successful
