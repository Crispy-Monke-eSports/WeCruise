"""Validate stream identity, sequence order, counts, and observable gaps."""
from __future__ import annotations
import argparse
import heapq
import json
from load_recording import Recording


def validate(rec: Recording) -> dict:
    rec.bad_rows = 0
    rec.issues = []
    segments = rec.manifest.get("segments", [])
    order = {s["sessionId"]: i for i, s in enumerate(segments)}
    counts = {}

    def ordered(stream):
        previous = (-1, 0)
        counts[stream] = 0
        for row in rec.rows(stream):
            counts[stream] += 1
            if row["sessionId"] not in order:
                rec.issue(f"{stream}: unknown session {row['sessionId']}")
                continue
            key = (order[row["sessionId"]], row["sequence"])
            if key <= previous:
                rec.issue(f"{stream}: non-increasing sequence {key}")
                continue
            previous = key
            yield key

    previous = (-1, 0)
    missing = duplicates = 0
    for segment, seq in heapq.merge(*(ordered(s) for s in rec.streams)):
        if segment != previous[0]:
            missing += seq - 1
        elif seq == previous[1]:
            duplicates += 1
        else:
            missing += seq - previous[1] - 1
        previous = (segment, seq)
    expected = rec.manifest.get("written", {})
    if not isinstance(expected, dict):
        expected = {}
    mismatches = {s: {"manifest": expected.get(s, 0), "observed": n}
                  for s, n in counts.items() if expected.get(s, 0) != n}
    metadata = list(rec.segment_metadata())
    metadata_errors = [s for s in metadata if s["declared"] and (s["missing"] or s["invalid"])]
    return {"flightId": rec.flight_id, "status": rec.manifest.get("status"),
            "complete": rec.manifest.get("completed", False),
            "counts": counts, "countMismatches": mismatches,
            "observableSequenceGaps": missing, "duplicateSequences": duplicates,
            "declaredDrops": rec.manifest.get("dropped", {}),
            "evictedDetails": rec.manifest.get("evicted", {}),
            "evictedBytes": rec.manifest.get("evictedBytes", 0),
            "invalidRows": rec.bad_rows, "issues": list(rec.issues),
            "manifestSource": rec.manifest_name,
            "segmentMetadata": metadata, "metadataErrors": metadata_errors,
            "valid": not (rec.bad_rows or duplicates or mismatches or metadata_errors)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording")
    args = parser.parse_args()
    result = validate(Recording(args.recording))
    print(json.dumps(result, indent=2))
    raise SystemExit(0 if result["valid"] else 1)
