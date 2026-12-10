"""Small deterministic Recorder campaigns; not measurements from Domination."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

TOOL = Path(__file__).resolve().parents[1] / "tools" / "flight_analysis"
sys.path.insert(0, str(TOOL))
from load_recording import Recording
from compare_recordings import compare, markdown, run_metrics

COMMIT_A = "a" * 40
COMMIT_B = "b" * 40


def fixture(path, flight, sessions, heading=359, seconds=3, aborted=False,
            dropped=False, different_variant=False, clock_regresses=False, with_eta=False,
            nav_restarted=None):
    path.mkdir()
    rows = {name: [] for name in ("pose", "physics", "navigation", "control", "arrival", "events")}
    for sid, _ in sessions:
        seq = 0

        def emit(stream, t, data):
            nonlocal seq
            seq += 1
            rows[stream].append(dict(stream=stream, flightId=flight, sessionId=sid,
                                     sequence=seq, time=t, data=data))

        pose = dict(x=1, y=130, z=2, heading=heading, speed=5.8, pressure=.7, tilt=3)
        emit("physics", 1, {"physics": {"mass": 100}})
        emit("pose", 1, pose)
        emit("navigation", 1.05, {"mission": {"phase": "CRUISE"},
                                 "replay": {"before": [], "beforeFromMission": ["phase"]}})
        emit("control", 1.07, {"goal": {"y": 131}, "diagnostics": {"collective": 56}})
        emit("events", 1.1, {"event": "test.stage", "details": {
            "test": {"stage": "BRAKE", "index": 1}}})
        emit("pose", 1.2, {**pose, "x": 2, "y": 132, "tilt": 4, "hasPoseInterval": True})
        eta = {"etaSeconds": 2, "etaTime": 1.2} if with_eta else {}
        emit("navigation", 1.25, {"mission": {"phase": "CRUISE", **eta}})
        emit("arrival", 1.29, {"hoverClearance": 5, "arrivalY": 131})
        emit("events", 1.3, {"event": "test.stage", "details": {"test": {
            "stage": "SETTLE", "index": 1, "results": [{
                "index": 1, "seconds": seconds, "distance": 8, "startSpeed": 5.8,
                "brakeMethod": "SERVICE" if different_variant else "EMERGENCY",
                "turn": {"profile": "FAST", "seconds": 20},
                "interrupted": aborted,
            }]}}})
        # Same completed result once per subsequent snapshot; never count twice.
        emit("events", 1.33 if not clock_regresses else .1, rows["events"][-1]["data"])
        if nav_restarted is not None:
            emit("events", 1.34, {"event": "test.stage", "details": {
                "test": {"stage": "NAV_TURN", "index": 4}}})
            emit("events", 1.36, {"event": "test.stage", "details": {"test": {
                "stage": "UP", "index": 4, "navResults": [{
                    "method": "TURN_THEN_FORWARD", "seconds": seconds,
                    "completed": True, "restarted": nav_restarted,
                }]}}})
        emit("navigation", 1.4, {"mission": {"phase": "ARRIVED"}})
    manifest = dict(formatVersion=1, format="jsonl", flightId=flight,
                    streams=list(rows), completed=not aborted,
                    finishReason="FAULT" if aborted else "ARRIVED",
                    dropped={"pose": 2} if dropped else {},
                    written={k: len(v) for k, v in rows.items()},
                    segments=[{"sessionId": sid, "gitCommit": commit} for sid, commit in sessions])
    (path / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (path / "flight_plan.json").write_text(json.dumps({"x": 10, "z": 20}), encoding="utf-8")
    for key, values in rows.items():
        (path / (key + ".jsonl")).write_text(
            "".join(json.dumps(row) + "\n" for row in values), encoding="utf-8")
    return path


class TestPerformanceComparison(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def test_matched_across_commits_and_exact_legacy_alias(self):
        a = fixture(self.root / "a", "a", [("sa", COMMIT_A)])
        b = fixture(self.root / "b", "b", [("sb", COMMIT_B)], heading=1, seconds=4.5)
        archive = self.root / "a.zip"
        with ZipFile(archive, "w") as z:
            for path in a.iterdir():
                z.write(path, "latest/" + path.name)
        report = compare([Recording(archive), Recording(b)])
        self.assertEqual(report, compare([Recording(a), Recording(b)]))
        self.assertEqual(report["matchedCount"], 1)
        self.assertEqual(report["matched"][0]["deltaSeconds"], 1.5)
        self.assertEqual(report["matched"][0]["candidateCommit"], COMMIT_B)
        self.assertEqual(report["matchedPhases"][0]["phase"], "CRUISE")
        self.assertEqual(len(report["runs"][0]["tests"]), 2)
        cruise = report["runs"][0]["segments"][0]["phases"]["CRUISE"]
        self.assertEqual(cruise["rmsTiltDegrees"], 4)
        self.assertEqual(cruise["overshootAgainstLastTargetBlocks"], 0)
        self.assertEqual(cruise["finalHoverClearance"], 5)
        # One unmatched predecessor in UNKNOWN is not a flight path estimate.
        self.assertIsNone(cruise["horizontalBlocks"])
        self.assertIn("Matched pairs: **1**", markdown(report))
        output = subprocess.check_output(
            [sys.executable, str(TOOL / "analyze.py"), str(archive), "--compare", str(b)],
            text=True,
        )
        self.assertEqual(json.loads(output), report)

    def test_reboots_do_not_reassign_prior_trials_and_never_join_clocks(self):
        a = fixture(self.root / "a", "a", [("before", COMMIT_A), ("after", COMMIT_B)])
        report = run_metrics(Recording(a))
        self.assertEqual([x["gitCommit"] for x in report["segments"]], [COMMIT_A, COMMIT_B])
        self.assertEqual([x["gitCommit"] for x in report["tests"]], [COMMIT_A, COMMIT_A])
        self.assertEqual([x["observedSpanSeconds"] for x in report["segments"]], [.4, .4])
        self.assertEqual(sum(s["clockRegressions"] for s in report["segments"]), 0)

    def test_excludes_different_variant_missing_data_abort_and_clock_regressions(self):
        a = fixture(self.root / "a", "a", [("a", COMMIT_A)])
        variants = [
            fixture(self.root / "b", "b", [("b", COMMIT_B)], different_variant=True),
            fixture(self.root / "c", "c", [("c", COMMIT_B)], aborted=True),
            fixture(self.root / "d", "d", [("d", COMMIT_B)], dropped=True),
            fixture(self.root / "e", "e", [("e", COMMIT_B)], clock_regresses=True),
            fixture(self.root / "f", "f", [("f", "unknown")]),
            fixture(self.root / "g", "g", [("g", COMMIT_B)], heading=80),
        ]
        for other in variants:
            with self.subTest(path=other):
                report = compare([Recording(a), Recording(other)])
                self.assertEqual(report["matchedCount"], 0)
        self.assertEqual(run_metrics(Recording(variants[1]))["status"], "incomplete")
        self.assertEqual(run_metrics(Recording(variants[2]))["declaredDrops"], {"pose": 2})
        self.assertEqual(run_metrics(Recording(variants[3]))["segments"][0]["clockRegressions"], 1)
        self.assertEqual(compare([Recording(a), Recording(a)])["matchedCount"], 0)

    def test_restarted_navigation_is_retained_but_not_matched(self):
        a = fixture(self.root / "a", "a", [("sa", COMMIT_A)], nav_restarted=False)
        b = fixture(self.root / "b", "b", [("sb", COMMIT_B)], nav_restarted=True)
        report = compare([Recording(a), Recording(b)])
        cases = [case for run in report["runs"] for case in run["tests"]
                 if case["group"] == "LOCAL_NAV"]
        self.assertEqual([case["status"] for case in cases], ["measured", "confounded"])
        self.assertEqual(cases[1]["reported"]["seconds"], 3)
        self.assertNotIn("LOCAL_NAV", [pair["group"] for pair in report["matched"]])

    def test_eta_scores_terminal_monotonic_arrival_not_previous_clock(self):
        a = fixture(self.root / "a", "a", [("before", COMMIT_A), ("after", COMMIT_B)], with_eta=True)
        cruise = run_metrics(Recording(a))["etaAccuracyByPhase"]["CRUISE"]
        self.assertEqual(cruise["samples"], 1)
        self.assertAlmostEqual(cruise["biasSeconds"], 1.8)
        self.assertEqual(cruise["medianAbsoluteErrorSecondsLower"], 1)
        self.assertEqual(cruise["p90AbsoluteErrorSecondsLower"], 1)
        b = fixture(self.root / "b", "b", [("b", COMMIT_B)], dropped=True, with_eta=True)
        self.assertEqual(run_metrics(Recording(b))["etaAccuracyByPhase"], {})

class YawABMatching(unittest.TestCase):
    def test_require_matched_direction_session_and_actual_assist_allocation(self):
        from compare_recordings import yaw_comparisons
        base = dict(group="YAW_AB", variant="MAINS_ONLY", recording=1, sessionId="a",
                    gitCommit=COMMIT_A, testVersion=5, status="measured", seconds=90,
                    entry=dict(height=185, direction=0, pressure=.7, mass=100, entrySpeed=0),
                    reported=dict(angle=170, assistAllocated=False, overshoot=1))
        assisted = {**base, "variant": "T1_ASSIST", "seconds": 73,
                    "reported": dict(angle=170, assistAllocated=True, overshoot=2)}
        self.assertEqual(yaw_comparisons([base, assisted])[0]["deltaSeconds"], -17)
        for override in (dict(sessionId="b"), dict(status="incomplete"),
                         dict(reported=dict(angle=-170, assistAllocated=True)),
                         dict(reported=dict(angle=170, assistAllocated=False)),
                         dict(entry={**base["entry"], "mass": 120})):
            self.assertEqual(yaw_comparisons([base, {**assisted, **override}]), [])
