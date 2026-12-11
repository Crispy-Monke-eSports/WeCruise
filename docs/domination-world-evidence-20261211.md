# Domination: verified world and test-campaign evidence

Source: user-provided 2026-12-11 world archive, matching latest.zip, and
Modrinth manifest. Flight recording commit **be640142**, NOT the newer v2
migration on main. The world contains the exact same latest.zip bytes.
Only derived engineering evidence is checked in; do not commit the world,
player data, network IDs, or raw logs.

## Hardware and geometry

Sable 2.0.6 active sublevel record in overworld sublevels/r.0.0.0.slvls,
sector 4. Selected by exact configured radar and propeller positions,
not by assuming the largest object is the ship. Decoded 42 plot chunks,
32,229 non-air static block cells and 836 block entities. All block entities
match the block palette namespace at their saved coordinates. Static hull
bounds relative to radar origin (half-open): x [-28,29), y [0,41),
z [-49,53), exactly the installed hullBounds. All 19 radar mounts and 12
propeller bearing mounts match installed configuration; directions match
the block states. Rotating blade contraptions are not included in the static cell count.
All 12 linked contraption entities were independently decoded from the
Anvil entity regions: 8 × 85 lift cells, 2 × 57 main cells, 2 × 9 side cells
(812 total). All mounted axes, radiusSquared (74.5 / 32.5 / 6.5), and signed
axial intervals match the installed rotor profile exactly.

42 adjustable burners, 9 speed controllers (7 flight groups; do not infer
the remaining controllers are propulsion), 12 steam engines, 9,238
envelope blocks. Reported mass is 13,152.125 throughout all 254 retained
physics samples. Inertia near level at session t=500.05:
```
[ 7525585.313   -16134.347      459.557 ]
[  -16134.347  7390679.828   204783.235 ]
[     459.557   204783.235  2362956.966 ]
```
Center relative to radar origin: (0.58471,17.96887,1.00081).
Saved pose after recording: (432.99446,185.05751,63.43375).
Use full tensor and live pivot; do not identify raw thrust units with
world acceleration without calibration.

Manifest: Minecraft 1.21.1; NeoForge 21.1.268; Create 6.0.10;
Sable 2.0.6; CC:Tweaked 1.122.0; CC:Sable 1.3.4;
Create Aeronautics 1.3.3; Create Avionics 0.7.0; Create Flight Control 0.8.5.
65 declared files. Manifest is not installed jar bytecode or a runnable
server; exact mod behaviour has not been executed.

## Test campaign (not ordinary navigation)

Recorder started t=179.4, retained detail t=500..754.45, status ACTIVE.
First 9 segments evicted (153,738,367 bytes), no declared drops.
7,193 pose samples in summary, 3,829 retained.
Summary reports 444.246 blocks horizontal distance, 208.292 vertical
distance, max speed 40.947 b/s. The reported max is from evicted detail;
cannot validate its physical meaning or use it to fit the plant.
All retained horizontal speeds <=0.02215 b/s.
Lifecycle events: ALIGN t=308.25, DESCEND t=398, DEPART/CLIMB t=587.60,
BAND t=728.45, ALT_HOLD t=728.55. No completed BAND/YAW_AB or full test
campaign outcome recorded. Old CSVs (40 files, 53.8 MB uncompressed)
and interrupted test result journals are available privately in the world;
use chronological calibration splits and version-specific models.

Retained 3,828 control samples: 359 emergencyBrake, 356 safety EMERGENCY
(196 STARBOARD_STOPPING_MARGIN, 160 VERTICAL_OR_MANEUVER_CLEARANCE),
one LIMITED; 3,471 NORMAL. 507 health polls: none report gyroFault,
blockDrive or degraded; 155 have at least one incoherent lift revision.
Maximum retained tilt 0.157 degrees. Median dt 50 ms, P95 100 ms,
P99 150 ms. Retained control frequency about 15.0 Hz, not a controlled
comparison with earlier flights. 254 burner supersession events and 81
reconciliations are retained in the complete event stream.

### Actual near-field case at landing site

At t=570.35 pose Y=90.38660, horizontal speed .002747 b/s,
vertical speed -.129089 b/s, outward starboard velocity 0.
The starboard_2 beam at t=570.30 reports raw 26.38856, hull-corrected
3.26722. Its endpoint is (396.00007,80.96917,62.51766).
Safety reports available 3.24727 vs required 4, velocity 0 and
EMERGENCY_STOP, STARBOARD_STOPPING_MARGIN. The world chunk confirms
a cobblestone block at (395,80,62), with air at (396,80,62). This is
a real terrain contact, not a phantom reading.

Offline full-cell static ship distance to that terrain cube at the logged
pose is at least 19.448 blocks (conservative per-cell world AABBs).
The minimum independently decoded swept-rotor-cylinder AABB separation
is 21.247 blocks. This one-cube query excludes other terrain and dynamic
contacts; it is NOT a flight clearance certificate. It explains
why applying a global hull support to an isolated ray may greatly
overestimate the near-field risk. Do not remove the conservative guard
until a local swept-volume model and adversarial replay qualify it.
For descent, t=557.80 records down available 2.93057 vs required 3.72827
and actual downward speed .281616; treat this as a distinct vertical
stopping constraint, not equivalent to stationary lateral proximity.

### Test admission repeats the earlier dwell failure

During BAND, 340 retained pose samples (141 OBSERVED, 84 RETAINED,
114 UNKNOWN, 1 ESTIMATED). Reconstructing the basic stationary/altitude,
direct reserve >=2, saturation/shortfall gates from retained navigation
replay yielded only 2.85 s maximum contiguous qualification, vs required
3 s. This is an upper bound because all other freshness/clearance gates
were not reconstructed. A replay of this partial gate with the previous
bounded RETAINED pause policy still reaches only 2.85 s, because real
UNKNOWN intervals reset qualification. Another dwell adjustment alone
will not fix the source of the instability. The recording ends 26 s into BAND, so no
timeout or permanent deadlock is proven. Earlier saved journal records
a MAINS_ONLY yaw probe interrupted after 10.85 s due to height/clearance
at Y182.998; its peak yaw 2.642 deg/s is not a completed yaw benchmark.
The next architecture must have a common evidence/admission service
for experiments AND regular flight, without inventing motion authority
during ambiguous observations.

## Required overhaul acceptance

* Offline active-plot reader and coordinate/terrain fixtures are the first
  geometry input, not a new onboard collision certificate.
* Separate actual hardware source/overload and topology from mutable
  target revisions, then calculate conservative command and kinetic
  intervals and measured force/moment capability. Preserve the existing
  actuator gateway.
* Replace global side/vertical stop coupling with six signed continuous
  constraints and a single grade/owner; stationary clearance restrictions
  must not cause unrelated emergency counterthrust. Confirm static,
  dynamic, unknown and swept rotating-volume counterexamples.
* Make one route/reference owner for takeoff, transit, terminal and
  experimental setup, with resource pauses separate from geometry.
* Retain a decimated chronological full-flight stream plus bounded high
  detail. Preserve extrema with timestamps, provenance and surrounding
  evidence before eviction. Do not fit from an untraceable summary peak.
* Run frozen chronological replay and closed-loop plant against real world
  geometry before enabling new authority, then actual Minecraft tests.
  This archive contains no runnable mod jars or full physics engine, and
  no such runtime test has been performed.
