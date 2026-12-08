"""Initial streaming flight report; no third-party dependencies."""
from __future__ import annotations
import argparse
import json
import math
from load_recording import Recording
from validate_recording import validate
from phase_metrics import phase_metrics


def analyze(rec: Recording) -> dict:
    validation = validate(rec)
    distance = 0.0
    previous = None
    samples = 0
    bounds = {}
    max_speed = max_tilt = None
    for row in rec.rows("pose", track_issues=False):
        data = row["data"]
        if not isinstance(data, dict):
            continue
        coords = [data.get(k) for k in ("x", "y", "z")]
        if not all(isinstance(x, (int, float)) and math.isfinite(x) for x in coords):
            continue
        samples += 1
        for k, x in zip(("x", "y", "z"), coords):
            lo, hi = bounds.get(k, (x, x))
            bounds[k] = (min(lo, x), max(hi, x))
        if (previous and previous[0] == row["sessionId"] and
                0 < row["time"] - previous[1] <= 0.6 and data.get("hasPoseInterval")):
            distance += math.dist(coords, previous[2])
        previous = (row["sessionId"], row["time"], coords)
        speed, tilt = data.get("speed"), data.get("tilt")
        if isinstance(speed, (int, float)):
            max_speed = speed if max_speed is None else max(max_speed, speed)
        if isinstance(tilt, (int, float)):
            max_tilt = tilt if max_tilt is None else max(max_tilt, tilt)
    phases = []
    last = None
    for row in rec.rows("navigation", track_issues=False):
        data = row["data"]
        mission = data.get("mission", {}) if isinstance(data, dict) else {}
        phase = mission.get("phase")
        if phase != last:
            phases.append({"sessionId": row["sessionId"], "time": row["time"], "phase": phase})
            last = phase
    events = [{"sessionId": row["sessionId"], "time": row["time"], **row["data"]}
              for row in rec.rows("events", track_issues=False) if isinstance(row["data"], dict)]
    return {"validation": validation, "poseSamples": samples, "positionBounds": bounds,
            "observedDistanceBlocks": distance, "maxHorizontalSpeedBlocksPerSecond": max_speed,
            "maxTiltDegrees": max_tilt, "phases": phases, "events": events,
            **phase_metrics(rec)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("--output")
    args = parser.parse_args()
    report = json.dumps(analyze(Recording(args.recording)), indent=2, allow_nan=False)
    if args.output:
        from pathlib import Path
        Path(args.output).write_text(report + "\n", encoding="utf-8")
    else:
        print(report)
