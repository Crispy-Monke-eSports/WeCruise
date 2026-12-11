"""Run current Lua geometry and motor controller against recorded observations.

This is open-loop recorded-goal replay, not closed-loop flight simulation.
It does not drive peripherals, execute recorded commands, restore old
integrators, or turn a changed RPM into a predicted new trajectory.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile

from load_recording import Recording
from validate_recording import validate

ROOT = Path(__file__).resolve().parents[2]
STREAMS = ("pose", "radar", "physics", "control", "navigation", "motor_health", "safety", "balloons")
MAX_FRAME = 8 * 1024 * 1024


def encode(value, depth=0):
    """Data-only length-prefixed wire format, never Lua source/eval."""
    if depth > 64:
        raise ValueError("Replay value too deeply nested")
    if value is None:
        return b"n"
    if isinstance(value, bool):
        return b"t" if value else b"f"
    if type(value) in (float, int):
        if not math.isfinite(value):
            raise ValueError("Non-finite replay number")
        return b"d" + struct.pack(">d", value)
    if isinstance(value, str):
        raw = value.encode("utf-8")
        return b"s" + struct.pack(">I", len(raw)) + raw
    if isinstance(value, list):
        return b"a" + struct.pack(">I", len(value)) + b"".join(encode(v, depth+1) for v in value)
    if isinstance(value, dict):
        return b"o" + struct.pack(">I", len(value)) + b"".join(
            encode(k, depth+1) + encode(v, depth+1) for k, v in value.items())
    raise ValueError("Unsupported replay value")


def frames(rec):
    for row in rec.timeline([s for s in STREAMS if s in rec.streams]):
        data = row["data"]
        if not isinstance(data, dict):
            continue
        stream = row["stream"]
        # The physics stream can contain a redundant full previous pose/radar.
        # Only the actual physics observation and recorded brake state enter.
        if stream == "physics":
            brake = data.get("brake") or {}
            data = {"physics": data.get("physics"), "brakeFactor": brake.get("brakeFactor"),
                    "brakeUnavailable": brake.get("brakeUnavailable")}
        elif stream == "radar":
            snap = data.get("snapshot") or {}
            rows = {k: {f: v[f] for f in ("raw", "kind", "range", "started", "finished",
                        "contactStarted", "contactFinished", "rangeStarted", "rangeFinished") if f in v}
                    for k, v in (snap.get("readings") or {}).items() if isinstance(v, dict)}
            data = {k: data[k] for k in ("poseRevision", "poseTime", "generation",
                    "measurementStarted", "measurementFinished", "discarded", "discardReason") if k in data}
            data["rows"] = rows
            data["radarRevision"] = snap.get("radarRevision")
            data["referenceClearance"] = snap.get("clearance")
            data["referenceKind"] = snap.get("kind")
            data["downSource"] = snap.get("downSource")
            data["localMemory"] = snap.get("localMemory")
        elif stream == "navigation":
            mission = data.get("mission") or {}
            context = data.get("replay")
            if isinstance(context, dict) and context.get("version") == 1 and "after" not in context:
                context = {**context, "after": mission}
            data = {"phase": mission.get("phase"), "target": mission.get("dest"),
                    "heading": mission.get("arrivalHeading"), "flightId": mission.get("flightId"),
                    "planRevision": mission.get("planRevision"), "generation": data.get("generation"),
                    "referenceAssessment": (mission.get("arrivalAssessment") or {}).get("assessmentStatus"),
                    "replay": context}
        elif stream == "safety":
            data = {"replay": data.get("replay"), "decision": data.get("decision")}
        elif stream == "balloons":
            data = {"replay": data.get("replay"), "plan": data.get("plan")}
        payload = encode({"stream": stream, "sessionId": row["sessionId"],
                          "sequence": row["sequence"], "time": row["time"], "data": data})
        if len(payload) > MAX_FRAME:
            raise ValueError(f"Oversize replay frame at {stream}:{row['sequence']}")
        yield struct.pack(">I", len(payload)) + payload


def run(rec, destination, executable=None):
    destination = Path(destination)
    if destination.exists():
        raise FileExistsError("Choose a new report file")
    executable = executable or shutil.which("lua5.3") or shutil.which("lua5.4") or shutil.which("lua")
    if not executable:
        raise RuntimeError("Lua 5.3 or 5.4 is required")
    validation = validate(rec)
    with tempfile.TemporaryFile() as output:
        with subprocess.Popen([executable, str(ROOT / "tools/flight_analysis/replay_runner.lua")],
                              cwd=ROOT, stdin=subprocess.PIPE, stdout=output) as proc:
            try:
                for frame in frames(rec):
                    proc.stdin.write(frame)
                proc.stdin.close()
                if proc.wait() != 0:
                    raise RuntimeError("Lua replay failed")
            except BaseException:
                proc.kill()
                proc.wait()
                raise
        output.seek(0)
        results = json.load(output)
    report = {"replayVersion": 1, "flightId": rec.flight_id,
              "sourceSegments": rec.manifest.get("segments", []),
              "sourceSessionMetadata": list(rec.segment_metadata()),
              "sourceValidation": validation, "sourceCompleted": bool(rec.manifest.get("completed")),
              "qualification": "Open-loop current-code replay: recorded-goal motor controller, independently anchored navigation and safety evaluations where v1 context exists. No closed-loop flight prediction or replay of live actuator writes.",
              **results}
    try:
        report["evaluatedCommit"] = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, stderr=subprocess.DEVNULL).strip()
        report["workingTreeDirty"] = bool(subprocess.check_output(
            ["git", "status", "--porcelain", "--untracked-files=no"], cwd=ROOT, text=True))
    except (OSError, subprocess.CalledProcessError):
        report["evaluatedCommit"] = None
    with destination.open("x", encoding="utf-8") as f:
        json.dump(report, f, indent=2, allow_nan=False)
        f.write("\n")
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("output")
    parser.add_argument("--lua", help="Path to Lua 5.3/5.4")
    args = parser.parse_args()
    report = run(Recording(args.recording), args.output, args.lua)
    print(json.dumps(report["counts"], indent=2))
