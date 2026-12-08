"""Verify the stored hull envelope against the exact extraction hashes."""
from pathlib import Path
import hashlib
import re
import unittest

class HullProfileTest(unittest.TestCase):
    def test_exact_extracted_rows(self):
        path = Path(__file__).resolve().parents[1] / "core/domination_hull_profile.lua"
        src = path.read_text()
        decoded = {}
        for name, digest in (
            ("lower", "26773d8cf2405ba212084a190bafb5cfae70d14dca10d606de7ce3a75da52ab0"),
            ("upper", "44e8b92c0a36b77204d306e07682a1168c81019a2331a0ad6ea9c1dd7c54b23d"),
        ):
            body = src.split("local " + name + "=[[", 1)[1].split("]]", 1)[0]
            starts = dict((int(z), row) for z, row in re.findall(r"(-?\d+) ([.\w]+)", body))
            rows = []
            for z in range(-49, 53):
                if z in starts:
                    half = starts[z]
                self.assertEqual(len(half), 34)
                rows.append(half + half[:-1][::-1])
            self.assertEqual(hashlib.sha256(("\n".join(rows) + "\n").encode()).hexdigest(), digest)
            self.assertEqual(sum(c != "." for row in rows for c in row), 3850)
            decoded[name] = rows
        alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
        for lo, hi in zip("".join(decoded["lower"]), "".join(decoded["upper"])):
            self.assertEqual(lo == ".", hi == ".")
            if lo != ".":
                self.assertLess(alphabet.index(lo), alphabet.index(hi))
