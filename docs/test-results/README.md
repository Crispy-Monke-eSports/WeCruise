# LZ 01 Domination — actual flight test results

This directory separates **measured real Minecraft flight results** from software/CI tests and proposed calibration. The commit for a measurement is the Recorder segment's `gitCommit`, not the later commit that analyzes it.

| Flight / source | Recorded commit | Report |
|---|---|---|
| Earlier local trip and aborted test (conversation analysis, raw archive no longer mounted) | `a3d59f9065ac6c456de589a9c8562a014cb977b0` | [Historical results](historical.md) |
| Earlier four brake trials and return (conversation analysis, two versions) | `8e9916f4e03844d17c2b41d1ddbd7a589d3d560f`, `750c2f3f0f4e1bd48d80dd4b1e24dd8538d62196` | [Historical results](historical.md) |
| Flight 5-1796852024881-1, full Recorder ZIP supplied 2026-12-09 | `0bfd307da39fa0a35dc1d6d1c268b5600b9dd18a` | [Measured campaign](2026-12-09-0bfd307.md) |
| Current measurement campaign | Not yet measured in Minecraft | [Test program and export](../architecture/test-flight.md) |

Keep the full commit hash, flight ID, session ID, units, actual entry conditions, method, completion state and any fallback in each new report. Rebooted flights must be split by segment; do not attribute an entire mixed-version log to its newest hash. Earlier historical figures are transcribed from the earlier analysis and are not independently revalidated against raw logs in this change. No invented measurements for unrun trials.

## Latest measured campaign

[2026-12-09 — 163df9c5ab810e4d59fbf1ecb6bcee2c6db5623b](2026-12-09-163df9c.md): trials 4–17 complete, trial 18 interrupted by burner minimum readback, 19–23 not run. Actual flight ID `5-1796855186114-2`. All measurements in that report are from its single Recorder segment. The previous remaining list is superseded by the new [remaining experiments](remaining.md).

The operator subsequently requested repeating trials 9–15 because of low starting clearance. The [historical remaining schedule](remaining.md) documents those repeats and unfinished trials. It has been replaced for new flights by the [current measurement campaign](../architecture/test-flight.md); all old measurements stay available.

## Generate a comparison from Recorder exports

Keep the original archives outside Git. Pass a Recorder directory or ZIP for each recording:

```sh
python3 tools/flight_analysis/analyze.py old/latest.zip \
  --compare new/latest.zip --format markdown \
  --output docs/test-results/local-comparison.md
```

Omit `--format markdown` for JSON. Repeat `--compare` for additional recordings.
Before, the reports in this directory required manually extracting durations and checking
metadata. The comparison now extracts stage results and computes per-segment/per-phase
summaries automatically, without loading the complete JSONL streams into memory or
changing the recorder or controller.

- Duration is **Core monotonic time** within one session. Observed phase durations
  omit overlapping, regressed, or >1 s navigation intervals; segment elapsed spans
  are not combined into a wall-clock duration across reboot. Exact writer aliases
  are expanded by the existing reader. A repeated legacy result is attributed once,
  to its first observed session; a result with no observed entry is marked confounded.
- Test duration differences require the same test and variant, distinct flight/session
  evidence, a full commit and comparable observed entry (within 5 blocks altitude,
  0.03 pressure, 5% mass and 10° heading; within 0.3 b/s when entry speed is relevant).
  Road-blocked, interrupted or brake-fallback trials are not matched. Phase duration
  differences additionally require complete, single-segment flights with matching
  route endpoints within one block and no affected timing gaps. Recordings with
  dropped rows, timing regressions or unknown evidence remain useful for inspection
  but are not used for elapsed-time comparisons.
- Detailed JSON includes original test result snapshots, observed horizontal distance,
  peak and sample RMS tilt, relevant gas and motor readback, fixed-target altitude
  overshoot when supported, final pose/clearance, recovery, stress and Recorder drops.
  Motor command, target readback and network readback are distinct; network RPM is
  not measured propeller RPM. The report never substitutes zeros for missing samples.
- These are descriptive differences, not statistical independence or causal proof.
  Gusts, geometry, hidden controls or unrecorded conditions can still confound a
  pair; record conditions and review sample counts before using numbers to calibrate.
  Historical Markdown is not a raw archive. The 0bfd307 and 163df9c archive figures
  are not revalidated by any demonstration using synthetic test fixtures.

Synthetic scaling check (Linux cloud executor, Python process CPU time and maximum
RSS, one phase, same JSONL row shape): 10,000 rows / 2.2 MB processed in 0.25 CPU s
at 11.4 MiB RSS; 300,000 rows / 66.7 MB in 7.77 CPU s at the same 11.4 MiB RSS.
This checks sample scaling for the streaming path, not runtime performance on
Minecraft or the cost of decompressing the real historical archives.

When the Recorder includes Core `etaSeconds` plus `etaTime`, JSON also shows
per-phase sample count, bias, and median/P90 absolute-error **lower bounds**
(1 s bins; add 1 s for the upper bound). Scoring uses only fresh, distinct
predictions from the final arrival's session and plan revision. Older recordings,
unfinished flights, missing rows, and predictions made in a previous boot are not
scored against an assumed arrival time.
