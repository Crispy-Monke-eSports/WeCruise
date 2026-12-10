# Passenger performance calibration — 2026-12-09

Source: the supplied flight Recorder, flight 5-1796847966744-1, commits 8e9916f and 750c2f3. Four active braking results: 1.96 / 5.44 / 5.68 / 5.77 b/s entry, 1.90 / 3.40 / 3.15 / 3.40 s, 2.39 / 10.89 / 9.57 / 11.69 blocks. The three fast trials average roughly 1.6–1.8 b/s²; those are not validated passenger comfort values. First calibration: service model .36, emergency model .45, existing mass/pressure correction and 3-second reaction reserve. Live radar speed planning uses the service model; the hard obstacle stop check uses the emergency model. Normal motor hard bounds stay 256/128/64 RPM. The new speed controller retains integral drag compensation near the target while cutting positive thrust at the protected limit; ordinary thrust slew 36 RPM/s and envelope recovery 12 RPM/s.

Ordinary alignment target 4.5°/s, 128 differential RPM; maneuver-only soft tilt 3°, rate 3°/s. Hard tilt/rate, pitch and roll PID, arrival dwell and minimum measured clearance, and cruise attitude limits are unchanged. Detours/precision keep their more conservative yaw profile. Climb max 1.8 b/s, descent max still 1.5 b/s. On observed excessive sink, predict position 9 seconds ahead and restore gas sooner, at up to 450 m³/s of requested aggregate target increase, still bounded by real chamber capacity and per-burner write constraints. Increasing gas while sinking can retain a valid lease across harmless changes; deflation is fenced by new physical bounds, generation and health.

For short/medium trips (up to 350 blocks), select a lower candidate based on fresh down radar, sea floor, a 30-block buffer, minimum Y115 and the current directional rolling corridor. Fixed beams cannot certify an entire volume or an unobserved route. Live radar and braking gates remain; a rise in terrain or blocked forward terrain can trigger a guarded climb toward Y185. Larger routes retain Y185. Begin stationary course alignment during departure climb only after full turn clearance, adequate gas and reserve evidence; an invalid turn stops yaw without cancelling a safe vertical climb. On the final 60 blocks, with speed at most 2 b/s and adequate full clearance, overlap approach descent only to a high buffer above observed terrain, not actual landing clearance. Final descent still requires ordinary position, heading and terrain evidence. Announce descent when that earlier approach begins.

The changed constants are provisional first settings, not physical certification or a measured time saving. Historical calibration checks retain unchanged pitch/roll gains and hard bounds; exact outer-loop output comparison is replaced by same-input inner attitude comparison, unchanged HOLD/FAULT behavior and explicit performance/guard regressions. Real flight and replay must confirm travel time, pitch/roll, stopping distance, vertical overshoot and write supersession before further increases. Test comparisons are recorded and do not automatically retune the passenger brake model.

## T1 authority after the isolated 24-RPM navigation evidence

T1 (aft lateral propeller, RSC 5) now accepts the full signed hardware range -256..+256 RPM. In radar-authorized local relocation, a separate lateral gain (800 RPM per b/s of body-axis error) and 96 RPM/s slew can request that full range; the longitudinal precision ramp no longer limits T1. The target speed remains 0.35 b/s, so this is not a request for maximum speed near a destination. Heading compensation has a separate bounded 96 RPM differential yaw budget while high lateral authority is active. Warning, degraded health or loss of the local corridor withdraw the higher T1 allowance immediately. Ordinary cruise correction, emergency braking and close arrival caps remain unchanged. The high-power lateral gain and yaw compensation are provisional until measured in a real flight.

## Follow-up from isolated actuator measurements (163df9c)

Raw pose log at Y185, pressure approximately .612: isolated T1 +256 RPM settled near -0.33 b/s body lateral velocity and +1.36 deg/s yaw; -256 near +0.42 b/s and -1.36 deg/s. Full differential yaw reached approximately 6.9 deg/s late in its 20 s pulse (peak 8.04). These are velocity observations, not a calibrated torque curve. The local-only partial lateral drag feedforward starts at 430 RPM/(b/s) for positive body lateral demand and 540 for negative, scaled by sqrt(.60/physics factor) within bounds, faded over the last .05 b/s of velocity error. No positive lateral drive beyond the target; stale accelerating RPM is dropped before counter-thrust. Local yaw feedforward -.23 RPM/RPM (previous -.30 unchanged outside the strong local mode), slew 64 and bounded local trim 24 RPM; independent differential room preserves the preexisting common-main limit. The existing .35 b/s local speed, radar and cruise attitude limits remain. These provisional coefficients require a compensated local-trip validation; isolated test outcomes cannot establish the exact best gain.

Power cut 17 reached 5.276 b/s sink. FULL_LIFT demonstrated some extra lift above the usual 56 RPM ceiling, but not a sustainable ceiling. When actual sink exceeds 1.5 b/s and vertical velocity error exceeds .6 b/s, allow a graded collective ceiling up to 64 RPM at 2 b/s error, only with functioning gyro and no overhead climb block; normal mixer prioritizes attitude and hard actuator bounds. Normal climb/descent speeds and 56 RPM ceiling are unchanged. Existing balloon recovery and emergency stop remain. No claimed physical performance improvement before validation.

## Kinetic overload recovery

A positively observed overstressed network is initially recoverable for five seconds. Stop horizontal drive while overloaded, retain the accepted flight and reduce the normal actuator group ceiling to 75% of the highest observed group command, bounded by the previous ceiling. Subsequent reductions wait at least one second and require observing the lower applied target; zero target observations do not teach a zero ceiling. The normal controller and replay share this allocation. Also derate groups sharing the reported network ID. Apply symmetric lift/main scaling to preserve relative control allocation. After 60 seconds without overload, probe upward at at most 1 RPM/s. Learned ceilings survive restart only after the current actuator mapping and observed network identifiers match the saved record. Actual kinetic capacity is not inferred from RPM alone. Persistent overload, missing peripheral, invalid target or other real fault still latches FAULT. Raw destructive commands deliberately remain exact; a transient overload interrupts that pulse, records the partial result and continues the campaign after recovery. No automatic revival of already latched faults.

### Guarded short legs and time estimates

Core ranks only Domination's existing supported motion (forward, bounded
reverse, or a short fixed-heading body-axis move), using stopping, turning
and settle costs. Reverse remains limited to the existing distance, speed,
height, and rear stopping corridor. Fixed-heading translation keeps a
speed envelope on each axis as well as a shared horizontal cap. All
directional observations must still cover the displacement and stop;
a lost corridor or authority produces braking rather than another leg.

A healthy, observed realignment may start strictly capped forward
translation near the intended course. A slow near-target approach may
combine counter-thrust with a small final turn when its projected stop is
within the one-block arrival footprint. Neither combination can relax the
normal altitude, final alignment/landing, warning, or HOLD gates. Faster
cruise is not inferred from isolated maneuver samples.

Core's existing ETA field estimates remaining climb, turn, translation,
descent and settle. It is cleared on authority loss, stale/incomplete
evidence, uncertainty such as obstacle avoidance, or automatic revalidation.
It is an estimate based on observed local terrain, not a map or an approval
to descend; Bridge and Passenger still read the same value. Lower cruise
candidates are evaluated only within the observed corridor and no speed
bonus is extrapolated to untested heights.

The model and permission changes are covered by synthetic fixed-radar
fixtures and existing replay/flight regression tests. Those fixtures do not
measure travel-time gains or physical braking. Compare forward vs reverse,
6-block diagonal vs crab, protected 30-degree overlap, and arrival approach
on the same height/route/load before adopting more aggressive limits. Keep
actual stopping error, peak roll/tilt and minimum clearances alongside
elapsed time; attach the full commit hash and preserve all raw recordings.

### Motor allocation, protected turn aid and kinetic telemetry

The controller requests normalized forward and lateral force, yaw moment, pitch, roll, and collective lift. One deterministic allocator sets final RPM from available motors, calibrated directions, hard ceilings and measured shared kinetic budget. Its residual limits each integrator independently while allowing it to unwind. This is a relative force model, not SI thrust. Permission, topology, stress ceilings and budget feasibility are checked again around yielding motor calls.

A specifically authorized departure turn can use bounded same-sign T1 yaw aid for outstanding moment, without trading away the main motors’ differential effort. It fades with approach angle and measured lateral drift (bounded conservatively using total horizontal speed). It requires a fresh fully clear swept corridor and is withdrawn if that permission changes. There is no T1 turn aid in cruise, final precision, avoidance, HOLD, hardware degradation or test override. Predictive braking uses remaining angle, measured angular rate, tilt/pressure, available differential RPM and inertia to start counter-yaw before the target. It can only learn a lower braking estimate from ordinary repeated counter-yaw observations. The previous cruise/final-heading bounds are unchanged.

The requested 45–60 s turn is still a development target. The recorded FAST 180° run took 86.35 s. Mock comparisons verify signs, caps, interruption and stop-envelope behavior, not real turn time, stopping error or passenger comfort. Re-test both directions against that baseline in-game before increasing authority. Survey 163df9c isolated T1 response supports the sign and only a provisional share; it does not identify independent force curves for all motors. Per-direction coefficients default to 1 until matched repeated +/- runs at known load and pressure, with held-out runs; invalid coefficients fall back to 1.

Unavailable motors are excluded from normal allocation. A reachable horizontal controller still receives zero when stopped; a write receipt and a verified zero readback are recorded separately. A visibly disconnected controller is not treated as stopped. Remaining lift motors use the existing lift-geometry basis, weight attitude ahead of collective, and flag infeasible requests; this does not restore route authority or permit unmapped motor substitution. Degraded flight requires controlled in-game acceptance; there is no verified rescue claim if lift is physically insufficient.

The RSC readback observes target, speed, overstress, source and network ID, but does not establish a safe stress/capacity budget by itself. A parked, surveyed rig can configure `kineticMeters` with its exact network IDs, stressometer names exposing `getNetworkId`, `getStress` and `getStressCapacity`, and measured positive stress units per target RPM for each known actuator on each measured network. All values are checked, a 10% capacity reserve is held, and simultaneous motor decreases are not credited toward increases. If no such measurements or a mismatched controller identity is present, predictive caps are absent and reactive derating stays active. The shipped config intentionally contains no speculative stressometer or calibration. Running cost is bounded by the seven actuators and by the number of explicitly configured meters, using the existing slow health poll.

### Optional measured cruise bands

`cruiseAltitudeEvidence` in the canonical Core configuration is disabled.
[0bfd307](../test-results/2026-12-09-0bfd307.md) measured ordinary cruise at
Y185 (median 7.118 blocks/s, peak 7.431 blocks/s, about 254 RPM). It does not
establish a speed curve. The lower-altitude rows in
[163df9c](../test-results/2026-12-09-163df9c.md) were contaminated by terrain
or water proximity or used a different maneuver; they are not calibration
inputs. Do not copy the synthetic test profile into production.

To fill the profile, collect steady ordinary cruise segments at each
candidate height using the same build and payload, with both directions and
matched weather/pressure conditions. Retain the full recorder archives and
record commit, actual height/rate, pressure, mass, tilt, command/readback
and clearance. Reject acceleration, braking, drift, overlap, stress-capped,
terrain-confounded and sensor-stale windows. Hold out at least two
independent runs per direction per height; use the lower of the two
directional lower-quartile steady speeds rather than a peak. Review those
runs against the active hardware/calibration before enabling the table:

- `commit`: full 40-character hash for the reviewed campaign.
- `massMin` / `massMax`: tested common mass interval across bands.
- `rows`: 2–12 ascending, nonoverlapping bands, each with `y`, `yMin`/
  `yMax` (maximum 4 blocks wide), `pressureMin`/`pressureMax`, conservative
  `speed`, and integer held-out `forwardRuns`/`returnRuns`.

The live ship must match the measured mass range and the pressure range at
one observed height. The lowest safe candidate also needs an observed
band, otherwise the existing default wins. No interpolation or
extrapolation fills missing bands. The planner compares climb, horizontal
travel and descent at every observed candidate inside the existing radar
corridor; the estimates never increase physical limits. Core's ETA uses
the same estimate when available. Keep the table disabled after hardware
or flight-control changes until the measurement remains applicable.
