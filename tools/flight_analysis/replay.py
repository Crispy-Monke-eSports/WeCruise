"""Prepare ordered recorded input for offline Lua replay, not closed-loop simulation."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
from load_recording import Recording
from validate_recording import validate

# Events carry accepted/rejected operator commands, restart and phase metadata.
# Safety/control/motors are reference outputs, not future synthetic inputs.
INPUTS = {"pose", "radar", "physics", "motor_health", "balloons", "burners", "bearings", "events"}
REFERENCE = {"navigation", "safety", "control", "motors", "arrival", "timing"}


def prepare(rec, output):
    output = Path(output)
    if output.exists():
        raise FileExistsError("Choose a new replay file")
    validation = validate(rec)
    with output.open("x", encoding="utf-8") as f:
        def write(row):
            f.write(json.dumps(row, separators=(",", ":"), ensure_ascii=False, allow_nan=False) + "\n")
        write({"kind": "header", "replayFormatVersion": 1, "flightId": rec.flight_id,
               "segments": rec.manifest.get("segments"), "validation": validation,
               "configuration": rec.read_metadata("configuration.json") if rec.exists("configuration.json") else None,
               "hardware": rec.read_metadata("hardware.json") if rec.exists("hardware.json") else None,
               "sessionMetadata": [{**s, "values": {k: rec.read_metadata(n) for k, n in s["files"].items()}}
                                   for s in rec.segment_metadata()],
               "qualification": "Recorded observations and reference outputs; no physical simulation or reconstructed missing samples"})
        count = 0
        for row in rec.timeline():
            write({"kind": "input" if row["stream"] in INPUTS else "reference" if row["stream"] in REFERENCE else "other", "row": row})
            count += 1
        write({"kind": "end", "rows": count, "sourceComplete": bool(rec.manifest.get("completed")), "validated": validation["valid"]})
    return count


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("output")
    args = parser.parse_args()
    print(f"Prepared {prepare(Recording(args.recording), args.output)} recorded rows; no simulated flight")
