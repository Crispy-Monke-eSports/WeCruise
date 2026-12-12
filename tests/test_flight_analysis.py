import csv
import json
from zipfile import ZipFile
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "flight_analysis"))
from load_recording import Recording, expand_exact_aliases
from validate_recording import validate
from analyze import analyze
from export_csv import export
from replay import prepare


class TestRecording(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name)
        self.manifest = {"formatVersion": 1, "format": "jsonl", "flightId": "f",
                         "streams": ["pose", "events", "navigation"],
                         "segments": [{"sessionId": "s"}], "completed": True,
                         "written": {"pose": 2, "events": 1}}
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        self.write("pose", [(1, 1, {"x": 0, "y": 2, "z": 0, "speed": 0}),
                            (3, 1.1, {"x": 3, "y": 2, "z": 4, "speed": 5, "hasPoseInterval": True})])
        self.write("events", [(2, 1.05, {"event": "departed"})])

    def tearDown(self):
        self.temp.cleanup()

    def write(self, stream, rows):
        with (self.path / f"{stream}.jsonl").open("w") as f:
            for seq, time, data in rows:
                f.write(json.dumps({"stream": stream, "flightId": "f", "sessionId": "s",
                                    "sequence": seq, "time": time, "data": data}) + "\n")

    def test_rolling_detail_segments(self):
        self.manifest["detailSegments"] = [{"index": 2, "written": {"pose": 1}},
                                           {"index": 4, "written": {"pose": 1}}]
        self.manifest["evicted"] = {"pose": 10}
        for index, seq in [(2, 5), (4, 9)]:
            row = {"stream": "pose", "flightId": "f", "sessionId": "s",
                   "sequence": seq, "time": seq, "data": {"x": seq}}
            (self.path / f"pose-detail-{index}.jsonl").write_text(json.dumps(row) + "\n")
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        rec = Recording(self.path)
        self.assertEqual([r["sequence"] for r in rec.rows("pose")], [5, 9])
        self.assertEqual([r["sequence"] for r in rec.timeline()], [2, 5, 9])
        result = validate(rec)
        self.assertTrue(result["valid"])
        self.assertEqual(result["evictedDetails"], {"pose": 10})

    def test_exact_aliases(self):
        group = {"ready": True, "distance": 8}
        original = {"snapshot": {"groups": {"fore": group, "down": group},
                    "obstaclesFromGroups": True, "downReadingsFromRows": True,
                    "readings": {"down_0": {"raw": 7, "kind": "terrain", "clearance": 2,
                                          "started": 1.25, "sameAcquisitionTime": True},
                                 "fore_0": {"started": 1, "finished": 2}}}}
        expand_exact_aliases("radar", original)
        scan = original["snapshot"]
        self.assertEqual(scan["obstacles"], {"fore": group})
        self.assertEqual(scan["downReadings"], {"down_0": {"raw": 7, "kind": "terrain", "clearance": 2}})
        self.assertEqual(scan["readings"]["down_0"]["contactFinished"], 1.25)
        self.assertEqual(scan["readings"]["fore_0"], {"started": 1, "finished": 2})
        goal = {"x": 1, "y": 2}
        data = {"goalFromDecision": True, "decision": {"goal": goal, "requestedGoalFromIntent": True},
                "replay": {"intent": {"goal": goal}}}
        expand_exact_aliases("safety", data)
        self.assertEqual(data["goal"], goal)
        self.assertEqual(data["decision"]["requestedGoal"], goal)
        self.assertIsNot(data["goal"], data["decision"]["goal"])
        nav = {"mission": {"testFlight": {"results": [1]}, "phase": "CRUISE"},
               "replay": {"before": {"phase": "REALIGN"}, "beforeFromMission": ["testFlight"]}}
        expand_exact_aliases("navigation", nav)
        self.assertEqual(nav["replay"]["before"], {"phase": "REALIGN", "testFlight": {"results": [1]}})
        self.assertIsNot(nav["replay"]["before"]["testFlight"], nav["mission"]["testFlight"])
        all_same = {"mission": {"phase": "HOLD"}, "replay": {"before": [], "beforeFromMission": ["phase"]}}
        expand_exact_aliases("navigation", all_same)
        self.assertEqual(all_same["replay"]["before"], {"phase": "HOLD"})
        empty = {"snapshot": {"readings": []}}
        expand_exact_aliases("radar", empty)
        self.assertEqual(empty, {"snapshot": {"readings": []}})

    def test_control_allocation_aliases_preserve_partial_and_old_rows(self):
        row = {"requested": {"M1": -25, "M2": -24, "T1": 0},
               "diagnostics": {"allocation": {
                   "motorsFromRequested": ["M1", "M2"], "motors": {"T1": 8},
                   "requested": {"forward": 30}, "achieved": {"forward": 22}}}}
        expand_exact_aliases("control", row)
        self.assertEqual(row["diagnostics"]["allocation"]["motors"],
                         {"M1": -25, "M2": -24, "T1": 8})
        self.assertEqual(row["requested"]["T1"], 0)
        full = {"requested": {"M1": -25, "M2": -24, "T1": 0, "S1": -40},
                "diagnostics": {"allocation": {"driveFromRequested": True}}}
        expand_exact_aliases("control", full)
        self.assertEqual(full["diagnostics"]["allocation"]["motors"],
                         {"M1": -25, "M2": -24, "T1": 0})
        old = {"requested": {"M1": 5}, "diagnostics": {}}
        expand_exact_aliases("control", old)
        self.assertNotIn("allocation", old["diagnostics"])

    def test_revision_references_and_recovery(self):
        rows = [
            {"stream":"navigation", "flightId":"f", "sessionId":"s", "sequence":1, "time":1, "data":{"mission":{"testFlight":{"results":[1,2]}, "phase":"ALIGN"}}},
            {"stream":"navigation", "flightId":"f", "sessionId":"s", "sequence":2, "time":2, "revisionRefs":{"mission.testFlight":1}, "data":{"mission":[]}},
            {"stream":"navigation", "flightId":"f", "sessionId":"s", "sequence":3, "time":3, "revisionRefs":{"mission.testFlight":2}, "data":{"mission":{}}},
            {"stream":"navigation", "flightId":"f", "sessionId":"next", "sequence":1, "time":1, "revisionRefs":{"mission.testFlight":1}, "data":{"mission":{}}},
            {"stream":"navigation", "flightId":"f", "sessionId":"next", "sequence":2, "time":2, "data":{"mission":{"testFlight":{"results":[3]}}}},
        ]
        (self.path / "navigation.jsonl").write_text("\n".join(json.dumps(r) for r in rows)+"\n")
        rec=Recording(self.path)
        got=list(rec.rows("navigation"))
        self.assertEqual(len(got),3)
        self.assertEqual(got[1]["data"]["mission"]["testFlight"],{"results":[1,2]})
        self.assertIsNot(got[0]["data"]["mission"]["testFlight"],got[1]["data"]["mission"]["testFlight"])
        self.assertEqual(got[2]["data"]["mission"]["testFlight"],{"results":[3]})
        self.assertEqual(rec.bad_rows,2)

    def test_valid(self):
        report = analyze(Recording(self.path))
        self.assertTrue(report["validation"]["valid"])
        self.assertEqual(report["validation"]["observableSequenceGaps"], 0)
        self.assertEqual(report["observedDistanceBlocks"], 5)
        self.assertEqual(report["maxHorizontalSpeedBlocksPerSecond"], 5)

    def test_active_departure_snapshot_does_not_measure_a_flight(self):
        self.manifest.update(status="ACTIVE", completed=False, written={})
        self.manifest["streams"] += ["control"]
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        self.write("events", [(1, 45.35, {"event": "flight.departed"})])
        self.write("pose", [(2, 45.35, {"x": 462, "y": 193, "z": 92,
                                       "speed": 0, "tilt": 0.123, "hasPoseInterval": True})])
        self.write("navigation", [(3, 45.35, {"mission": {"phase": "DEPART"}})])
        report = analyze(Recording(self.path))
        self.assertIsNone(report["observedDistanceBlocks"])
        self.assertEqual(report["maxHorizontalSpeedBlocksPerSecond"], 0)
        self.assertEqual(report["coverage"]["poseIntervals"], 0)
        self.assertEqual(report["coverage"]["observedPoseSeconds"], 0)
        self.assertIn("recording_not_completed", report["coverage"]["limitations"])
        self.assertIn("no_observed_pose_intervals", report["coverage"]["limitations"])
        self.assertIn("no_control_samples", report["coverage"]["limitations"])

    def test_pose_discontinuity_is_not_travel(self):
        self.write("pose", [(1, 1, {"x": 0, "y": 2, "z": 0}),
                            (3, 1.1, {"x": 100, "y": 2, "z": 0,
                                      "hasPoseInterval": True, "discontinuity": True})])
        report = analyze(Recording(self.path))
        self.assertIsNone(report["observedDistanceBlocks"])
        self.assertEqual(report["coverage"]["poseIntervals"], 0)

    def test_stationary_interval_is_measured_zero(self):
        self.write("pose", [(1, 1, {"x": 0, "y": 2, "z": 0}),
                            (3, 1.1, {"x": 0, "y": 2, "z": 0, "hasPoseInterval": True})])
        report = analyze(Recording(self.path))
        self.assertEqual(report["observedDistanceBlocks"], 0)
        self.assertEqual(report["coverage"]["poseIntervals"], 1)
        self.assertAlmostEqual(report["coverage"]["observedPoseSeconds"], 0.1)

    def test_truncated(self):
        with (self.path / "pose.jsonl").open("a") as f:
            f.write('{"flightId":')
        report = validate(Recording(self.path))
        self.assertEqual(report["invalidRows"], 1)
        self.assertFalse(report["valid"])

    def test_gap(self):
        (self.path / "events.jsonl").unlink()
        report = validate(Recording(self.path))
        self.assertEqual(report["observableSequenceGaps"], 1)
        self.assertFalse(report["valid"])

    def test_zip_reader_and_csv_export(self):
        # Nested objects, missing vs null vs zero, booleans and arrays.
        self.write("pose", [(1, 1, {"x": 0, "nested": {"a/b": False, "zero": 0}, "null": None}),
                            (3, 1.1, {"x": 3, "nested": {"a/b": True}, "array": [1, 2]})])
        archive = self.path / "latest.zip"
        with ZipFile(archive, "w") as z:
            for p in self.path.glob("*.json*"):
                z.write(p, "latest/" + p.name)
        rec = Recording(archive)
        self.assertTrue(validate(rec)["valid"])
        out = self.path / "csv"
        manifest = export(rec, out)
        self.assertFalse(manifest["incomplete"])
        with (out / "pose.csv").open(newline="") as f:
            rows = list(csv.DictReader(f))
        self.assertEqual(rows[0]["/data/nested/a~1b"], "false")
        self.assertEqual(rows[0]["/data/nested/zero"], "0")
        self.assertEqual(rows[1]["/data/nested/zero"], "")
        self.assertEqual(rows[0]["/data/null"], "null")
        self.assertEqual(rows[1]["/data/array"], "[1,2]")
        self.assertTrue((out / "events.jsonl").exists())
        self.assertTrue((out / "source_manifest.json").exists())

    def test_zip_rejects_multiple_recordings(self):
        archive = self.path / "ambiguous.zip"
        with ZipFile(archive, "w") as z:
            z.write(self.path / "manifest.json", "one/manifest.json")
            z.write(self.path / "manifest.json", "two/manifest.json")
        with self.assertRaises(ValueError):
            Recording(archive)

    def test_invalid_rows_not_counted_twice(self):
        with (self.path / "pose.jsonl").open("a") as f:
            f.write('{"flightId":')
        rec = Recording(self.path)
        self.assertEqual(analyze(rec)["validation"]["invalidRows"], 1)
        self.assertEqual(rec.bad_rows, 1)
        self.assertEqual(validate(rec)["invalidRows"], 1)

    def test_export_marks_incomplete(self):
        self.manifest["completed"] = False
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        with tempfile.TemporaryDirectory() as output:
            result = export(Recording(self.path), Path(output) / "export")
            self.assertTrue(result["incomplete"])
            self.assertTrue(result["exportFinished"])

    def test_timeline_and_replay(self):
        rows = list(Recording(self.path).timeline())
        self.assertEqual([r["sequence"] for r in rows], [1, 2, 3])
        output = self.path / "replay.jsonl"
        self.assertEqual(prepare(Recording(self.path), output), 3)
        records = [json.loads(line) for line in output.read_text().splitlines()]
        self.assertEqual(records[0]["kind"], "header")
        self.assertEqual(records[-1]["kind"], "end")
        self.assertEqual([r["row"]["sequence"] for r in records[1:-1]], [1, 2, 3])

    def test_phase_metrics_no_cross_boot(self):
        self.manifest["segments"].append({"sessionId": "s2"})
        self.manifest["written"] = {"pose": 3, "events": 1, "navigation": 2}
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        self.write("navigation", [(4, 1.2, {"mission": {"phase": "CRUISE"}}),
                                  (5, 1.5, {"mission": {"phase": "CRUISE"}})])
        with (self.path / "pose.jsonl").open("a") as f:
            f.write(json.dumps({"stream": "pose", "flightId": "f", "sessionId": "s2",
                                "sequence": 1, "time": 0.2, "data": {"speed": 10}}) + "\n")
        report = analyze(Recording(self.path))
        self.assertAlmostEqual(report["phaseMetrics"]["CRUISE"]["observedSeconds"], .3)
        self.assertNotIn("speed", report["phaseMetrics"]["CRUISE"]["measurements"])
        self.assertEqual(report["phaseMetrics"]["UNKNOWN"]["measurements"]["speed"]["max"], 10)

    def test_motor_cycles_and_individual_writes_are_separate(self):
        self.manifest["streams"] += ["motors", "safety"]
        self.manifest["written"].update({"navigation": 1, "motors": 4, "safety": 2})
        (self.path / "manifest.json").write_text(json.dumps(self.manifest))
        self.write("navigation", [(4, 1.2, {"mission": {"phase": "CRUISE"}})])
        self.write("motors", [
            (5, 1.3, {"cycle": True, "requested": {"M1": -256}, "commanded": {"M1": -250}}),
            (6, 1.4, {"motor": "M1", "requested": -220, "commanded": -220,
                       "attempted": True, "ok": True, "started": 1.3, "finished": 1.4}),
            (7, 1.5, {"motor": "M1", "requested": 0, "commanded": -220, "stale": True, "attempted": False, "ok": False}),
            (8, 1.6, {"cycle": True, "requested": {"M1": -180}, "commanded": {"M1": -180}, "stale": True})])
        self.write("safety", [(9, 1.7, {"decision": {"reasons": ["RADAR_HOLD"]}}),
                              (10, 1.8, {"reasons": ["POSE_INVALID_OR_STALE"]})])
        report = analyze(Recording(self.path))
        self.assertTrue(report["validation"]["valid"])
        phase = report["phaseMetrics"]["CRUISE"]
        self.assertEqual(phase["counts"]["motorCycles"], 2)
        self.assertEqual(phase["counts"]["motorWriteRecords"], 2)
        self.assertEqual(phase["counts"]["staleMotorCycle"], 1)
        self.assertEqual(phase["counts"]["M1:staleWrite"], 1)
        self.assertEqual(phase["counts"]["M1:writeAttempted"], 1)
        self.assertEqual(phase["counts"]["M1:writeFailed"], 1)
        self.assertEqual(phase["counts"]["safety:POSE_INVALID_OR_STALE"], 1)
        self.assertEqual(phase["measurements"]["M1:requestedRPM"]["mean"], -218)
        self.assertEqual(phase["measurements"]["M1:writeRequestedRPM"]["mean"], -110)
        self.assertAlmostEqual(phase["measurements"]["M1:writeSeconds"]["mean"], .1)

    def test_segment_metadata_export_and_missing_provenance(self):
        self.manifest["segments"] = [
            {"sessionId": "s", "gitCommit": "a"*40, "metadata": {
                "configuration": "configuration.json", "hardware": "hardware.json", "schema": "schema.json"}},
            {"sessionId": "s2", "gitCommit": "b"*40, "metadata": {
                "configuration": "configuration-s2.json", "hardware": "hardware-s2.json", "schema": "schema-s2.json"}},
            {"sessionId": "legacy"},
            {"sessionId": "s3", "gitCommit": "b"*40, "metadata": {
                "configuration": "configuration-s2.json", "hardware": "hardware-s2.json", "schema": "schema-s2.json"}}]
        for name in ("configuration.json", "hardware.json", "schema.json",
                     "configuration-s2.json", "hardware-s2.json", "schema-s2.json", "configuration-legacy.json"):
            (self.path/name).write_text(json.dumps({"name": name}))
        (self.path/"manifest.json").write_text(json.dumps(self.manifest))
        rec = Recording(self.path)
        result = validate(rec)
        self.assertTrue(result["valid"])
        self.assertEqual(result["segmentMetadata"][2]["files"], {"configuration": "configuration-legacy.json"})
        self.assertEqual(result["segmentMetadata"][2]["missing"], ["hardware", "schema"])
        with tempfile.TemporaryDirectory() as output:
            dest = Path(output)/"export"
            export(rec, dest)
            self.assertTrue((dest/"hardware-s2.json").exists())
            self.assertTrue((dest/"configuration-legacy.json").exists())
            path = Path(output)/"replay.jsonl"
            prepare(rec, path)
            header = json.loads(path.read_text().splitlines()[0])
            self.assertEqual(header["sessionMetadata"][1]["values"]["hardware"]["name"], "hardware-s2.json")
            self.assertNotIn("hardware", header["sessionMetadata"][2]["values"])
            self.assertEqual(header["sessionMetadata"][3]["values"], header["sessionMetadata"][1]["values"])
        (self.path/"hardware-s2.json").unlink()
        result = validate(rec)
        self.assertFalse(result["valid"])
        self.assertEqual(result["metadataErrors"][0]["missing"], ["hardware"])
        self.manifest["segments"][1]["metadata"]["hardware"] = "../hardware.json"
        (self.path/"manifest.json").write_text(json.dumps(self.manifest))
        self.assertIn("hardware", validate(Recording(self.path))["metadataErrors"][0]["invalid"])

    def test_nonfinite_json_row_is_rejected(self):
        with (self.path / "pose.jsonl").open("a") as f:
            f.write('{"stream":"pose","flightId":"f","sessionId":"s","sequence":4,"time":2,"data":{"x":1e999}}\n')
        report = validate(Recording(self.path))
        self.assertEqual(report["invalidRows"], 1)

if __name__ == "__main__":
    unittest.main()
