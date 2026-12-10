"""Conservative, streaming comparisons of Recorder measurements; no auto-tuning."""
from collections import Counter
import math
import re
from itertools import combinations

from phase_metrics import Stats, mapping, number
from validate_recording import validate

CONTEXT_FIELDS = ("pressure", "mass", "height", "direction")
STREAMS = ("pose", "physics", "navigation", "control", "motors", "motor_health",
           "balloons", "burners", "arrival", "events")
TEST_GROUPS = {"results": "BRAKE", "navResults": "LOCAL_NAV",
               "verticalResults": "VERTICAL", "faultResults": "TRIAL", "yawResults": "YAW_AB"}
CLOCK_GRACE = 1.0  # Core navigation inputs beyond this gap cannot bound phase duration.


def full_commit(value):
    return value.lower() if isinstance(value, str) and re.fullmatch(r"[a-fA-F0-9]{40}", value) else None


def finite(record, key):
    value = record.get(key)
    return value if number(value) else None


def entry_context(last, now):
    def fresh(name, key):
        t, d = last.get(name, (-math.inf, {}))
        return finite(d, key) if 0 <= now - t <= CLOCK_GRACE else None
    return {"height": fresh("pose", "y"), "direction": fresh("pose", "heading"),
            "pressure": fresh("pose", "pressure"), "mass": fresh("physics", "mass"),
            "entrySpeed": fresh("pose", "speed")}


class Phase:
    """Fixed-size summaries. Travel is an observed horizontal path, not odometry."""
    def __init__(self, last, now):
        self.context = entry_context(last, now)
        self.seconds = 0.0
        self.distance = 0.0
        self.pose_edges = 0
        self.last_pose = None
        self.final_pose = None
        self.final_clearance = None
        self.target_y = None
        self.target_changed = False
        self.start_y = None
        self.gaps = 0
        self.stats = {}
        self.counts = Counter()

    def add(self, name, value):
        if number(value):
            self.stats.setdefault(name, Stats()).add(value)

    def set_target(self, y):
        if y is not None:
            self.target_changed |= self.target_y is not None and abs(y - self.target_y) > .05
            self.target_y = y

    def use(self, stream, t, d):
        if stream == "pose":
            for k in ("speed", "tilt", "yawRate", "vyWorld", "y", "pressure"):
                self.add(k, d.get(k))
            coords = [finite(d, k) for k in ("x", "y", "z")]
            if None not in coords:
                x, y, z = coords
                if self.last_pose and 0 < t - self.last_pose[0] <= .6 and d.get("hasPoseInterval"):
                    self.distance += math.hypot(x - self.last_pose[1], z - self.last_pose[2])
                    self.pose_edges += 1
                self.last_pose = (t, x, z)
                if self.start_y is None:
                    self.start_y = y
                self.final_pose = {**dict(zip(("x", "y", "z"), coords)), "heading": finite(d, "heading")}
        elif stream == "arrival":
            for k in ("centerClearance", "hoverClearance"):
                self.add(k, d.get(k))
            self.final_clearance = finite(d, "hoverClearance")
            self.set_target(finite(d, "arrivalY"))
        elif stream == "control":
            diag = mapping(d.get("diagnostics"))
            for k in ("appliedMain", "mainDemand", "driveCap", "speedGoal", "collective"):
                self.add(k, diag.get(k))
            for k in ("saturated", "emergencyBrake"):
                if diag.get(k) is True:
                    self.counts[k] += 1
            g = mapping(d.get("goal"))
            goal_y = finite(g, "y")
            self.set_target(goal_y)
            # Goal-relative samples avoid assigning a moved goal to earlier pose data.
            self.add("verticalError", diag.get("verticalError"))
            actuation = mapping(d.get("actuation"))
            allocation = mapping(diag.get("allocation"))
            if actuation.get("result") == "COMMANDED" and actuation.get("priority") != "TEST_OVERRIDE":
                for kind in ("requested", "achieved", "residual"):
                    for axis in ("forward", "side", "yaw"):
                        self.add(f"allocation:{kind}:{axis}", mapping(allocation.get(kind)).get(axis))
        elif stream in ("motor_health", "motors"):
            motors = mapping(d.get("motors"))
            for name in ("M1", "M2", "T1", "S1", "S2", "S3", "S4"):
                m = mapping(motors.get(name))
                self.add(name + ":targetReadbackRPM", m.get("target"))
                self.add(name + ":networkReadbackRPM", m.get("speed"))
                self.add(name + ":commandedRPM", mapping(d.get("commanded")).get(name))
                self.add(name + ":requestedRPM", mapping(d.get("requested")).get(name))
                if m.get("overstress") is True:
                    self.counts["motorOverstressSamples"] += 1
        elif stream == "balloons":
            self.add("gasVolume", d.get("volume"))
        elif stream == "burners":
            rows = d.get("rows")
            if isinstance(rows, dict):
                rows = rows.values()
            elif not isinstance(rows, list):
                rows = ()
            for burner in rows:
                self.add("burnerTargetReadback", mapping(burner).get("target"))
        elif stream == "events":
            name = d.get("event")
            if name in ("test.kinetic_overstress", "safety.recovery_started",
                        "safety.recovery_ended", "safety.fault", "actuator.burner_superseded"):
                self.counts[name] += 1
            if name == "safety.recovery_ended":
                self.add("recoverySeconds", mapping(d.get("details")).get("duration"))
        elif stream == "physics":
            self.add("mass", mapping(d.get("physics")).get("mass"))

    def report(self):
        tilt = self.stats.get("tilt")
        y = self.stats.get("y")
        overshoot = None
        if y and not self.target_changed and self.target_y is not None and self.start_y is not None:
            if self.target_y > self.start_y:
                overshoot = max(0, y.high - self.target_y)
            elif self.target_y < self.start_y:
                overshoot = max(0, self.target_y - y.low)
        return {"entry": self.context, "observedSeconds": round(self.seconds, 6),
                "navigationGaps": self.gaps, "horizontalBlocks": self.distance if self.pose_edges else None,
                "poseIntervals": self.pose_edges, "rmsTiltDegrees": tilt.rms if tilt else None,
                "finalPose": self.final_pose, "finalHoverClearance": self.final_clearance,
                "lastTargetY": self.target_y, "targetYChanged": self.target_changed,
                "overshootAgainstLastTargetBlocks": overshoot,
                "measurements": {name: stat.report() for name, stat in self.stats.items()},
                "counts": dict(self.counts)}


def test_members(field, value):
    """Legacy report snapshots carry cumulative arrays; each result is observed once."""
    interrupted = value.get("interrupted") is True or value.get("completed") is False
    if field == "results":
        brake = value.get("brakeMethod")
        yield ("BRAKE", brake, value, interrupted)
        for key, group, method in (("turn", "TURN", "profile"), ("accel", "ACCEL", "method")):
            child = mapping(value.get(key))
            if child:
                yield (group, child.get(method), child, False)
    else:
        variant = value.get("method") or value.get("stage") or value.get("name")
        yield (TEST_GROUPS[field], variant, value, interrupted)


def eta_errors(rec, terminal_session, terminal_time, plan_revision):
    """Score only against the final observed ARRIVED within the same boot.

    Keep per-phase 1 s histograms (overflow is separate), not raw ETA samples.
    """
    histograms = {}
    previous_prediction = None
    for row in rec.rows("navigation", track_issues=False):
        if row["sessionId"] != terminal_session or row["time"] >= terminal_time:
            continue
        mission = mapping(mapping(row["data"]).get("mission"))
        eta, source = finite(mission, "etaSeconds"), finite(mission, "etaTime")
        phase = mission.get("phase")
        if (eta is None or eta < 0 or source is None or not 0 <= row["time"] - source <= CLOCK_GRACE or
                previous_prediction == source or not isinstance(phase, str) or
                phase in ("ARRIVED", "HOLD", "FAULT") or mission.get("testFlight") or
                mission.get("planRevision") != plan_revision):
            continue
        previous_prediction = source
        error = eta - (terminal_time - source)
        stat, bins = histograms.setdefault(phase, (Stats(), Counter()))
        stat.add(error)
        bins[min(43201, int(abs(error)))] += 1

    def percentile(bins, n, p):
        threshold = math.ceil(n * p)
        cumulative = 0
        for seconds, count in sorted(bins.items()):
            cumulative += count
            if cumulative >= threshold:
                return seconds if seconds <= 43200 else None
        return None

    return {phase: {"samples": stat.n, "biasSeconds": stat.mean,
                    "medianAbsoluteErrorSecondsLower": percentile(bins, stat.n, .50),
                    "p90AbsoluteErrorSecondsLower": percentile(bins, stat.n, .90),
                    "aboveHistogramRange": bins[43201]}
            for phase, (stat, bins) in histograms.items()}


def run_metrics(rec):
    v = validate(rec)
    commits = {d["sessionId"]: full_commit(d.get("gitCommit")) for d in v["segmentMetadata"]}
    flights = {}
    seen = set()
    phases = {}
    last_stage = None
    stage_entries = {}
    latest_test = {}
    session = None
    last = {}
    last_nav = None
    previous_phase = None
    phase = "UNKNOWN"
    end_times = {}
    first_pose = None
    saw_eta = False
    arrival = None
    for row in rec.timeline([s for s in STREAMS if s in rec.streams]):
        sid, t, stream = row["sessionId"], row["time"], row["stream"]
        if sid != session:
            session, last, phase, last_nav, previous_phase = sid, {}, "UNKNOWN", None, None
            stage_entries.clear()
            last_stage = None
        bounds = end_times.setdefault(sid, [t, t, 0])
        if t < bounds[1]:
            bounds[2] += 1
        bounds[1] = max(bounds[1], t)
        data = mapping(row["data"])
        if stream == "pose":
            last["pose"] = (t, data)
            if first_pose is None and all(finite(data, k) is not None for k in ("x", "z")):
                first_pose = {k: data[k] for k in ("x", "z")}
        elif stream == "physics":
            last["physics"] = (t, mapping(data.get("physics")))
        elif stream == "navigation":
            mission = mapping(data.get("mission"))
            incoming = mission.get("phase")
            incoming = incoming if isinstance(incoming, str) else "UNKNOWN"
            if last_nav is not None:
                dt = t - last_nav
                if 0 < dt <= CLOCK_GRACE:
                    previous_phase.seconds += dt
                elif dt > CLOCK_GRACE or dt < 0:
                    previous_phase.gaps += 1
            if finite(mission, "etaSeconds") is not None:
                saw_eta = True
            if incoming != phase and incoming == "ARRIVED":
                arrival = (sid, t, mission.get("planRevision"))
            elif incoming != "ARRIVED":
                arrival = None
            if incoming != phase and incoming in phases.get(sid, {}):
                phases[sid][incoming].last_pose = None
            phase, last_nav = incoming, t
        by_phase = phases.setdefault(sid, {})
        if phase not in by_phase:
            by_phase[phase] = Phase(last, t)
        bucket = by_phase[phase]
        bucket.use(stream, t, data)
        if stream == "navigation":
            previous_phase = bucket
        if stream != "events" or data.get("event") != "test.stage":
            continue
        test = mapping(mapping(data.get("details")).get("test"))
        stage = test.get("stage")
        index = test.get("index")
        trial = test.get("yawTrial") if stage == "YAW_AB" else test.get("trial")
        # Never treat the resumed mid-test snapshot as a newly observed start.
        stage_key = (stage, index, trial)
        if isinstance(stage, str) and last_stage != stage_key:
            entry = entry_context(last, t)
            if stage in ("TURN", "ACCEL", "BRAKE", "UP", "DOWN") and type(index) is int and 1 <= index <= 4:
                stage_entries.setdefault((stage, index), entry)
            if stage == "YAW_AB" and type(trial) is int and 1 <= trial <= 4:
                stage_entries.setdefault((stage, trial), entry)
            if stage in ("NAV_CRAB", "NAV_TURN", "NAV_FORWARD"):
                stage_entries.setdefault((stage, 0), entry)
            if stage in TRIAL_ORDER and type(trial) is int and 1 <= trial <= len(TRIAL_ORDER):
                stage_entries.setdefault((stage, trial), entry)
        last_stage = stage_key
        for field in TEST_GROUPS:
            values = test.get(field)
            for i, val in enumerate(values if isinstance(values, list) else [], 1):
                val = mapping(val)
                if not val:
                    continue
                for group, variant, detail, interrupted in test_members(field, val):
                    if not isinstance(variant, str):
                        variant = "UNKNOWN"
                    ordinal = val.get("index", i)
                    identity = (field, i, group)
                    if identity in seen:
                        continue
                    seen.add(identity)
                    stage_key = {"TRIAL": variant, "VERTICAL": variant, "LOCAL_NAV":
                                 {"CRAB": "NAV_CRAB", "TURN_THEN_FORWARD": "NAV_TURN"}.get(variant),
                                 "TURN": "TURN", "ACCEL": "ACCEL", "BRAKE": "BRAKE", "YAW_AB": "YAW_AB"}[group]
                    stage_number = ordinal if group not in ("TRIAL", "LOCAL_NAV") else (
                        0 if group == "LOCAL_NAV" else TRIAL_ORDER.index(variant) + 1
                        if variant in TRIAL_ORDER else -1)
                    if type(stage_number) is not int:
                        stage_number = -1
                    ctx = stage_entries.get((stage_key, stage_number))
                    # An interrupted stage can still expose a valid completed earlier TURN/ACCEL.
                    seconds = finite(detail, "seconds")
                    if group == "BRAKE" and finite(val, "startSpeed") is not None and ctx is not None:
                        ctx = {**ctx, "entrySpeed": finite(val, "startSpeed")}
                    if group == "YAW_AB" and ctx is not None:
                        # Use actual measured start after setup, not the pose at
                        # the earlier stage-entry event; that event fences session.
                        start = mapping(detail.get("entry"))
                        ctx = {"height": finite(start, "y"), "direction": finite(start, "heading"),
                               "pressure": finite(start, "pressure"), "mass": finite(start, "mass"),
                               "entrySpeed": finite(start, "speed")}
                    # A restarted local leg is retained, but its corridor and initial turn
                    # are not necessarily comparable to an uninterrupted measurement.
                    restarted_nav = group == "LOCAL_NAV" and val.get("restarted") is True
                    latest_test[(group, field, i)] = {
                        "sessionId": sid, "gitCommit": commits.get(sid), "group": group,
                        "variant": variant, "index": ordinal,
                        "status": "incomplete" if interrupted or seconds is None or seconds < 0 else
                                  "confounded" if restarted_nav or ctx is None or val.get("fallback") is True and group == "BRAKE" else "measured",
                        "entry": ctx, "seconds": seconds, "reported": detail,
                        "recordedSequence": row["sequence"], "testVersion": test.get("version"),
                    }
    for sid, report in end_times.items():
        first, end, regressions = report
        flights[sid] = {"sessionId": sid, "gitCommit": commits.get(sid),
                        "observedSpanSeconds": round(end - first, 6), "clockRegressions": regressions,
                        "phases": {name: p.report() for name, p in phases[sid].items()}}
    reasons = []
    if not v["valid"]:
        reasons.append("invalid_recording")
    if v["observableSequenceGaps"] or any(mapping(v["declaredDrops"]).values()):
        reasons.append("missing_rows")
    if not v["complete"] or rec.manifest.get("finishReason") not in (None, "ARRIVED"):
        reasons.append("flight_incomplete")
    try:
        plan = mapping(rec.read_metadata("flight_plan.json")) if rec.exists("flight_plan.json") else {}
    except (ValueError, OSError):
        plan = {}
        reasons.append("invalid_flight_plan")
    target = {k: plan[k] for k in ("x", "z") if finite(plan, k) is not None}
    eta = eta_errors(rec, *arrival) if saw_eta and arrival and not reasons and not end_times[arrival[0]][2] else {}
    return {"flightId": rec.flight_id, "etaAccuracyByPhase": eta, "route": {"origin": first_pose, "target": target}, "status": "incomplete" if reasons else "measured",
            "reasons": reasons, "declaredDrops": v["declaredDrops"],
            "observableSequenceGaps": v["observableSequenceGaps"], "segments": list(flights.values()),
            "tests": list(latest_test.values())}


# Fixed campaign order from the original Recorder version; snapshots with a
# trialOrdinal should instead use that metadata when forthcoming.
TRIAL_ORDER = (
    "FULL_FORWARD", "FULL_BRAKE", "YAW_PORT", "YAW_STARBOARD", "SIDE_PORT",
    "SIDE_STARBOARD", "PITCH_UP", "PITCH_DOWN", "ROLL_PORT", "ROLL_STARBOARD",
    "BANKED_PORT", "BANKED_STARBOARD", "FORWARD_BANK_PORT", "FORWARD_BANK_STARBOARD",
    "FULL_LIFT", "POWER_CUT_SHORT", "POWER_CUT_LONG", "GAS_DRAIN",
    "OVERDRIVE_BANK_PORT", "OVERDRIVE_BANK_STARBOARD", "OVERDRIVE_PITCH_UP",
    "OVERDRIVE_PITCH_DOWN", "TOTAL_LOSS",
)


def matching_issue(left, right):
    if left["status"] != "measured" or right["status"] != "measured":
        return "missing or interrupted measurement"
    if not left["gitCommit"] or not right["gitCommit"]:
        return "missing full commit"
    a, b = left["entry"], right["entry"]
    if not a or not b or any(a.get(k) is None or b.get(k) is None for k in CONTEXT_FIELDS):
        return "missing entry conditions"
    if abs(a["height"] - b["height"]) > 5 or abs(a["pressure"] - b["pressure"]) > .03:
        return "height or pressure differs"
    if min(a["mass"], b["mass"]) <= 0 or abs(a["mass"] - b["mass"]) > .05 * max(a["mass"], b["mass"]):
        return "mass differs"
    if abs((a["direction"] - b["direction"] + 180) % 360 - 180) > 10:
        return "heading differs"
    if left["group"] == "YAW_AB" and left["reported"].get("angle") != right["reported"].get("angle"):
        return "turn direction differs"
    if left["group"] in ("ACCEL", "BRAKE", "LOCAL_NAV", "TRIAL", "YAW_AB"):
        sa, sb = a.get("entrySpeed"), b.get("entrySpeed")
        if sa is None or sb is None or min(sa, sb) < 0 or abs(sa - sb) > .3:
            return "entry speed differs or is missing"
    return None


def route_matches(a, b):
    for point in ("origin", "target"):
        p, q = a.get(point), b.get(point)
        if not p or not q or not all(k in p and k in q for k in ("x", "z")):
            return False
        if math.hypot(p["x"] - q["x"], p["z"] - q["z"]) > 1:
            return False
    return True


def compare_phases(runs):
    # Compare named phase measurements only in single-commit, complete
    # whole-flight recordings with matching start and destination.
    pairs = []
    for (i, a), (j, b) in combinations(enumerate(runs, 1), 2):
        if (a["status"] != "measured" or b["status"] != "measured" or
                len(a["segments"]) != 1 or len(b["segments"]) != 1 or
                not route_matches(a["route"], b["route"])):
            continue
        x, y = a["segments"][0], b["segments"][0]
        if a["flightId"] == b["flightId"]:
            continue
        for phase in sorted(x["phases"].keys() & y["phases"].keys() - {"UNKNOWN"}):
            left, right = x["phases"][phase], y["phases"][phase]
            if (not left["observedSeconds"] or not right["observedSeconds"] or
                    left["navigationGaps"] or right["navigationGaps"] or
                    x["clockRegressions"] or y["clockRegressions"]):
                continue
            if matching_issue({"group": "PHASE", "status": "measured", "gitCommit": x["gitCommit"], "entry": left["entry"]},
                              {"group": "PHASE", "status": "measured", "gitCommit": y["gitCommit"], "entry": right["entry"]}):
                continue
            pairs.append({"phase": phase, "base": i, "candidate": j,
                          "baseCommit": x["gitCommit"], "candidateCommit": y["gitCommit"],
                          "deltaObservedSeconds": round(right["observedSeconds"] - left["observedSeconds"], 6)})
    return pairs


def yaw_comparisons(cases):
    """Within a single recording and session, match each signed A/B turn."""
    pairs = []
    for base in cases:
        detail = base["reported"]
        angle = detail.get("angle")
        if base["variant"] != "MAINS_ONLY" or base["group"] != "YAW_AB" or angle not in (-170, 170):
            continue
        for assisted in cases:
            if (assisted["group"] != "YAW_AB" or assisted["variant"] != "T1_ASSIST" or
                    base["recording"] != assisted["recording"] or base["sessionId"] != assisted["sessionId"] or
                    base["gitCommit"] != assisted["gitCommit"] or
                    base["testVersion"] != assisted["testVersion"] or
                    not assisted["reported"].get("assistAllocated") or detail.get("assistAllocated") or
                    matching_issue(base, assisted)):
                continue
            pairs.append({"recording": base["recording"], "angle": angle,
                          "baseSeconds": base["seconds"], "assistedSeconds": assisted["seconds"],
                          "deltaSeconds": assisted["seconds"] - base["seconds"],
                          "assistedOvershoot": assisted["reported"].get("overshoot"),
                          "baseOvershoot": detail.get("overshoot")})
    return pairs


def compare(recordings):
    runs = [run_metrics(rec) for rec in recordings]
    cases = []
    for i, run in enumerate(runs):
        for measured in run["tests"]:
            case = {**measured, "recording": i + 1, "flightId": run["flightId"]}
            # A completed test may survive a later abort, but corrupt/missing
            # evidence or a clock regression makes an attributed pair unsafe.
            if ("invalid_recording" in run["reasons"] or "missing_rows" in run["reasons"] or
                    any(s["sessionId"] == case["sessionId"] and s["clockRegressions"] for s in run["segments"])):
                case["status"] = "incomplete"
            cases.append(case)
    pairs, reasons = [], Counter()
    groups = {}
    for case in cases:
        if case["variant"] != "UNKNOWN":
            groups.setdefault((case["group"], case["variant"]), []).append(case)
    for a, b in (pair for same_variant in groups.values() for pair in combinations(same_variant, 2)):
        if a["recording"] == b["recording"]:
            continue
        # Identical exports of the same session are not independent samples.
        if a["flightId"] == b["flightId"]:
            continue
        why = matching_issue(a, b)
        if why:
            reasons[why] += 1
            continue
        pairs.append({"group": a["group"], "variant": a["variant"], "base": a["recording"],
                      "candidate": b["recording"], "baseCommit": a["gitCommit"],
                      "candidateCommit": b["gitCommit"], "baseSession": a["sessionId"],
                      "candidateSession": b["sessionId"], "deltaSeconds": b["seconds"] - a["seconds"]})
    return {"version": 1, "runs": runs, "matchedCount": len(pairs), "matched": pairs,
            "excludedPairReasons": dict(sorted(reasons.items())), "matchedPhases": compare_phases(runs),
            "yawComparisons": yaw_comparisons(cases),
            "interpretation": "Descriptive paired differences only; observational, not causal. "
                              "Phase time excludes gaps/reboots; no cross-clock duration."}


def markdown(report):
    lines = ["# WeCruise Recorder comparison", "", report["interpretation"], "",
             f"Matched pairs: **{report['matchedCount']}**.", "",
             "| Run | Flight | Commit | Session | Observed span (s) | Status |",
             "| --- | --- | --- | --- | ---: | --- |"]
    def cell(value):
        return str(value if value is not None else "unknown").replace("|", "&#124;").replace("\n", " ")
    for i, run in enumerate(report["runs"], 1):
        for s in run["segments"]:
            lines.append("| " + " | ".join(map(cell, (i, run["flightId"], s["gitCommit"], s["sessionId"],
                                                        s["observedSpanSeconds"], run["status"]))) + " |")
    lines += ["", "## Completed and interrupted measurements", "",
              "| Run | Session | Test | Variant | Seconds | Evidence |",
              "| --- | --- | --- | --- | ---: | --- |"]
    for i, run in enumerate(report["runs"], 1):
        for test in run["tests"]:
            row = (i, test["sessionId"], test["group"], test["variant"], test["seconds"], test["status"])
            lines.append("| " + " | ".join(map(cell, row)) + " |")
    lines += ["", "## Matched durations", "",
              "| Test | Variant | Base | Candidate | Difference (s) |",
              "| --- | --- | ---: | ---: | ---: |"]
    for m in report["matched"]:
        row = (m["group"], m["variant"], m["base"], m["candidate"], f"{m['deltaSeconds']:+.3f}")
        lines.append("| " + " | ".join(map(cell, row)) + " |")
    lines += ["", f"Matched phase durations: **{len(report['matchedPhases'])}**.", "",
              "| Phase | Base | Candidate | Difference (observed s) |",
              "| --- | ---: | ---: | ---: |"]
    for m in report["matchedPhases"]:
        row = (m["phase"], m["base"], m["candidate"], f"{m['deltaObservedSeconds']:+.3f}")
        lines.append("| " + " | ".join(map(cell, row)) + " |")
    if report.get("yawComparisons"):
        lines += ["", "## In-flight T1 A/B", "",
                  "| Run | Turn (°) | Main motors (s) | With T1 (s) | Difference (s) |",
                  "| --- | ---: | ---: | ---: | ---: |"]
        for m in report["yawComparisons"]:
            row = (m["recording"], m["angle"], m["baseSeconds"], m["assistedSeconds"],
                   f"{m['deltaSeconds']:+.3f}")
            lines.append("| " + " | ".join(map(cell, row)) + " |")
    if report["excludedPairReasons"]:
        lines += ["", "Excluded pairs:"]
        lines += [f"- {why}: {n}" for why, n in report["excludedPairReasons"].items()]
    return "\n".join(lines) + "\n"
