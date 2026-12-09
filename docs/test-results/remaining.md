# Remaining experiments and low-altitude repeats

Baseline evidence: [0bfd307](2026-12-09-0bfd307.md) and [163df9c](2026-12-09-163df9c.md). Per operator request, repeat trials 9–15: their start lower radar clearance was below 45 blocks (2.84–37.46 blocks), and their results may be influenced by proximity to water or terrain. Earlier results are preserved, not deleted or reattributed. Trials 1–8 and 16–17 remain completed; trial 18 was interrupted. New campaign climbs to Y185 and starts with trial 9.

| Order | Trial | Status |
|---:|---|---|
| 1 | 9 ROLL_PORT | repeat; previous start Y127.13 |
| 2 | 10 ROLL_STARBOARD | repeat; previous start Y94.88 |
| 3 | 11 BANKED_PORT | repeat; previous start Y82.16 |
| 4 | 12 BANKED_STARBOARD | repeat; previous start Y84.78 |
| 5 | 13 FORWARD_BANK_PORT | repeat; previous start Y83.92 |
| 6 | 14 FORWARD_BANK_STARBOARD | repeat; previous start Y79.53 |
| 7 | 15 FULL_LIFT | repeat; previous start Y81.97 |
| 8 | 19 OVERDRIVE_BANK_PORT | pending |
| 9 | 20 OVERDRIVE_BANK_STARBOARD | pending |
| 10 | 21 OVERDRIVE_PITCH_UP | pending |
| 11 | 22 OVERDRIVE_PITCH_DOWN | pending |
| 12 | 18 GAS_DRAIN | retry, hardware minimum 5 per burner |
| 13 | 23 TOTAL_LOSS | pending |

Best-effort recovery toward Y185 for up to 180 seconds after altitude loss, rather than 90. No hard altitude gate: if recovery fails, the experiment still proceeds, and actual start height and clearance must be evaluated when classifying its results. Do not treat another low-altitude run as evidence of free-air behavior. Record actual commit hash and initial conditions for all trials. Existing checkpoints preserve the earlier campaign selection. Normal passenger limits unchanged.
