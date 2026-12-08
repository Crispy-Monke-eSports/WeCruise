"""Streaming reader for the initial WeCruise recorder schema (JSONL v1)."""
from __future__ import annotations

import json
from pathlib import Path
from typing import Iterator


class Recording:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        manifest = self.path / "manifest.json"
        if not manifest.exists():
            manifest = self.path / "manifest.json.bak"
        self.manifest = json.loads(manifest.read_text(encoding="utf-8"))
        if self.manifest.get("formatVersion") != 1 or self.manifest.get("format") != "jsonl":
            raise ValueError("Unsupported recording format")
        self.flight_id = self.manifest["flightId"]
        self.streams = self.manifest["streams"]
        self.issues: list[str] = []
        self.bad_rows = 0

    def issue(self, message: str):
        self.bad_rows += 1
        if len(self.issues) < 100:
            self.issues.append(message)

    def rows(self, stream: str) -> Iterator[dict]:
        if stream not in self.streams or not stream.replace("_", "").isalnum():
            raise ValueError(f"Unknown stream: {stream}")
        path = self.path / f"{stream}.jsonl"
        if not path.exists():
            return
        with path.open("rb") as f:
            for index, line in enumerate(f, 1):
                if not line.strip():
                    continue
                try:
                    row = json.loads(line)
                    if not isinstance(row, dict):
                        raise ValueError("not an object")
                    if row.get("flightId") != self.flight_id or row.get("stream") != stream:
                        raise ValueError("flight or stream mismatch")
                    if not isinstance(row.get("sessionId"), str) or type(row.get("sequence")) is not int or row["sequence"] < 1:
                        raise ValueError("invalid session or sequence")
                    if not isinstance(row.get("time"), (float, int)) or not isinstance(row.get("data"), (dict, list)):
                        raise ValueError("missing timestamp or data")
                except (ValueError, UnicodeError) as exc:
                    self.issue(f"{stream}:{index}: {exc}")
                    continue
                yield row
