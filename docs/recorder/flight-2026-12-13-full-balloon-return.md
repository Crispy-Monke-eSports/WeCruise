# Return to Basen, 2026-12-13

Capture bd977bc7981c1165d785698ab3513bf2e186bbef. Recording begins 17.4 s during prior arrival at X1000 Z500; captain HOLD at 24, new direct route X433 Z63 heading 0 clearance 1 at 32.9. DEPART 32.95 to 63.10, REALIGN until 218.25, CRUISE until 223.50, ALT_HOLD until 595.40, ALIGN until 618.40, DESCEND until 758.20, ALIGN until 778.55, DESCEND then ALIGN 787.30, DESCEND 790.30, ARRIVED 841.00. Return 808.05 s. Capture 9346 pose samples, 1017.799 horizontal blocks including previous arrival, no drops/eviction, max 7.0094 b/s corroborated native/derivative, maxY203.2448. Final X433.04315 Z63.01315 Y89.16269, 0.0451 block error. No latched fault. Full 13500 gas observed, ascent after 100% still ongoing. 155.15 s of REALIGN at mean compact speed .079 b/s. Three EMERGENCY_STOP transitions 64.60/70.65/78.60 (SOURCE_OR_TOPOLOGY, speed 0/.0/.02, no observed collision), because full-balloon stationary turn lost capability interval. Route now tries the existing moving departure planner under full gas, with actual clearance admission, advisory continued tracking and no extra altitude/settling dwell. If it cannot plan, full-balloon alignment tolerates prediction gaps; actual motor/gyro faults still restrict. Terminal approach first began 239.30, replanned 248.20 and 296.55; descent to Y147 then climb to Y178 after rising terrain. Delay full-balloon descent using cached predicted path time, conservative .45 b/s sink plus 25 s lead, instead of assuming straight maximum speed across a long slow arc. Do not start straight glide far from destination when a substantial terminal turn remains. This is a timing policy, not knowledge of unobserved terrain. No LOCAL_TRANSLATION_AUTHORITY events in this capture vs 27 previously; capture 595.4–618.4 took 23 s, not 97 s on previous different route. Final low-clearance COAST_REVALIDATE transitions persist (14 DESCEND, 18 ARRIVED, all not emergency); one final arrival revocation due capability gap at 787.2, not addressed in this patch. Actual new departure and descent performance not yet verified in Minecraft.

## Relocated core/domination_kinetic.lua comments

-- An interval describes every possible setpoint during the acquisition
-- The measured target must be explainable by an actual command in the
-- A stable read window with disagreeing target is not a write race.

## Relocated core/domination_environment.lua comments

-- Avionics; include one internal period plus acquisition/pose skew.
-- Local observation memory, planning context only: points and individual
-- A hit terminates the observed free ray; leave a full block at the
-- Shared snapshot correction for the planner and fast actuator guard.
-- Fixed-layout arrivals verify the effective ordered clearance, including

## Relocated core/domination_site_search.lua comments

-- Transient unknown data inhibits descent in ordinary arrival logic,
-- Preserve the final heading; move slowly in the measured corridor.

## Relocated core/domination_estimator.lua comments

-- repeated despite a .271-block vertical displacement. Re-projecting them
-- must never be discarded just because the ground readings repeated.
-- Keep the first identical sample as the displacement baseline even when

## Relocated core/domination_vertical_regulator.lua comments

-- climb/cruise. The mixer still prioritizes attitude and motor bounds.

## Relocated core/domination_yaw.lua comments

-- Only accept repeated measured counter-yaw and only lower the model.
-- Group caps/pose failures may lower our confidence, never raise it.
-- The stationary heading stopping law would otherwise force stop/turn.
-- Integral bias is useful for a steady heading, not for accelerating a
-- rate-limited turn. Drop the old heading's bias at a command transition.
