"""Fit raw bearing thrust/rotation ratios without granting flight authority.

Train on the first recorded session, hold out the remaining sessions. This is
a session split, not independent flight validation. No settings are written.
"""
import argparse
import json
import math
from pathlib import Path
from statistics import median

from load_recording import Recording

SURVEY = Path(__file__).resolve().parents[2] / "docs/hardware/lz01-domination/2026-12-10/survey.json"


def fit(rows, rotors, minimum_rotation=3.0):
    sessions = {}
    seen = set()
    for row in rows:
        session = row["sessionId"]
        key = (session, row["sequence"])
        if key in seen:
            continue
        seen.add(key)
        samples = sessions.setdefault(session, {})
        data = row.get("data", {})
        bearings = data.get("rows", {})
        if not isinstance(bearings, dict):
            continue
        for suffix, rotor in rotors.items():
            bearing = bearings.get("ship_propeller_bearing_" + suffix)
            if not isinstance(bearing, dict):
                continue
            rotation, thrust = bearing.get("rotation"), bearing.get("thrust")
            if not all(type(v) in (float, int) and math.isfinite(v) for v in (rotation, thrust)):
                continue
            if abs(rotation) <= minimum_rotation:
                continue
            axis = rotor["axis"]
            kind = {1: "side", 2: "lift", 3: "main"}[axis]
            for label in (kind, suffix + (":positive" if rotation > 0 else ":negative")):
                samples.setdefault(label, []).append(abs(thrust / rotation))
    if not sessions:
        raise ValueError("No bearing sessions")
    train, *holdout = sessions
    result = {}
    labels = sorted({label for samples in sessions.values() for label in samples})
    for label in labels:
        a = sessions[train].get(label, [])
        b = [v for session in holdout for v in sessions[session].get(label, [])]
        coefficient = median(a) if a else None
        result[label] = {
            "train_samples": len(a), "holdout_samples": len(b),
            "coefficient": coefficient,
            "train_range": [min(a), max(a)] if a else None,
            "holdout_range": [min(b), max(b)] if b else None,
            "holdout_median_absolute_error": median([abs(v - coefficient) for v in b])
                if b and coefficient is not None else None,
            "holdout_max_absolute_error": max(abs(v - coefficient) for v in b)
                if b and coefficient is not None else None,
        }
    return {"model_version": 1, "units": "raw API thrust per degree/tick",
            "minimum_abs_rotation_exclusive": minimum_rotation,
            "train_session": train, "holdout_sessions": holdout,
            "warning": "Session split only; correlated rotor rows, no independent flight validation or acceleration fit.",
            "fits": result}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", type=Path)
    parser.add_argument("--survey", type=Path, default=SURVEY)
    args = parser.parse_args()
    survey = json.loads(args.survey.read_text(encoding="utf-8"))
    recording = Recording(args.recording)
    report = fit(recording.rows("bearings"), survey["rotors"])
    print(json.dumps(report, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
