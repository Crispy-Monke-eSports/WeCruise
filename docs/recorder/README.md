# Initial Flight Recorder (migration stage 1)

Core writes /data/flight_recorder/latest independently from its checkpoint. On a new accepted departure clearance the previous recording is replaced; planning alone does not erase it. No hardware sampling is added. A Core restart with a matching checkpoint appends a session segment.

The initial schema uses one JSONL file per stream, rather than the final planned CSV format. Each record has flightId, sessionId, stream, sequence, time (local seconds), utc (Unix milliseconds, when available) and data (detached snapshot). Sequences are global within a session, not per stream. Unknown/unavailable fields are omitted. Raw radar NO RETURN is distinct from UNKNOWN. Motor commanded targets are not measured propeller RPM. The hardware and configuration metadata contain the existing provisional mapping, not a fresh survey.

On the server copy the entire latest directory from the Core computer's persistent computer storage (including manifest, configuration, hardware and all JSONL files). For a stable copy stop recording first; a copy while active is partial and manifest counts may lag. Do not copy an incomplete staging directory as a completed flight. Do not delete the checkpoint to export recorder files.

Run locally with Python 3.10+:

```sh
python tools/flight_analysis/validate_recording.py /path/to/latest
python tools/flight_analysis/analyze.py /path/to/latest --output report.json
```

Validation reports invalid/truncated rows, mismatched counts, duplicate sequence numbers, gaps visible between retained rows, and declared drops. It cannot infer unrecorded final samples after abrupt interruption. The report summarizes observed route bounds/distance (not interpolated through gaps), speed, tilt, phase transitions and events. More advanced PID/arrival/replay analysis and CSV schema are pending.

Storage reserve: initially 256 KiB; queue: 512 normal + 64 critical; batch: 256 rows, nominal 1-second writer interval. These are configurable in config/operations.lua and generated into the Core effective configuration. Real server capacity and throughput are not verified. Recorder FAILED/DEGRADED must not be interpreted as a flight fault. Existing bootloaders download the new flat module automatically; gitCommit is only available when the updated local bootloader passes its program commit into the environment.

Actuator records now distinguish cycle proposals, individual attempted writes, superseded generations and propulsion correction events. Burner feedback includes acquisition and write timestamps; an in-flight superseded burner write is logged and re-read on the next gas cycle rather than blindly rolled back.

### Real-flight capacity and build identification

The 2026-12-08 sample stopped at approximately 45.7 MB after 284.5 seconds (about 161 kB/s) because the recorder's reserve check fired. It did not capture completed landing. The operator reports that the storage allowance had already been increased substantially; the actual API-reported free space and capacity were absent from the old manifest, so the cause is not established. The 256 KiB safety reserve is not a recording size limit. Sampling rates and reserve are unchanged. Manifest and recorder telemetry now include initial, last and failed storage observations: exact path, stage, API-reported free bytes, capacity, drive, required bytes and timestamp. Optional APIs are best-effort; unavailable fields remain absent. On the Core Lua prompt, compare print(fs.getDrive('/data/flight_recorder/latest'), fs.getCapacity('/data/flight_recorder/latest'), fs.getFreeSpace('/data/flight_recorder/latest')) with the configured quota. A new accepted departure may reclaim the old latest directory before staging if free space is below the reserve plus startup headroom; same-flight resume will never reclaim it. Manifest and each session segment include buildId; gitCommit additionally requires the updated bootloader. Radar rows omit duplicated static mounts/directions/local rays when reconstructible from hardware.json (radarDirections and radarRayOffset), and duplicate hits already present in snapshot.hits. Raw distances, kind, range, acquisition stamps, world rays, hit points and clearances are retained. Earlier JSONL recordings remain readable.

A failed reserve check after setup now pauses writes and retries on the next writer cycle. The unwritten part of an encoded batch and bounded producer queues are retained; successfully appended streams are not repeated. The manifest/telemetry report `storagePaused`, `storage.pauseCount`, `pausedAt` and `resumedAt`. Sampling continues; a prolonged pause can overflow the bounded queues, with drops reported normally. Actual write or close errors remain fatal because a partially committed write cannot safely be retried. The 256 KiB reserve remains enforced.

### Core restart and commit provenance

Each segment identifies the full 40-character Git commit selected by the local bootloader. When Core starts a new session and restores a recorded flight, events.jsonl begins that session with core.restart: previousGitCommit, newGitCommit, previousSessionId (when available), newSessionId, bootUtc, computerId, previousRecordingFound and commitChanged (only when both hashes are known). The same metadata is preserved under segments[].restart in manifest.json; previous segment hashes remain intact. A restart into the same commit still generates an event. Missing/unverified hashes are explicitly unknown, never substituted with current GitHub main. A new accepted flight records the running commit and Core boot time in its departure event and first segment, without creating an artificial restart or modifying the previous completed flight. No additional network lookup or flight authorization change is involved. Bootloader support for wecruise_program_commit is required for known current hashes.
