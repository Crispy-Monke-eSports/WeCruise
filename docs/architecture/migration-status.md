# WeCruise 2.0 migration status

Baseline: [062fb1d](https://github.com/Crispy-Monke-eSports/WeCruise/tree/062fb1d74afa57ee9b5ea021a0dcf430e25e12bc), v1.6.1. Development on main; no physical tests have been performed here.

## Stage 0 inventory

- Core alone writes motor/burner targets. Seven RSC IDs: M1=6, M2=3, T1=5, S1=10, S2=2, S3=7, S4=4, prefix ship_Create_RotationSpeedController_. See core/domination_config.lua for the unchanged calibration.
- 42 mapped burners in core/domination_balloons.lua: FORE/AFT 12 each (5147 m3 per chamber), MID_A/MID_B 9 each (1603 m3 per chamber). Total 13500 m3. Bearing group mapping, rotor envelope and trim ratios remain provisional.
- 19 radars in core/domination_radar.lua: down 0–5, aft 0, fore 0–3, port/starboard 0–2, up 0–1. Layout is relative to down_0 (20481039,101,20485128), bow +Z. Hull 57x41x102. Physical survey still required.
- Existing phases: STANDBY, WAIT_CLEARANCE, DEPART, REALIGN, CRUISE, ALT_HOLD, ALIGN, DESCEND, ARRIVED, HOLD, FAULT; sensor recovery is an overlay. Current full restart can resume an authorized route after fresh radar/pose; later migration must change that policy. Audio history attached to mission; old checkpoint stored independently (blackbox.txt, boot maps to /data).
- Boot downloads flat role-specific Lua files pinned to a main commit, including new recorder automatically. Permanent data under /data is outside program versions.
- Existing tests: tests/{audio_switch,avoidance,blackbox,boot_update,expedition,fixed_radar,flight,integration,real_world_survey,sea_floor,v140,v150,v151,v152,v153_display,zones}.lua. From repository root run `lua tests/<name>.lua` (see each script for fixture requirements). Historical TEST_RESULTS.txt is not current test evidence.

## Stage 1 initial implementation

Recorder is integrated into the existing loops, with no additional hardware calls and no changes to PID values. JSONL per stream is a temporary versioned schema rather than the final CSV schema; records carry flight/session ID, local sequence/time, UTC, and detached data. It records existing diagnostics, not invented measurements. New accepted clearance requests a fresh recording, not flight planning. Same checkpoint flight can append a new segment. Post-flight window: 10 seconds. Queue limits: 512 ordinary and 64 critical records, at most 256 rows per writer pass, one-second interval; 256 KiB storage reserve is provisional. No overwrite of earlier samples within the current flight. Recorder storage failures do not inhibit the flight.

Remaining: verify actual throughput and CraftOS storage semantics; add complete PID components, per-write verification, exact acquisition times and complete event/revision coverage; improve transactional recovery and explicit gap accounting, final CSV/schema, deeper analysis tooling, robust migration of older checkpoints and full restart policy. No runtime or flight validation has yet been performed. Stages 2–9 are not complete.
