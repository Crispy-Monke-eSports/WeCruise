# WeCruise 2.0 migration status

Baseline: [062fb1d](https://github.com/Crispy-Monke-eSports/WeCruise/tree/062fb1d74afa57ee9b5ea021a0dcf430e25e12bc), v1.6.1. Development on main; no physical tests have been performed here.

## Stage 0 inventory

- Core alone writes motor/burner targets. Seven RSC IDs: M1=6, M2=3, T1=5, S1=10, S2=2, S3=7, S4=4, prefix ship_Create_RotationSpeedController_. See core/domination_config.lua for the unchanged calibration.
- 42 mapped burners in core/domination_balloons.lua: FORE/AFT 12 each (5147 m3 per chamber), MID_A/MID_B 9 each (1603 m3 per chamber). Total 13500 m3. Bearing group mapping, rotor envelope and trim ratios remain provisional.
- 19 radars in core/domination_radar.lua: down 0–5, aft 0, fore 0–3, port/starboard 0–2, up 0–1. Layout is relative to down_0 (20481039,101,20485128), bow +Z. Hull 57x41x102. Physical survey still required.
- Existing phases: STANDBY, WAIT_CLEARANCE, DEPART, REALIGN, CRUISE, ALT_HOLD, ALIGN, DESCEND, ARRIVED, HOLD, FAULT; sensor recovery is an overlay. Authorized routes revalidate automatically after restart (see revised stage 4 policy). Audio history attached to mission; old checkpoint stored independently (blackbox.txt, boot maps to /data).
- Boot downloads flat role-specific Lua files pinned to a main commit, including new recorder automatically. Permanent data under /data is outside program versions.
- Existing tests: tests/{audio_switch,avoidance,blackbox,boot_update,expedition,fixed_radar,flight,integration,real_world_survey,sea_floor,v140,v150,v151,v152,v153_display,zones}.lua. From repository root run `lua tests/<name>.lua` (see each script for fixture requirements). Historical TEST_RESULTS.txt is not current test evidence.

## Stage 1 initial implementation

Recorder is integrated into the existing loops, with no additional hardware calls and no changes to PID values. JSONL per stream is a temporary versioned schema rather than the final CSV schema; records carry flight/session ID, local sequence/time, UTC, and detached data. It records existing diagnostics, not invented measurements. New accepted clearance requests a fresh recording, not flight planning. Same checkpoint flight can append a new segment. Post-flight window: 10 seconds. Queue limits: 512 ordinary and 64 critical records, at most 256 rows per writer pass, one-second interval; 256 KiB storage reserve is provisional. No overwrite of earlier samples within the current flight. Recorder storage failures do not inhibit the flight.

Remaining: verify actual throughput and CraftOS storage semantics; add complete PID components, per-write verification, exact acquisition times and complete event/revision coverage; improve transactional recovery and explicit gap accounting, final CSV/schema, deeper analysis tooling, robust migration of older checkpoints (the conservative restart authority policy is implemented below). Mock runtime tests are passing; no physical flight validation has been performed.

## Stage 2 in progress

Bridge now has an independent sender coroutine. The UI never waits for ACK; HOLD supersedes queued ordinary work and is accessible in dialogs. A command sub-protocol v3 inside the existing v2 transport carries Core session, monotonic sequence, UTC issuance time and request ID. Core rejects stale sessions, expired commands and sequences below the high-water mark, including after reply-cache eviction. ACK contains COMMITTED/REJECTED and the same identity. Old clients can still receive v2 telemetry; incompatible Bridge/Core command versions are rejected and must be synchronized by the bootloader. This is not authentication.

Shared source now lives at src/shared/domination_bus.lua; generated flat role modules preserve old bootloader compatibility, checked by CI. Still pending: direct shared-directory packaging without generated copies, explicit RECEIVED event and Core-side priority queue, complete status versioning for Passenger/Audio and telemetry/receipt handling. See restart policy below. A send already yielding cannot be interrupted; HOLD is prioritized at the next sender iteration. Initial CI run found a pre-existing Audio fixture expected the old music path; fixture adjusted to the actual persistent path.

## Stage 4 early safety dependency (partial)

Revised on 2026-12-08 at the captain's request: an accepted route and matching recorder segment retain durable authority across restart, but movement is fenced until stable pose, fresh current-generation radar, physics (fixed layout) and healthy actuators are verified. No new captain clearance is requested on restart or transient sensor recovery. HOLD always revokes authority in RAM even when checkpoint persistence is unavailable; the fault remains latched and the ACK explicitly warns when persistence failed. A completed fixed-layout arrival revalidates in place and holds if disturbed, without automatically taking off. An unaccepted plan still requires initial departure clearance.

## Stage 3 configuration extraction (partial)

Canonical hardware, geometry, calibration, tuning, limits and operations files now exist under config/. The effective flat config is generated to preserve the installed bootloader contract. Radar mount and hull layout and all 42 burner mappings now come from the canonical config; recorder policy is explicit. CI verifies the generated output and checks every baseline configuration value against 062fb1d. HAL read extraction, owned state objects and complete safety generations remain pending.

## Stage 3 actuator gateway (partial)

Motor and burner write operations are now owned by domination_actuators.lua. The gateway checks known actuator IDs, finite integer targets, hard RPM/gas bounds and the supplied generation/freshness lease immediately before and after each write. Core passes a pose/generation lease to fast motor control. If a motor write yields across HOLD or another generation change, subsequent stale writes are suppressed and the same motor worker attempts an immediate drive-zero correction before the next fresh stabilization cycle; failures still latch the existing fault. Burner writes report superseded in-flight operations, and the next gas cycle re-reads actual targets; no unverified automatic gas rollback is invented. A full safety-decision contract, HAL read extraction, actuator feedback verification and state ownership remain pending. Recorder now logs motor-cycle requests/commands, per-device acquisition timing and phase transition events.

## Verification and next work

- Code commit [13a1bd1](https://github.com/Crispy-Monke-eSports/WeCruise/commit/13a1bd1a5f38eca00eed6f03497e6ad0a0768e38): [main diagnostics run 6](https://github.com/Crispy-Monke-eSports/WeCruise/actions/runs/48051231472), Lua and Python both successful. This includes baseline configuration comparison (296 assertions), actuator hard-limit/stale-lease tests, recorder lifecycle/queue/failure tests, 190 Core integration assertions with normal and yielding mock peripherals, and existing navigation, radar, audio, boot and display regression suites.
- The first two CI runs identified outdated Audio path and Bridge synchronous UI fixture expectations; those fixtures were corrected. The next four runs passed. Mock results do not establish physical calibration, timing or collision safety in Minecraft.
- Remaining priorities: extract state ownership, Flight Manager and Safety Supervisor with explicit decisions; complete read-side HAL and generation handling; extract navigation and control without changing calibration; implement Arrival Manager, including central-radar destination altitude, captain decision and bounded automatic local search; finish recorder schema, client contracts and packaging/persistence migration.
- Before physical operation, synchronize Bridge/Core to the same compatible command protocol, test HOLD and restart authority while stationary, measure recorder throughput/free space, and verify actual hardware geometry and actuator responses. No physical deployment or restart was performed by this migration session.

## Flight Manager extraction (stage 4)

Flight Manager now owns the mission, plan revision, fault latch, restart authority, generation and expiring NavigationIntent. Legacy navigation operates on an isolated working copy and publishes the completed mission; Core no longer changes mission fields directly. Checkpoint schema 1 accepts optional planRevision (old active plans migrate to revision 1); depart/resume require exact flight ID and revision. Bridge captures both in confirmation dialogs. Published views are read-only by contract, while snapshot() returns a detached copy. Legacy guidance still combines navigation and phase calculations internally; full separation and sensor ownership are subsequent steps.

## State Estimator (stage 3)

The estimator owns pose/radar/performance publication, separate source revisions and acquisition timestamps. It rejects a completed radar scan from an obsolete generation, projects retained terrain observations into the current pose without mutating raw scan fields, and explicitly invalidates failed pose snapshots. The same pose/radar revision is visible to telemetry, NavigationIntent and Recorder. Native pose position is borrowed read-only by the existing pressure driver. Legacy radar/pose tests and the Flight Manager regression suite are run on main.

## Safety Supervisor (stage 4)

Fast control now receives a separate SafetyDecision with revision, sensor/intent references, generation, expiry, movement permissions, applied limits and reasons. The supervisor uses the existing calibrated vertical/radar protection and preserves controller-local guards. Lost arrival permission revokes the generation via Flight Manager; actuator leases recheck expiry, pose, health, and a newer conflicting radar observation. Gas uses an independent validity check on original/latest intents. No physical regulator values were changed. The decision contract distinguishes route translation from braking/stabilization/position holding; exact mixer output limits still reside in the existing controller. Physical timing/throughput and all reserve strategies need in-game verification.

## Runtime Supervisor (stage 4)

Worker startup, retry, failure classification, cycle timing and missed intervals are now owned by a runtime supervisor. Critical Level/Navigation/Health/Gas coroutine failures revoke movement authority before restarting; the Level worker itself attempts a drive stop. Recorder, display, communications and slow optional telemetry faults remain noncritical, with existing freshness protections. Telemetry includes SystemHealth and independent mission/safety/system modes. Explicitly recorded arrival-revocation events preserve the original safety reason before the new-generation fallback is evaluated. Runtime timing is observational, not a hard real-time guarantee.

## Core communication gateway (stage 2/4)

Core reception, bounded command admission, logical execution and modem reply now run independently. A received HOLD immediately fences the current generation, supersedes queued older ordinary commands and is executed before ordinary work; a pending HOLD cannot publish a navigation intent. Separate RECEIVED and terminal COMMITTED/REJECTED responses, duplicate replay, bounded queues and expiry are implemented. The transport remains the existing v2 telemetry plus command v3 contract. Tests cover queue saturation, priority, session fencing and retries. Filesystem operations remain synchronous in CraftOS; a genuinely in-flight hardware write cannot be cancelled, and is handled by the actuator lease correction.

## Radar, geometry and collision separation (stage 5)

Extracted four responsibility boundaries: domination_geometry.lua (static mounts, hull/rotor envelope, transformations), domination_radar_driver.lua (hardware reads and individual contact/range timing), domination_environment.lua (pure projection, observations and clearance), domination_collision.lua (existing collision/braking policy). domination_radar.lua is a compatibility entrypoint; existing navigation and controller interfaces remain operational. Driver rows distinguish NO RETURN, UNKNOWN, and measured raw distance, and projection carries local/world ray geometry. The projection can be replayed offline with recorded observations. Numerical hull/rotor/calibration values and existing collision policy remain unchanged.

### Arrival assessment and captain height decision (incremental)

The fixed surveyed radar layout now uses the central down_0 reference for requested arrival Y, while other observations constrain the minimum swept-hull clearance. A provisional 1-block hull margin is explicit in operations configuration. Missing observations are UNKNOWN, known obstructions BLOCKED, and absolute altitude conflicts UNREACHABLE. SAFE applies only to the observed geometry, not an assurance of unobserved space. Revised after the 2026-12-08 flight: only sustained observed terrain penetration of the intended level hull triggers WAIT_CAPTAIN_DECISION. A 0.5-block provisional observation tolerance prevents a noisy marginal conflict from becoming a captain request; the actual commanded height is never below the conservative 1-block hull margin. Benign margin adjustments retain the original requested central clearance and report the effective central clearance and approved Y. Unknown observations, temporary outages and other safety limits hold and reassess without a captain dialog. The Bridge can authorize a different central clearance with the exact flight, plan revision and decision ID. A restored decision is reassessed, not replayed blindly. Local alternate landing-site search and physical coverage validation remain outstanding.

## 2026-12-08 real-flight findings and corrections

User-supplied partial recording: 3.672-block requested horizontal relocation, start Y95.17, 100.9 s departure to cruise Y185, 29.9 s course alignment, 27.9 s translation, 70.5 s final alignment, descent at 229.2 s. Recorder stopped at 284.5 s (45.7 MB, storage reserve reached), before arrival verification. The final pose was Y116.53. During descent, highest observed terrain minus central hit ranged 0.548–1.459 blocks (median 1.034); central hit median Y69.85. Old configuration and navigation schema do not contain the later migration fields and no gitCommit is present, so the exact installed commit is not established.

Changes: bounded forward/lateral local maneuvers (8 blocks, 45-degree initial forward cone, 15-degree final-heading change, .35 blocks/s, 24 RPM) require fresh full-direction observations and keep local maneuver clearance instead of automatically climbing to Y185; normal departure remains the fallback. Small yaw sweeps use a radius-times-angle bound including reaction and stopping distance. Fixed-altitude alignment removes the upward ratchet and permits a small settling correction only above known maneuver clearance. Fine gas control offloads fast motor collective rather than chasing small velocity oscillations; ordinary response resumes outside the fine band. Arrival sink braking includes reaction delay. No baseline PID gains, hardware mapping or calibration values changed. New limits are provisional and require in-game verification. Regression fixtures reproduce the observed terrain step and short relocation; they are not a physical dynamics replay.

Recorder preserves raw observations while removing reconstructible duplicated geometry, includes build/segment identification even with old bootloaders, and reclaims a full prior recording only on a new accepted clearance. A same-flight restart never deletes the current recording. Larger persistent disk capacity remains necessary for long flights.
