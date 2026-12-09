# Remaining experiments

Baseline: [0bfd307](2026-12-09-0bfd307.md) and [163df9c](2026-12-09-163df9c.md). Trials 1–17 completed their command windows; some low-altitude results are environmentally confounded, but are not scheduled for repetition. Trial 18 interrupted. New campaign climbs to Y185 and starts with trial 19. The stable historic trial numbers are retained even though drain is moved after the overdrive trials.

| Order | Trial | Status |
|---:|---|---|
| 1 | 19 OVERDRIVE_BANK_PORT | pending |
| 2 | 20 OVERDRIVE_BANK_STARBOARD | pending |
| 3 | 21 OVERDRIVE_PITCH_UP | pending |
| 4 | 22 OVERDRIVE_PITCH_DOWN | pending |
| 5 | 18 GAS_DRAIN | retry, hardware minimum 5 per burner |
| 6 | 23 TOTAL_LOSS | pending |

Best-effort recovery toward Y185 for up to 90 seconds after major altitude loss; not a hard altitude gate. No new passenger calibration from the extreme transient peaks. Record commit hash and actual initial conditions for every trial. A later compensated T1 passenger validation run is distinct from repeating isolated T1 trials.
