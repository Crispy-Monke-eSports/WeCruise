# LZ 01 Domination — actual flight test results

This directory separates **measured real Minecraft flight results** from software/CI tests and proposed calibration. The commit for a measurement is the Recorder segment's `gitCommit`, not the later commit that analyzes it.

| Flight / source | Recorded commit | Report |
|---|---|---|
| Earlier local trip and aborted test (conversation analysis, raw archive no longer mounted) | `a3d59f9065ac6c456de589a9c8562a014cb977b0` | [Historical results](historical.md) |
| Earlier four brake trials and return (conversation analysis, two versions) | `8e9916f4e03844d17c2b41d1ddbd7a589d3d560f`, `750c2f3f0f4e1bd48d80dd4b1e24dd8538d62196` | [Historical results](historical.md) |
| Flight 5-1796852024881-1, full Recorder ZIP supplied 2026-12-09 | `0bfd307da39fa0a35dc1d6d1c268b5600b9dd18a` | [Measured campaign](2026-12-09-0bfd307.md) |
| Next campaign | Not yet run | [Remaining experiments](remaining.md) |

Keep the full commit hash, flight ID, session ID, units, actual entry conditions, method, completion state and any fallback in each new report. Rebooted flights must be split by segment; do not attribute an entire mixed-version log to its newest hash. Earlier historical figures are transcribed from the earlier analysis and are not independently revalidated against raw logs in this change. No invented measurements for unrun trials.

## Latest measured campaign

[2026-12-09 — 163df9c5ab810e4d59fbf1ecb6bcee2c6db5623b](2026-12-09-163df9c.md): trials 4–17 complete, trial 18 interrupted by burner minimum readback, 19–23 not run. Actual flight ID `5-1796855186114-2`. All measurements in that report are from its single Recorder segment. The previous remaining list is superseded by the new [remaining experiments](remaining.md).

The operator subsequently requested repeating trials 9–15 because of low starting clearance. The [remaining schedule](remaining.md) includes those repeats and unfinished trials, while preserving all historical measurements.
