#!/usr/bin/env python3
"""Read WeCruise FDR JSONL without executing log contents."""
import argparse
import csv
import json
from pathlib import Path
from collections import Counter
import math

def rows(path, stats):
    if not path.exists():
        return
    with path.open(encoding="utf-8", errors="replace") as f:
        for i, line in enumerate(f, 1):
            try:
                row = json.loads(line)
                if not isinstance(row, dict):
                    raise ValueError("not object")
                yield row
            except (ValueError, TypeError):
                stats["invalid_rows"] += 1
                print(f"Invalid record: {path.name}:{i}")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--csv", type=Path, help="Export compact timeline")
    args = parser.parse_args()
    root = args.directory
    meta = json.loads((root / "flight.json").read_text(encoding="utf-8"))
    print("Flight:", meta.get("flightId"), "header:", json.dumps(meta.get("header", {}).get("plan"), ensure_ascii=False))
    print("Commit:", meta.get("header", {}).get("commit"), "budget:", meta.get("budget"))
    stats = Counter()
    extrema = {}
    phases = Counter()
    previous = None
    fields = ["x","y","z","speed","vy","pitch","roll","heading","tilt","pressure","groundClearance","centerClearance","collective","gasVolume","regHz"]
    writer = None
    out = None
    try:
        if args.csv:
            out = args.csv.open("w", newline="", encoding="utf-8")
            writer = csv.DictWriter(out, fieldnames=["session","seq","t","utc","phase","message","arrivalBlocker","departBlocker"] + fields)
            writer.writeheader()
        for row in rows(root / "timeline.jsonl", stats):
            stats["timeline"] += 1
            data = row.get("data") or {}
            st = data.get("status") or {}
            if not isinstance(st, dict):
                continue
            phase = st.get("phase")
            phases[str(phase)] += 1
            if phase != previous:
                print("Phase:", row.get("utc"), row.get("session"), row.get("t"), phase, st.get("message"))
                previous = phase
            for key in fields:
                v = st.get(key)
                if isinstance(v, (int,float)) and not isinstance(v,bool) and math.isfinite(v):
                    lo, hi = extrema.get(key, (v,v))
                    extrema[key] = (min(lo,v), max(hi,v))
            if writer:
                writer.writerow({**{k:row.get(k) for k in ("session","seq","t","utc")},**{k:st.get(k) for k in ["phase","message","arrivalBlocker","departBlocker"]+fields}})
    finally:
        if out:
            out.close()
    for row in rows(root / "events.jsonl", stats):
        stats["events"] += 1
        data = row.get("data") or {}
        kind = row.get("kind")
        mission = data.get("mission") or {}
        print("Event:", row.get("utc"), row.get("t"), kind, data.get("reason") or mission.get("message") or data.get("reply") or "")
    for name in ("control","radar","systems","final"):
        for row in rows(root / (name+".jsonl"), stats):
            stats[name] += 1
            if name=="final":
                data=row.get("data") or {}
                print("Outcome:", data.get("reason"), "drops:", data.get("dropped"), "omitted:", data.get("omitted"))
    print("Samples:", dict(stats))
    print("Phase samples (not duration with adaptive sampling):", dict(phases))
    print("Observed extrema:", json.dumps(extrema, ensure_ascii=False))
    print("Recorder bytes:", sum(p.stat().st_size for p in root.glob("*.json*") if p.is_file()))

if __name__ == "__main__":
    main()
