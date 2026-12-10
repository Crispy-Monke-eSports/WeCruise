"""Streaming session-aware open-loop flight diagnostics (no simulated physics)."""
from collections import Counter
import math


def number(v):
    return type(v) in (int, float) and math.isfinite(v)


def mapping(v):
    # Empty Lua tables may serialize as arrays. Unknown optional objects are
    # not measurements, and must never be treated as measured zero.
    return v if isinstance(v, dict) else {}


class Stats:
    def __init__(self):
        self.n = 0
        self.mean = 0.0
        self.norm = 0.0
        self.low = self.high = None

    def add(self, v):
        if not number(v):
            return
        self.n += 1
        self.norm = math.hypot(self.norm * math.sqrt((self.n - 1) / self.n), v / math.sqrt(self.n))
        self.mean += (v - self.mean) / self.n
        self.low = v if self.low is None else min(self.low, v)
        self.high = v if self.high is None else max(self.high, v)

    @property
    def rms(self):
        return self.norm if self.n else None

    def report(self):
        return {"samples": self.n, "mean": self.mean if self.n else None,
                "min": self.low, "max": self.high}


def phase_metrics(rec):
    """Sample-weighted summaries. Assign observations to the last navigation
    phase in the same session, never to a future phase or previous boot.
    Observed phase seconds exclude navigation gaps over one second.
    """
    streams = [s for s in ("navigation", "pose", "control", "motors", "radar", "arrival", "timing", "safety", "balloons", "physics") if s in rec.streams]
    phases = {}
    sessions = []
    transitions = []
    phase = "UNKNOWN"
    session = None
    last_nav = None
    for row in rec.timeline(streams):
        data = row["data"]
        if not isinstance(data, dict):
            continue
        if session != row["sessionId"]:
            session = row["sessionId"]
            sessions.append(session)
            phase = "UNKNOWN"
            last_nav = None
        stream = row["stream"]
        def bucket(name):
            return phases.setdefault(name, {"seconds": 0.0, "stats": {}, "counts": Counter()})
        if stream == "navigation":
            mission = mapping(data.get("mission"))
            next_phase = mission.get("phase") or "UNKNOWN"
            if last_nav is not None:
                dt = row["time"] - last_nav
                if 0 < dt <= 1:
                    bucket(phase)["seconds"] += dt
                elif dt > 1:
                    bucket(phase)["counts"]["navigationGap"] += 1
            if phase != next_phase or last_nav is None:
                transitions.append({"sessionId": session, "sequence": row["sequence"], "time": row["time"], "phase": next_phase})
            last_nav = row["time"]
            phase = next_phase
        b = bucket(phase)
        counts = b["counts"]
        counts["rows:" + stream] += 1
        def add(key, val):
            if number(val):
                b["stats"].setdefault(key, Stats()).add(val)
        if stream == "pose":
            for key in ("speed", "vyWorld", "tilt", "yawRate", "pressure", "y"):
                add(key, data.get(key))
        elif stream == "control":
            diag = mapping(data.get("diagnostics"))
            for key in ("appliedMain", "mainDemand", "driveCap", "speedGoal", "radarSpeedLimit",
                        "destinationSpeedLimit", "collective", "desiredV", "verticalError", "yTrim", "vTrim"):
                add(key, diag.get(key))
            for controller, terms in mapping(diag.get("components")).items():
                if isinstance(terms, dict):
                    for key, value in terms.items():
                        add(f"regulator:{controller}:{key}", value)
            for key in ("radarHold", "warning", "saturated", "emergencyBrake", "yawRateLimited"):
                if diag.get(key):
                    counts[key] += 1
        elif stream == "motors":
            motors = ("M1", "M2", "T1", "S1", "S2", "S3", "S4")
            if data.get("cycle") or isinstance(data.get("requested"), dict):
                # Full control cycles are sampled at a different rate from
                # individual writes. Never weight one as the other.
                requested, commanded = mapping(data.get("requested")), mapping(data.get("commanded"))
                counts["motorCycles"] += 1
                for motor in motors:
                    a, c = requested.get(motor), commanded.get(motor)
                    add(motor + ":requestedRPM", a)
                    add(motor + ":commandedRPM", c)
                    if number(a) and number(c):
                        add(motor + ":commandMismatchRPM", abs(a-c))
                if data.get("stale"):
                    counts["staleMotorCycle"] += 1
            elif data.get("motor") in motors:
                motor = data["motor"]
                counts["motorWriteRecords"] += 1
                counts[motor + ":writeRecords"] += 1
                if data.get("attempted") is True:
                    counts[motor + ":writeAttempted"] += 1
                if data.get("ok") is False:
                    counts[motor + ":writeFailed"] += 1
                if data.get("stale"):
                    counts[motor + ":staleWrite"] += 1
                a, c = data.get("requested"), data.get("commanded")
                add(motor + ":writeRequestedRPM", a)
                add(motor + ":writeCommandedRPM", c)
                if number(a) and number(c):
                    add(motor + ":writeMismatchRPM", abs(a-c))
                started, finished = data.get("started"), data.get("finished")
                if number(started) and number(finished) and finished >= started:
                    add(motor + ":writeSeconds", finished-started)
            else:
                counts["unrecognizedMotorRows"] += 1
        elif stream == "radar":
            if data.get("discarded"):
                counts["radarDiscarded"] += 1
                continue
            snapshot = mapping(data.get("snapshot"))
            for key in ("clearance", "localClearance"):
                add("radar:" + key, snapshot.get(key))
            for name, ray in mapping(snapshot.get("readings")).items():
                if isinstance(ray, dict):
                    counts["radar:" + name + ":" + str(ray.get("kind", "UNKNOWN"))] += 1
                    add("radar:" + name + ":range", ray.get("raw"))
        elif stream == "arrival":
            if data.get("blocker"):
                counts["arrival:" + str(data["blocker"])] += 1
            for key in ("centerClearance", "hoverClearance", "arrivalY"):
                add("arrival:" + key, data.get(key))
            assessment = mapping(data.get("assessment"))
            if assessment.get("reason"):
                counts["assessment:" + str(assessment["reason"])] += 1
        elif stream == "timing":
            for key in ("dt", "elapsed", "sample", "motor"):
                add("timing:" + key, data.get(key))
        elif stream == "safety":
            # Pose-loss records can contain the decision itself, not a wrapper.
            decision = mapping(data.get("decision")) or data
            reasons = decision.get("reasons")
            for reason in reasons if isinstance(reasons, list) else []:
                counts["safety:" + str(reason)] += 1
        elif stream == "balloons":
            add("gasVolume", data.get("volume"))
            plan = mapping(data.get("plan"))
            for key in ("total", "error", "trim", "desiredV"):
                add("gas:" + key, plan.get(key))
        elif stream == "physics":
            add("mass", mapping(data.get("physics")).get("mass"))
    return {"sessions": sessions, "transitions": transitions,
            "phaseMetrics": {name: {"observedSeconds": b["seconds"], "counts": dict(b["counts"]),
                                      "measurements": {k: v.report() for k, v in b["stats"].items()}}
                             for name, b in phases.items()}}
