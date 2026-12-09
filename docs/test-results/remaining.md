# Remaining experiments

Baseline evidence: commit `0bfd307da39fa0a35dc1d6d1c268b5600b9dd18a`, flight `5-1796852024881-1`. No additional measurements yet.

New test order performs an ordinary transit to base if needed and a positioning climb, then starts **trial 4/23**. Do not rerun the measured 4 acceleration/braking comparisons, 2 navigation comparisons, UP/DOWN, or FULL_FORWARD/FULL_BRAKE/YAW_PORT. These remain documented, not fabricated as results of the next recording.

| Trial | Name | State |
|---:|---|---|
| 4 | YAW_STARBOARD | pending |
| 5 | SIDE_PORT | pending — T1 alone at +256 RPM for 30 s; M1/M2 zero |
| 6 | SIDE_STARBOARD | pending — T1 alone at -256 RPM for 30 s; M1/M2 zero |
| 7 | PITCH_UP | pending |
| 8 | PITCH_DOWN | pending |
| 9 | ROLL_PORT | pending |
| 10 | ROLL_STARBOARD | pending |
| 11 | BANKED_PORT | pending |
| 12 | BANKED_STARBOARD | pending |
| 13 | FORWARD_BANK_PORT | pending |
| 14 | FORWARD_BANK_STARBOARD | pending |
| 15 | FULL_LIFT | pending |
| 16 | POWER_CUT_SHORT | pending |
| 17 | POWER_CUT_LONG | pending |
| 18 | GAS_DRAIN | pending |
| 19 | OVERDRIVE_BANK_PORT | pending |
| 20 | OVERDRIVE_BANK_STARBOARD | pending |
| 21 | OVERDRIVE_PITCH_UP | pending |
| 22 | OVERDRIVE_PITCH_DOWN | pending |
| 23 | TOTAL_LOSS | pending |

Technical boundaries remain (manual HOLD, actual command availability, Recorder capacity). Destructive stages have no nominal pose/clearance/tilt gate. If a trial crashes the ship, record what actually happened; don't count later trials as completed. After new passenger calibration, a future explicitly selected validation trip should check the improved turn, service braking and side-thrust settings; this is not part of the remaining destructive campaign.

The two T1-only experiments preserve normal vertical stabilization and hold existing gas targets. Record actual T1 RPM, body-frame lateral and longitudinal velocity, integrated signed heading change, yaw rate, tilt, displacement and altitude. No differential main thrust masks T1's natural yaw response. Results are still pending and must be attributed to the actual recorded commit.
