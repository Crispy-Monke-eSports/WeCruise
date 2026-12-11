# Coordinated motion and planned terminal arrival

## Evidence and scope

The flight recording from build ea57029 arrived, but had 43 vertical recovery episodes (183.6 seconds), 66 superseded motor batches, and 883 superseded burner writes. No observed kinetic overload occurred. The original controller used a velocity-error-driven gas loop as well as a fast lift loop; transit descent could trigger a full climbing recovery, then immediately restart the same descent. Incoherent stress polls also removed an existing budget and revoked otherwise ordinary motor writes.

## Design

- Core retains sole route authority. Guidance proposes a bounded-curvature forward-only terminal path to the destination and requested heading; the six Dubins words are verified numerically at their endpoint. The plan is ephemeral and re-created from live pose, never persisted as clearance.
- Entry is prepared at braking distance; projection advances monotonically in a bounded local window. The tangent reference plus cross-track correction controls yaw; curvature supplies rate feedforward, which is acceleration limited. Translation follows the tangent and slows on remaining path length and the terminal distance. The provisional 1.6 b/s curve speed and at least 32-block radius are comfort parameters, not measured optimum.
- The approach can descend concurrently toward a stable buffered transit height. Live full-direction radar, stopping distance, ceiling, floor, lift reserve, tilt and speed checks remain mandatory. Fixed radar beams cannot establish that all space between observations is clear. Missing clearance or excess tracking error causes a guarded brake/reacquisition rather than granting an exception. Final landing still requires the existing position, heading, clearance and dwell gate.
- Fast motors own the vertical speed reference. Transit acceleration away from zero is jerk-limited, with immediate reductions for safety. Ordinary gas trim offloads filtered collective demand with a bounded rate and measured-volume lead; genuine emergency fill and safe takeoff remain distinct. Mild, safely stoppable transit overspeed arrests without a commanded climb; the live route can continue at a restricted speed. This does not impose a universal physical jerk limit on the craft.
- The stress-meter anchor is a bounded-age observation, not an authority lease. A new inconsistent poll cannot renew the anchor or credit pending reductions; acknowledged increases consume room and new meter usage can restrict it. Confirmed topology/capacity changes or hardware faults still revoke unsafe commands. Loss of predictive evidence uses the existing reactive fallback.
- Recorder includes observed acceleration/jerk (finite differences of qualified velocity observations), commanded vertical reference, and motor lease rejection reason. These enable comparison of actual comfort, recovery episodes and discontinuities; numerical differentiation is noisy and not an independent acceleration sensor.

## Verification and deployment

Regression coverage: tests/curved_approach.lua, tests/transport_regressions.lua, tests/landing_gas_stability.lua, tests/actuator_allocation.lua, tests/safety_supervisor.lua. The package now exceeds the previous 512 KiB installation contract. Bootstrap revision 6 raises only the total role budget to 640 KiB; see boot/README.md for the required one-time migration of older loaders. Per-file limits, syntax and rollback checks remain.

No new Minecraft flight has been performed. The planned curve is not a map-based path planner, no globally optimal flight time or measured reduction in jerk is asserted, and final landing remains a separate verified low-speed maneuver. Compare a new Recorder against the baseline using recovery counts, lease rejection reason, commanded/observed acceleration, jerk, actual heading at terminal capture and travel time. Issue status remains the maintainer's responsibility.
