# Earlier campaign evidence

Historical results copied from earlier conversation analyses; raw earlier Recorder archives are not available in the active runtime. Exact segment provenance for individual measurements is stated only when supported.

## Commit a3d59f9065ac6c456de589a9c8562a014cb977b0

- Ordinary local relocation to X433 Z63, 5.292 blocks, 355.7 Core seconds, final error 0.023 blocks, peak tilt 0.157°. Fixed Y185 climb and descent dominated the flight. Requested 1 block center clearance, final 0.865 blocks; 975 burner supersessions, 82 generation corrections, 16 lost Recorder entries.
- Early test campaign: CLIMB aborted with TELEMETRY_OR_RESERVE after approximately 0.1 s, maximum horizontal speed 0.058 b/s. No acceleration or braking tests completed. The newer gas timestamp was incorrectly compared with the older pose timestamp.

## Commit 8e9916f4e03844d17c2b41d1ddbd7a589d3d560f

Earlier test segment (before updating Core during return; see previous analysis):

| Brake trial | Entry b/s | Seconds | Distance b |
|---|---:|---:|---:|
| 1 | 1.96 | 1.90 | 2.39 |
| 2 | 5.44 | 3.40 | 10.89 |
| 3 | 5.68 | 3.15 | 9.57 |
| 4 | 5.77 | 3.40 | 11.69 |

Three 180° test turns: 103.2, 104.5 and 86.7 s. Maximum observed speed 6.31 b/s; max altitude Y225.42; practical plateau about Y224.85 with 13,500 m³ gas and 56 RPM collective. Stigningsprov ended by STAGE_TIMEOUT, no destructive tests ran.

## Commit 750c2f3f0f4e1bd48d80dd4b1e24dd8538d62196

Later return segment in the same earlier recording: ~232 blocks, 421 s after sensor revalidation; ordinary turn 132 s; final error ~0.03 blocks, hull clearance 1.17 blocks. Previous analysis recorded the 34 min 9 s whole recording size 623.2 MB and zero dropped rows; those aggregate figures span both commits, not a single segment.

## Interrupted first version-3 run

Archived Blackbox backup retained first STEP acceleration result (peak 6.04 b/s, 255 RPM, peak tilt 0.80°, 60.05 s, 250.38 blocks, brake entry 5.66 b/s). The checkpoint transaction failed before brake result commit. The backup has no verified Recorder segment hash in this report; do not attribute its metrics to a guessed commit. The complete subsequent 0bfd307 run supersedes it for calibration.
