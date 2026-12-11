"""Offline fit must not learn from a holdout or invent missing directions."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/flight_analysis"))
from fit_rotors import fit


class RotorFitTest(unittest.TestCase):
    def test_session_split_and_missing_direction(self):
        def row(session, sequence, rotation, thrust):
            return {"sessionId": session, "sequence": sequence, "data": {"rows": {
                "ship_propeller_bearing_test": {"rotation": rotation, "thrust": thrust}}}}
        rows = [row("train", 1, 4, 20), row("train", 1, 4, 20),
                row("train", 2, 0, 1000), row("holdout", 1, 4, 24),
                row("holdout", 2, -4, -28)]
        report = fit(rows, {"test": {"axis": 1}})
        self.assertEqual(report["fits"]["side"]["coefficient"], 5)
        self.assertEqual(report["fits"]["side"]["train_samples"], 1)
        self.assertEqual(report["fits"]["side"]["holdout_samples"], 2)
        self.assertEqual(report["fits"]["side"]["holdout_max_absolute_error"], 2)
        self.assertIsNone(report["fits"]["test:negative"]["coefficient"])


if __name__ == "__main__":
    unittest.main()
