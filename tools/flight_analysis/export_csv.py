"""Export a copied JSONL v1 recording to versioned CSV tables, off-ship.

No mutation of the input, no on-Core storage/CPU cost. Column names are JSON
Pointers. Nonempty dictionaries are flattened; arrays and all scalar values
are JSON-encoded, so missing (blank), null, false, zero, and "" are distinct.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
from load_recording import Recording
from validate_recording import validate

IDENTITY = ("flightId", "sessionId", "sequence", "time", "utc", "stream")


def flatten(value, path=""):
    if isinstance(value, dict) and value:
        for key, child in value.items():
            escaped = key.replace("~", "~0").replace("/", "~1")
            yield from flatten(child, path + "/" + escaped)
    else:
        yield path, value


def export(rec: Recording, destination: str | Path) -> dict:
    destination = Path(destination)
    if destination.exists():
        raise FileExistsError("Choose a new export directory")
    # Refuse writing inside a live/copied source directory.
    if not rec.archive and rec.path.resolve() in destination.resolve().parents:
        raise ValueError("Export directory must be outside the recording")
    destination.mkdir(parents=True)
    validation = validate(rec)
    result = {"exportFormatVersion": 1, "sourceFormatVersion": 1,
              "flightId": rec.flight_id, "validation": validation,
              "sourceComplete": bool(rec.manifest.get("completed")),
              "incomplete": True, "streams": {}, "cellEncoding": "JSON; blank means absent"}
    # A failed export is recognizably incomplete. Do not copy a live manifest
    # as a claim that the derived CSV files have been verified.
    def save():
        (destination / "export_manifest.json").write_text(
            json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    save()
    for name in ("flight_plan.json", "configuration.json", "hardware.json", "schema.json", "summary.json"):
        if rec.exists(name):
            with rec.open(name) as source, (destination / name).open("wb") as target:
                target.write(source.read())
    (destination / "source_manifest.json").write_text(
        json.dumps(rec.manifest, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    for stream in rec.streams:
        if stream == "events":
            count = 0
            with (destination / "events.jsonl").open("w", encoding="utf-8") as f:
                for row in rec.rows(stream, track_issues=False):
                    f.write(json.dumps(row, ensure_ascii=False, allow_nan=False, separators=(",", ":")) + "\n")
                    count += 1
            result["streams"][stream] = {"rows": count, "file": "events.jsonl"}
            continue
        keys = set()
        for row in rec.rows(stream, track_issues=False):
            keys.update(key for key, _ in flatten(row["data"], "/data"))
        columns = list(IDENTITY) + sorted(keys)
        name = f"{stream}.csv"
        count = 0
        with (destination / name).open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=columns)
            writer.writeheader()
            for row in rec.rows(stream, track_issues=False):
                values = {k: row[k] for k in IDENTITY if k in row}
                values.update(flatten(row["data"], "/data"))
                writer.writerow({k: json.dumps(v, ensure_ascii=False, allow_nan=False,
                                                separators=(",", ":")) for k, v in values.items()})
                count += 1
        result["streams"][stream] = {"rows": count, "file": name, "columns": columns}
    result["incomplete"] = (not result["sourceComplete"] or not validation["valid"]
        or bool(validation["observableSequenceGaps"]) or bool(any(validation["declaredDrops"].values())) or any(
        item["rows"] != validation["counts"].get(stream, 0) for stream, item in result["streams"].items()))
    result["exportFinished"] = True
    save()
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", help="Copied latest directory or ZIP")
    parser.add_argument("destination", help="New output directory")
    args = parser.parse_args()
    print(json.dumps(export(Recording(args.recording), args.destination), indent=2))
