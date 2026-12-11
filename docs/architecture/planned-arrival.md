# Coordinated motion and planned terminal arrival

## Observed failure and operator requirement

The 2026-12-11 return flight on cea91f5 (X1000/Z500 to X433/Z63, heading 0, clearance 1) arrived in 603 s. The owner reported no actual near-collision during the trip. Recorder showed two planned R32 paths, 18.7 and 148.5 s of tracking, and 120.5 s of subsequent REALIGN/ALIGN. At the first interruption the downward clearance was about 95 blocks and horizontal observations exceeded 230 blocks; a short 1.38 deg/s roll-rate excursion with 0.13-degree tilt reduced sink authority, induced lift braking, and temporarily lowered spare lift to 2.02. The second terminal interruption occurred at X431.17/Z62.27, heading 14.03, speed .19: the remaining ~2-block position correction was treated as a failed route. These are control/plan-quality failures, not proof of an imminent collision. Prefer wide, flowing turns retaining useful forward power over the shortest geometric path.

## Architecture and traceability

Core remains the sole route authority; the existing Safety Supervisor, motor allocator, Engine/Gateway, and gas worker remain the only execution path. The path is not a terrain map or a certificate of unobserved clearance.

| Finding | Design change |
| --- | --- |
| A01 | Plan before braking, typically at least 420 blocks out when required, dynamically up to 900 blocks; optional straight lead, backward comfort speed envelope. No moving stop-distance threshold that toggles a fixed 2 b/s entry cap. |
| A02 | For ordinary flight only, a near-level isolated angular-rate excursion below 3 deg/s can retain the ordinary vertical limit if current corrected downward clearance exceeds stopping distance plus the maneuver margin and sea-floor margin. Near-ground and arrival rate gates remain. |
| A03 | Positive but below-target lift reserve restricts planned acceleration/vertical demand instead of invalidating a clear terminal corridor. Unknown/zero reserve or actual clearance loss remains a hard gate. |
| A04 | Pause altitude and transit height have independent state. Terrain raises the rolling target immediately; lowering is bounded to .35 block/s. |
| A05/A12 | A clear tracking mismatch tries a bounded rolling replan before service braking. Real clearance/authority loss still requests guarded emergency braking. A slow, nearly aligned terminal pose within six blocks can transfer to the existing signed, fixed-heading local translation guard. No relaxed final arrival threshold. Capture is bounded in time and scope. |
| A06/A09/A10 | A straight final leg of at least 32 blocks; quintic Hermite transitions match position, tangent and curvature. The effective curvature bound is sampled with reserve; the fast guard independently checks actual curvature. Cross-track correction uses a fixed spatial scale and fades at the endpoint. |
| A07/A08 | Earlier candidates include 32/48/64/96/128-block radii and radii derived from desired speed and live yaw authority; straight entry lead is varied. Six geometric words are compared where feasible. |
| A11 | A paused approach retains coordinated slow buoyancy offload; genuine emergency fill remains separate. |
| A13 | Signed axis lease changes use measured motion and spare speed margin; near the limit, missing geometry and actual stopping-envelope violations still revoke. |
| A14 | Concurrent departure entry and re-entry use a short stability dwell; live collision/health authority is never latched across a hard loss. |
| A15 | Meter and RSC health reads run in parallel within the same revision bracket; previous measured budget retention still never credits a pending reduction. Actual availability improvement needs new evidence. |
| A16 | Corrected radar hold reason, including direction and policy gate, is recorded with the decision. |
| A17 | Speed planning accounts for shared main-drive/yaw demand, comfort acceleration/deceleration, terminal straight and overlapping descent; ETA includes predicted coupling and local capture cost. |
| A18 | Endpoint, tangent/curvature continuity, raised terrain, reacquisition, signed authority, reproduced terminal pose and synthetic closed-loop tests. |

## Physical and comfort models

The 5 b/s curved and 8 b/s straight ceilings are provisional passenger-motion targets, not a guarantee of attainable speed. Geometry uses v/R and the live yaw envelope; the additional shared main RPM estimate assumes 36 RPM per b/s forward and 45 RPM per deg/s yaw with 20% reserve. These approximate ratios are informed by the recorded straight and curved runs, not an independently identified force/acceleration model. Curves with greater speed retention can be selected despite additional distance; the planner may accept up to 60 estimated seconds over the modeled direct approach for comfort. Live physics, stress caps, radar and existing actuator limits remain authoritative.

Comfort acceleration/deceleration targets (.18/.16 b/s²) are nominal speed-reference slew rates. The actual hard stopping envelope uses the existing conservative physical braking model and overrides the comfort ramp immediately. A bounded command drag feedforward avoids requiring a large steady velocity error. No physical jerk or acceleration guarantee is made.

The geometric transitions are quintic segments in nominal arc-length coordinates, with sampled curvature/metric checks and conservative distance scaling. They are not exact Euler spirals or an analytic global optimality proof. Local live radar cannot establish clearance in unsensed space. The final landing still requires the existing measured position, heading, clearance and dwell gate.

## Verification boundary

Regression tests compare observed failure cases and synthetic vehicle inertia with real regulator and allocation code. The synthetic dynamics are intentionally approximate, not a Minecraft simulation or validation of the new physical coefficients. No new in-game flight, measured comfort improvement or stress-availability benchmark is claimed. Compare a future recording on the same route using curve entry/exit speeds, actual radius, terminal error, motor signs, time, peak/median acceleration and jerk, recovery and lease rejection reason. Issue status is left to the maintainer. Bootstrap revision 6 remains sufficient; see boot/README.md for older loader migration.
