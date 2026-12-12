# Flight system v2: architecture and migration (#57)

## Failure evidence (be64014, 2026-12-11)

The uploaded recording started already airborne and almost on the outbound
bearing. DEPART completed at 5.1 s. The first terminal plan started at 11.25 s
and was revoked at 11.60 s when all four lift target-revision fences conflicted.
A retained reserve of 6.248 normalized units became 0, even though the source
and rotation observations were positive. This is uncertainty in spare-command
authority, not proof of actual lift loss. The first counterthrust was +256 RPM
on both mains. The planner then deleted the curve, latched emergency braking,
waited for four continuous seconds of evidence and repeatedly chose the same
geometry after REALIGN. Four tracking episodes totalled 1.7 s at navigation
publication; PAUSED totalled 71.7 s. 928/1117 active control samples reported
emergency braking; 1094/1117 safety samples reported NORMAL. The route gained
only 5.47 blocks toward the destination in 89.45 s before manual HOLD.
The first 758.71 block path was 1.72 times the roughly 435 block direct distance.
No actual gyro/drive/degraded fault was reported by the 194 health snapshots.
These observations do not certify every unseen volume or future flight.

## Target architecture

Separate six concerns and give each exactly one owner:
1. Observation: timestamped pose, radar, gas, rotor and health evidence.
   Separate source/topology/rotation/overstress from mutable RPM targets.
   Preserve provenance, generation, expiry and explicit contradictions.
2. Capability: conservative signed force/moment, acceleration and braking
   envelope, not a boolean 'reserve ready'. Track acknowledged and pending
   commands in a monotonic ledger. An uncertain reduction never releases
   capacity. Do not equate an ordinary command change with hardware failure.
3. Route: one persistent geometric route, with takeoff clearance, joining
   segment, transit and terminal capture; explicit plan ID and progress.
   Plans have no authority. Compare direct+turn and curved alternatives using
   actual path length, feasible acceleration and time, and reject unobserved
   terrain as clearance evidence. Replan only on geometric invalidation,
   route change or bounded fallback. Resource uncertainty is not geometry.
4. Reference generation: one time-continuous velocity/heading/altitude
   profile constrained by capability, corridor, acceleration and jerk.
   Integrators do not reset just because the display phase changes.
5. Safety: one live decision over actual motion and current evidence. Axis
   constraints, service brake, emergency stop and physical fault are distinct.
   Navigation cannot latch emergency counterthrust for resource loss.
   Actuator leases retain existing generation/staleness fences.
6. Control: retain validated attitude feedback and hardware HAL initially;
   replace ad hoc per-phase allocations with one signed constrained wrench
   request. Slow buoyancy offload must not fight the fast vertical regulator.

The controller's status is a projection of the route/execution state, not the
source of movement authority. Do not create a second actuator writer or
bypass the existing live guard during migration.

## Migration and acceptance

- Slice 1: resource execution state independent of curve geometry; explicit
  service-brake request and independent physical emergency classification.
  Resume on fresh evidence; repeated resource loss falls back once rather
  than cycling through identical paths. Preserve existing independent
  radar, stopping, topology, generation and operator HOLD protections.
- Slice 2: replace whole-target-revision coupling with separately time-fenced
  hardware identity/health and conservative per-motor command intervals.
  Test actual overlapping target read/write traces, source loss, overload,
  topology change, stale and reboot. No new credit for uncertain evidence.
- Slice 3: single route/segment owner for departure, transit and terminal;
  vertical/horizontal profiles and guard limits applied without losing plan
  progress; no phase-specific duplicate qualification timers.
- Slice 4: shared signed physical model/allocator, validated against actual
  rotation, thrust, acceleration and yaw inertia with held-out flights.
- Slice 5: chronological replay of production workers plus closed-loop plant
  with actuator lag, gas, sensor delay and terrain. Compare against frozen
  raw logs. Tests with constructed snapshots alone are insufficient.
- Final acceptance: full departure to verified arrival in open terrain,
  repeat with initial course offsets (0/90/180 degrees), sensor jitter,
  temporarily missing resource evidence, a real lost source, terrain and
  roof obstacles, and operator HOLD during all segments. No new movement
  on missing required evidence; no unbounded stop/replan cycles; no emergency
  counterthrust without an explicit safety or physical fault reason. Measure
  mission time, useful progress, service/emergency duty cycle, update rate,
  altitude error and arrival error. Run new Minecraft flights, not just CI.

## Initial command-interval prototype (shadow)

At the first failed curve, the health read started at 44.35 s and published
at 44.55 s (session clock). The four observed lift targets were 46,45,47,46
RPM. The overlapping writes were 45,44,46,45 RPM, all accepted at 44.60 s.
A complete interval covers the observed values and pending targets; no
pending decrease frees capacity. This establishes only a command upper bound,
not usable lift or stress reserve. The shadow journal has 64 entries per lift
motor, fails closed on gaps, unknown writes, source/identity loss and expiry,
and logs explicit `usableForMotion=false`. It does not change `P.lift`.

This document is a migration contract, not evidence that the full new flight
system exists. Slice 1 is deliberately bounded. Slice 2 has a command-interval
prototype in shadow; independent kinetic/rotor capability and motion admission
remain open, as do slices 3–5.

## World-backed verification inputs (2026-12-11)

See [verified world survey and campaign findings](domination-world-evidence-20261211.md). The uploaded world and recording are now available for offline analysis. The current evidence confirms the exact mounts and static bounds, a real near-field terrain contact, and repeated test-admission timing failures. Do not use the test campaign as evidence of v2 performance: its installed commit predates v2. The offline active-sector reader does not add onboard authority.

The next shadow evidence slice exposes six signed-axis stopping margins separately from stand-off reserves in restricted safety results. Legacy collision/lease authority remains unchanged. Recorder retains the peak speed's source, pose, revision, before/after samples and detail segment even after eviction. This does not turn an isolated extreme into a validated speed calibration.

## Implementation status — 2026-12-11

The second-generation capability path is now active when a complete, fresh motor/network/meter observation and all eight lift bearings qualify. Command revisions are no longer treated as source changes. The interval charges possible increases without crediting pending decreases; incomplete data does not qualify the new path. Existing measured fallback and hardware-fault guards remain. Both the motion decision and motor allocation lease expire with the evidence used.

A single route identity now spans departure, transit and terminal tracking; local curve replacement increments its leg revision, and transient corridor loss suspends execution without immediately discarding the geometry. The same admission helper is used by normal and test flight. This is not yet a globally mapped 3D route: the existing radar and terminal clearance guard remain authoritative.

Radar reads include the nominal ten-tick internal cache period and measured acquisition skew. The six-axis guard distinguishes stationary positive terrain stand-off from an emergency outward stopping violation. Dynamic/unknown contacts, rotation, motion and invalid geometry still require the appropriate stopping or hold response. The cache period assumes the configured simulation tick rate; variable server timing and full swept-volume coverage still need validation.

Independent CFC body-state observations, signed rotor response and the constrained predictive six-axis allocator are logged in shadow mode. They do not issue commands. No direct physics impulses are used. The existing motor gateway remains the only actuator writer. Applied-force calibration, CFC reference-point/frame checks, lag-aware control tuning, and full-flight Minecraft validation remain open.

Private archives, mods, raw world saves and decompiled implementations are excluded from the repository. Only original project implementation, tests and derived engineering parameters are committed.

## Sole V2 allocation and estimator — 2026-12-11

The pre-overhaul flight implementation is preserved on `legacy/flight-v1`; the last transitional implementation is on `legacy/flight-v1-v2-transition`. Main no longer contains or calls the old lift/main allocator or a separate shadow allocator. The existing calibrated attitude and velocity feedback, hardware drivers, collision guards, test-actuation lease, recorder and route/capture procedures are shared V2 components, not another selectable flight controller.

The sole allocator solves the signed surveyed wrench within command bounds and the shared kinetic reservation. Its lift preview uses the same projection as final allocation. Ordinary drive, emergency braking and forward curve reserve have explicit priorities. Qualified fresh bearing evidence can modify the allocated command through a bounded raw-force prediction over 20 simulator ticks; no new axis, reversal or unsupported actuator is admitted. Missing bearing/COM/stress evidence disables only the predictive correction, not the independent hardware/pose safety gates. CFC velocity is selected independently per linear/angular channel only after current mass, timing, physical reference point and consecutive pose agreement qualify; contradictory or stale measurements lose qualification immediately. The estimator retains redundant pose observations for safety.

This removes the dual implementation, not the requirement to verify the new controller in Minecraft. The predictive correction limits (2 lift RPM / 4 drive RPM per allocation relative to the feasible steady target) are deliberately provisional, and the full applied-force/drag/balloon model still requires flight calibration. No direct physics impulses are used.

The old target-revision lift/stress estimator is also removed from main. A complete V2 command/meter interval is the only ordinary resource admission path. A fresh signed observation of all eight lift rotors is required; any explicit lift source loss rejects retention. Retention of a qualified interval is limited to journal gaps inside its original deadline. A surveyed idle T1 start is charged conservatively without claiming actual source feedback. The safety supervisor requests a service stop when ordinary movement loses interval authority, while retaining independent stabilization, braking, recovery and emergency guards.

Offline reconstruction of the retained private recorder's 507 motor-health observations found 473 qualified by the original V2 interval rules; 31 lacked historical journal entries in the retained recording and three were idle-source transitions. These are replay observations, not a new flight or a claim that the missing rows would fail on a live complete journal. The raw recording remains private.

### Live signed braking authority

The braking envelope now uses the current V2 metered command interval and charges the existing other-axis targets. Equal main counterthrust is projected into the common resource budget; signed fore/aft/port/starboard authority is exposed independently and the conservative minimum remains available for route forecasts. Missing live capability is not nominal braking. A completely stationary, clear, observed envelope with missing resource authority is restricted without classifying it as a collision emergency; actual movement without verified braking remains emergency-restricted. The braking model still uses conservative empirical acceleration constants, not measured applied aerodynamic force.

Identified short command-journal and rotor acquisition timing gaps pause the existing terminal path without incrementing the physical-failure counter. A contradiction during a timing pause is promoted to a physical incident. Persistent gaps still exhaust the eight-second recovery budget; ten seconds of continuous fresh tracking resets the incident budget, not the lifetime recorded pause time. This provisional recovery-window policy remains subject to flight acceptance.

### Vertical departure qualification

The first retained parked-departure recording contained only 7.2 seconds; it showed positive but sub-transport downward clearance, negligible horizontal movement, a clear roof, and all navigation decisions classified as emergency. Departure now emits an explicit vertical-only proposal while waiting for clearance or reserve. The collision guard may classify this as LIMITED only with positive observed clearance, complete known static/no-return beams, near-stationary horizontal/yaw motion, no meaningful downward movement and sufficient roof stopping distance. It still denies horizontal/yaw/descent authority and caps the climb at normal low-clearance climb speed. A rejected concurrent curve is revalidated as a separate vertical proposal instead of holding the previous failed curve's altitude reference. The departure status identifies the specific waiting condition. No reduction of transit or swept turn margins; no claim that the full missing flight was reproduced. Synthetic regressions cover the low-clearance start, successful reacquisition and negative, dynamic, unknown and moving counterexamples.
