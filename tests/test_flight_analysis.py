import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "flight_analysis"))
from load_recording import Recording
from validate_recording import validate
from analyze import analyze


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

    def test_valid(self):
        report = analyze(Recording(self.path))
        self.assertTrue(report["validation"]["valid"])
        self.assertEqual(report["validation"]["observableSequenceGaps"], 0)
        self.assertEqual(report["observedDistanceBlocks"], 5)
        self.assertEqual(report["maxHorizontalSpeedBlocksPerSecond"], 5)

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


if __name__ == "__main__":
    unittest.main()
