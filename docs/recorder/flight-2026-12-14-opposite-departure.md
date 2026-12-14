# Return from X1000 Z1000 to Trädgårdsbasen, 2026-12-14

Capture f0c3af318b93a5874fada22c1fa9da62797502fc, predates coordinated arrival changes. Command at 909.85, ARRIVED 2290.30; 1380.45 seconds. DEPART 29.85 s, REALIGN 624.35 s, ALT_HOLD 9.65 s, CRUISE 69.35 s, ALT_HOLD 382.30 s, ALIGN 39.05 s, DESCEND 159.85 s, ALIGN 14 s, DESCEND 51.95 s. Capture 14825 pose samples, 9064 retained, 20 evicted detail segments, zero drops. 2541.861 horizontal blocks including initial stationary hold. Direct distance 1095.15. Max Y208.1777, peak 7.25142 b/s corroborated native/derivative. Final X433.020813 Z62.997967, error .02091. No latched fault or active emergency transition; 19 REALIGN coast/revalidate, 15 DESCEND coast/revalidate, 6 ARRIVED coast/revalidate. At 939.8 full gas, pose heading 31.197, route bearing -148.824. Planned radius 86.294. 19 departure leg installations, 18 replacements; first at 939.8 then 1004.4, 1033.25, 1061.3, roughly every 28 s thereafter. Average REALIGN compact speed 1.377 b/s. At 1340.85 X654.73 Z1347.78; initially traveled away from destination, repeatedly reset the geometric tangent as actual yaw lagged. Example 1372.35 control wanted differential -105.95 RPM, forward-only allocation constrained differential to available common drive 27.8 RPM; observed motor moment differs from model. Root issue is geometric plan replacement without a bounded convergence alternative. For full-balloon nearly opposite heading (>150 deg) start incremental course pursuit, no stored geometric arc. If a geometric full-balloon departure loses tracking, switch directly to same rolling pursuit. Incremental reference max 22 degrees, target 1.6–3 b/s, current nominal thrust allocation retained. At <=5 degrees hand off cruise, no new arc. Existing clearance admission and observed-contact guard retained. Tuning is provisional; not a measured flight-time gain. No claim that coordinated arrival is validated by old capture. Revert unsafe widening of fine-yaw descent admission during rapid sink (v140 regression) while retaining verified parallel motion at stable rates.


## Relocated core/domination_attitude.lua comments

-- Retain learned bias at zero error. Integrate only toward available authority.
-- Tilt error independent of heading: align body up to world up. Avoid coupling yaw error into pitch/roll.
-- Near level ye is signed desired yaw; at large tilt use heading error and limit yaw.
-- At the ambiguous +/-180 boundary keep the chosen turn direction rather than chatter.

## Relocated core/domination_kinetic_calibration.lua comments

-- Length framing prevents accidentally matching ambiguous peripheral IDs.
-- as evidence of a changed network. Only use cached fields for expected idle
-- A sample crossing a command revision cannot establish a changed physical identity.
-- Retain the last live-confirmed identity only for comparison, never to grant a new budget.
-- live health separately handles absent source, failed reads and actual overload.
-- from below the normal ceiling; keep any even stricter cap already live.
-- Startup restriction is an effective, temporary bound, not a learned cap.

## Relocated core/domination_replay_context.lua comments

-- command batch and measured motor health are joined by session and revisions.
-- device rows. Those remain independently recorded in the burners stream.

## Relocated core/domination_actuators.lua comments

-- possess a live supervisor lease. No generic override or network RPM API.
-- Zero is idempotent and can be retried once. Never accept nonzero RPM.
-- A requested off level maps to this burner controller's measured floor.

## Relocated core/domination_flight_events.lua comments

-- Announce departure only once the authorized departure procedure can run.
-- Arrival at the test area is only an intermediate stop; announce final
-- approach/descent on return (or ordinary arrival after an aborted test).

## Relocated core/domination_communication.lua comments

-- Rednet sender, never a payload field, namespaces requests and replies.
-- Reclaim only a fence whose accepted timestamps can no longer be valid.
-- Every bridge keeps its own sequence and boot epoch; an older boot cannot
