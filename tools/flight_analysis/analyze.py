"""Initial streaming flight report; no third-party dependencies."""
from __future__ import annotations
import argparse
import json
import math
from load_recording import Recording
from validate_recording import validate
from phase_metrics import phase_metrics, mapping, number


def analyze(rec: Recording) -> dict:
    validation = validate(rec)
    distance = 0.0
    pose_intervals = 0
    pose_seconds = 0.0
    previous = None
    samples = 0
    bounds = {}
    max_speed = max_tilt = None
    for row in rec.rows("pose", track_issues=False) if "pose" in rec.streams else ():
        data = row["data"]
        if not isinstance(data, dict) or data.get("poseValid") is False:
            previous = None
            continue
        coords = [data.get(k) for k in ("x", "y", "z")]
        if not all(number(x) for x in coords):
            previous = None
            continue
        samples += 1
        for k, x in zip(("x", "y", "z"), coords):
            lo, hi = bounds.get(k, (x, x))
            bounds[k] = (min(lo, x), max(hi, x))
        if (previous and previous[0] == row["sessionId"] and
                0 < row["time"] - previous[1] <= 0.6 and data.get("hasPoseInterval")
                and not data.get("discontinuity")):
            distance += math.dist(coords, previous[2])
            pose_intervals += 1
            pose_seconds += row["time"] - previous[1]
        previous = (row["sessionId"], row["time"], coords)
        speed, tilt = data.get("speed"), data.get("tilt")
        if number(speed):
            max_speed = speed if max_speed is None else max(max_speed, speed)
        if number(tilt):
            max_tilt = tilt if max_tilt is None else max(max_tilt, tilt)
    phases = []
    last = None
    for row in rec.rows("navigation", track_issues=False) if "navigation" in rec.streams else ():
        phase = mapping(mapping(row["data"]).get("mission")).get("phase")
        key = (row["sessionId"], phase)
        if key != last:
            phases.append({"sessionId": row["sessionId"], "time": row["time"], "phase": phase})
            last = key
    events = [{"sessionId": row["sessionId"], "time": row["time"], **row["data"]}
              for row in (rec.rows("events", track_issues=False) if "events" in rec.streams else ()) if isinstance(row["data"], dict)]
    limitations = []
    if not validation["complete"]:
        limitations.append("recording_not_completed")
    if not validation["valid"]:
        limitations.append("recording_validation_failed")
    if not pose_intervals:
        limitations.append("no_observed_pose_intervals")
    if not validation["counts"].get("control"):
        limitations.append("no_control_samples")
    if not validation["counts"].get("navigation"):
        limitations.append("no_navigation_samples")
    return {"validation": validation, "poseSamples": samples, "positionBounds": bounds,
            "coverage": {"poseIntervals": pose_intervals, "observedPoseSeconds": pose_seconds,
                         "limitations": limitations},
            "observedDistanceBlocks": distance if pose_intervals else None,
            "maxHorizontalSpeedBlocksPerSecond": max_speed,
            "maxTiltDegrees": max_tilt, "phases": phases, "events": events,
            **phase_metrics(rec)}


if __name__ == "__main__":
    from pathlib import Path
    from compare_recordings import compare, markdown

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    parser.add_argument("--compare", action="append", default=[], metavar="RECORDING",
                        help="additional Recorder ZIP/directory (repeatable)")
    parser.add_argument("--format", choices=("json", "markdown"), default="json")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.format == "markdown" and not args.compare:
        parser.error("--format markdown requires at least one --compare recording")
    if args.compare:
        data = compare(Recording(path) for path in [args.recording, *args.compare])
    else:
        data = analyze(Recording(args.recording))
    report = markdown(data) if args.format == "markdown" else json.dumps(
        data, indent=2, allow_nan=False) + "\n"
    if args.output:
        args.output.write_text(report, encoding="utf-8")
    else:
        print(report, end="")
