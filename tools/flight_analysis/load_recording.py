"""Streaming reader for WeCruise JSONL v1 directories or exported ZIPs."""
from __future__ import annotations

from contextlib import contextmanager
from copy import deepcopy
import json
import math
from pathlib import Path, PurePosixPath
import re
from typing import Iterator
from zipfile import ZipFile


def strict_json(data):
    def invalid(value):
        raise ValueError(f"non-finite JSON constant {value}")
    def finite_float(value):
        n = float(value)
        if not math.isfinite(n):
            raise ValueError(f"non-finite JSON number {value}")
        return n
    return json.loads(data, parse_constant=invalid, parse_float=finite_float)


def expand_exact_aliases(stream, data):
    """Expand only writer-marked aliases, preserving missing fields in old logs."""
    if not isinstance(data, dict):
        return
    if stream == "radar" and isinstance(data.get("snapshot"), dict):
        scan = data["snapshot"]
        readings = scan.get("readings", {})
        if scan.pop("obstaclesFromGroups", False):
            scan["obstacles"] = {k: deepcopy(v) for k, v in scan["groups"].items() if k != "down"}
        if scan.pop("downReadingsFromRows", False):
            scan["downReadings"] = {
                n: {k: row[k] for k in ("kind", "raw", "clearance", "localClearance") if k in row}
                for n, row in readings.items() if n.startswith("down_") and "raw" in row
            }
        # CraftOS may encode an empty Lua table as a JSON array.
        for row in (readings.values() if isinstance(readings, dict) else ()):
            if row.pop("sameAcquisitionTime", False):
                for key in ("finished", "rangeStarted", "rangeFinished", "contactStarted", "contactFinished"):
                    row[key] = row["started"]
    if stream == "navigation" and isinstance(data.get("replay"), dict):
        replay = data["replay"]
        aliases = replay.pop("beforeFromMission", None)
        if aliases is not None:
            before = replay["before"]
            # An entirely aliased Lua table may serialize as an empty array.
            if before == []:
                before = replay["before"] = {}
            for key in aliases:
                before[key] = deepcopy(data["mission"][key])
    if stream == "control" and isinstance(data.get("diagnostics"), dict):
        allocation = data["diagnostics"].get("allocation")
        if isinstance(allocation, dict):
            motor_aliases = (("M1", "M2", "T1") if allocation.pop("driveFromRequested", False)
                             else allocation.pop("motorsFromRequested", None))
            if motor_aliases is not None:
                motors = allocation.setdefault("motors", {})
                for motor in motor_aliases:
                    motors[motor] = deepcopy(data["requested"][motor])
    if stream == "safety" and isinstance(data.get("decision"), dict):
        decision = data["decision"]
        if data.pop("goalFromDecision", False):
            data["goal"] = deepcopy(decision["goal"])
        if decision.pop("requestedGoalFromIntent", False):
            decision["requestedGoal"] = deepcopy(data["replay"]["intent"]["goal"])


REVISION_PATHS = {
    "control": ("goal", "health", "braking", "diagnostics.allocation.observedPhysical"),
    "navigation": ("mission.dest", "mission.originalTarget", "mission.depart", "mission.testFlight",
                   "mission.arrivalAssessment", "replay.pose.physics", "replay.before.testFlight"),
    "safety": ("decision.goal", "replay.intent.goal", "replay.pose.physics", "replay.context.health", "health"),
    "radar": ("snapshot.groups", "snapshot.hits", "snapshot.downReadings", "snapshot.downSource"),
    "balloons": ("replay.pose.physics", "replay.goal"),
    "arrival": ("target", "originalTarget", "assessment", "siteSearch"),
    "motors": ("requested", "commanded"),
}


def expand_revision_refs(stream, row, sources):
    """Expand same-stream, same-session direct references; never invent evidence.

    Sources are bounded to one full value per whitelisted field. A corrupt or
    missing source invalidates the dependent row, not subsequent keyframes.
    """
    refs = row.pop("revisionRefs", {})
    paths = REVISION_PATHS.get(stream, ())
    if not isinstance(refs, dict) or set(refs) - set(paths):
        raise ValueError("invalid revision reference path")
    seq = row["sequence"]
    new = {}
    for path in paths:
        parts = path.split(".")
        parent = row["data"]
        # CraftOS can encode a table emptied by a reference as []. A marked
        # map path is sufficient evidence to restore that empty container.
        if path in refs and parent == []:
            parent = row["data"] = {}
        for part in parts[:-1]:
            if not isinstance(parent, dict):
                parent = None
                break
            if path in refs and parent.get(part) == []:
                parent[part] = {}
            parent = parent.get(part)
        key = parts[-1]
        if path in refs:
            prior = sources.get(path)
            ref = refs[path]
            if (not isinstance(parent, dict) or key in parent or type(ref) is not int
                    or ref >= seq or prior is None or prior[0] != ref):
                raise ValueError(f"missing or invalid revision source {path}:{ref}")
            parent[key] = deepcopy(prior[1])
            new[path] = prior
        elif isinstance(parent, dict) and isinstance(parent.get(key), (dict, list)) and parent[key]:
            new[path] = (seq, deepcopy(parent[key]))
    return new


class Recording:
    """Never extracts an archive or writes to the original recording."""
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.archive = self.path.is_file() and self.path.suffix.lower() == ".zip"
        self.prefix = ""
        if self.archive:
            with ZipFile(self.path) as z:
                names = [i.filename for i in z.infolist() if not i.is_dir()]
                manifests = [n for n in names
                             if PurePosixPath(n).name in ("manifest.json", "manifest.json.bak")]
                prefixes = {n.rsplit("/", 1)[0] + "/" if "/" in n else ""
                            for n in manifests}
                if len(prefixes) != 1:
                    raise ValueError("ZIP must contain exactly one recording directory")
                self.prefix = prefixes.pop()
                if any(n.startswith(self.prefix) and (n.startswith("/") or
                       ".." in PurePosixPath(n).parts or "\\" in n) for n in names):
                    raise ValueError("Unsafe recording member path")
                self.members = set(names)
                if len(self.members) != len(names):
                    raise ValueError("Duplicate ZIP member names")
        elif self.path.is_dir():
            if not (self.path / "manifest.json").exists() and not (self.path / "manifest.json.bak").exists():
                if (self.path / "latest").is_dir():
                    self.path = self.path / "latest"
        else:
            raise ValueError("Recording must be a directory or ZIP file")
        self.manifest_name = "manifest.json" if self.exists("manifest.json") else "manifest.json.bak"
        self.manifest = self.read_metadata(self.manifest_name)
        if not isinstance(self.manifest, dict) or self.manifest.get("formatVersion") != 1 or self.manifest.get("format") != "jsonl":
            raise ValueError("Unsupported recording format")
        self.flight_id = self.manifest["flightId"]
        self.streams = self.manifest["streams"]
        if not isinstance(self.flight_id, str) or not self.flight_id:
            raise ValueError("Invalid flight ID")
        if not isinstance(self.streams, list) or not all(isinstance(s, str) and re.fullmatch(r"[A-Za-z0-9_]+", s) for s in self.streams) or len(set(self.streams)) != len(self.streams):
            raise ValueError("Invalid recording stream list")
        self.issues: list[str] = []
        self.bad_rows = 0

    @staticmethod
    def _safe_name(name):
        if not re.fullmatch(r"[A-Za-z0-9_.-]+", name) or name in (".", ".."):
            raise ValueError(f"Invalid recording member {name}")
        return name

    def exists(self, name):
        name = self._safe_name(name)
        return self.prefix + name in self.members if self.archive else (self.path / name).is_file()

    @contextmanager
    def open(self, name):
        name = self._safe_name(name)
        if self.archive:
            with ZipFile(self.path) as z, z.open(self.prefix + name) as f:
                yield f
        else:
            with (self.path / name).open("rb") as f:
                yield f

    def read_metadata(self, name):
        with self.open(name) as f:
            return strict_json(f.read())

    def segment_metadata(self):
        """Resolve only metadata attributable to each session. Old recordings
        stored hardware/schema once, so later-session values remain unknown.
        Never label first-session files as later hardware measurements.
        """
        earlier = []
        for i, segment in enumerate(self.manifest.get("segments", [])):
            session = segment.get("sessionId")
            declared = segment.get("metadata")
            files, missing, invalid = {}, [], []
            for kind in ("configuration", "hardware", "schema"):
                base = f"{kind}.json"
                per_session = f"{kind}-{session}.json"
                allowed = {base} if i == 0 else {base, per_session}
                allowed.update(f"{kind}-{previous}.json" for previous in earlier)
                if isinstance(declared, dict):
                    name = declared.get(kind)
                    if not isinstance(name, str) or name not in allowed:
                        invalid.append(kind)
                        continue
                elif declared is not None:
                    invalid.append(kind)
                    continue
                else:
                    name = base if i == 0 else per_session
                try:
                    exists = self.exists(name)
                except ValueError:
                    invalid.append(kind)
                    continue
                if exists:
                    files[kind] = name
                else:
                    missing.append(kind)
            yield {"sessionId": session, "gitCommit": segment.get("gitCommit"),
                   "declared": declared is not None, "files": files,
                   "missing": missing, "invalid": invalid}
            earlier.append(session)

    def metadata_files(self):
        names = {name for name in ("flight_plan.json", "configuration.json", "hardware.json", "schema.json", "summary.json")
                 if self.exists(name)}
        for segment in self.segment_metadata():
            names.update(segment["files"].values())
        return sorted(names)

    def issue(self, message: str):
        self.bad_rows += 1
        if len(self.issues) < 100:
            self.issues.append(message)

    def rows(self, stream: str, *, track_issues=True) -> Iterator[dict]:
        if stream not in self.streams:
            raise ValueError(f"Unknown stream: {stream}")
        segments = self.manifest.get("detailSegments")
        if stream == "events" or segments is None:
            names = [f"{stream}.jsonl"]
        else:
            if not isinstance(segments, list):
                raise ValueError("Invalid detail segment list")
            names = []
            prior = -1
            for segment in segments:
                index = segment.get("index")
                if type(index) is not int or index <= prior:
                    raise ValueError("Invalid detail segment index")
                prior = index
                name = f"{stream}.jsonl" if index == 0 else f"{stream}-detail-{index}.jsonl"
                if not self.exists(name) and (segment.get("written") or {}).get(stream, 0):
                    if track_issues:
                        self.issue(f"{name}: declared detail segment missing")
                names.append(name)
        for name in names:
            if not self.exists(name):
                continue
            sources = {}
            session = None
            with self.open(name) as f:
                for index, line in enumerate(f, 1):
                    if not line.strip():
                        continue
                    try:
                        row = strict_json(line)
                        if not isinstance(row, dict):
                            raise ValueError("not an object")
                        if row.get("flightId") != self.flight_id or row.get("stream") != stream:
                            raise ValueError("flight or stream mismatch")
                        if not isinstance(row.get("sessionId"), str) or type(row.get("sequence")) is not int or row["sequence"] < 1:
                            raise ValueError("invalid session or sequence")
                        time = row.get("time")
                        if type(time) not in (float, int) or not math.isfinite(time) or time < 0 or not isinstance(row.get("data"), (dict, list)):
                            raise ValueError("invalid timestamp or data")
                        if row["sessionId"] != session:
                            session, sources = row["sessionId"], {}
                        sources = expand_revision_refs(stream, row, sources)
                        expand_exact_aliases(stream, row["data"])
                    except (ValueError, UnicodeError, OverflowError, KeyError, TypeError, AttributeError) as exc:
                        if track_issues:
                            self.issue(f"{stream}:{index}: {exc}")
                        continue
                    yield row

    def timeline(self, streams=None) -> Iterator[dict]:
        """Merge by recorded session order and global sequence, not UTC or
        floating time. Never interpolate across a reboot. Validation separately
        reports corrupt/duplicate/unknown rows; skip them here.
        """
        from heapq import merge
        order = {s["sessionId"]: i for i, s in enumerate(self.manifest.get("segments", []))}
        def ordered(stream):
            previous = (-1, 0)
            for row in self.rows(stream, track_issues=False):
                session = order.get(row["sessionId"])
                if session is None:
                    continue
                key = (session, row["sequence"])
                if key <= previous:
                    continue
                previous = key
                yield key, stream, row
        last = (-1, 0)
        for key, _, row in merge(*(ordered(s) for s in (self.streams if streams is None else streams))):
            if key > last:
                last = key
                yield row
