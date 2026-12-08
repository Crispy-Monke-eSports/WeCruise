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

    def test_static_lower_after_rotor_removal(self):
        root = Path(__file__).resolve().parents[1]
        source = (root / "core/domination_hull_profile.lua").read_text()
        static = (root / "core/domination_static_hull.lua").read_text()
        def half_rows(src):
            body = src.split("local lower=[[", 1)[1].split("]]", 1)[0]
            return dict((int(z), row) for z, row in re.findall(r"(-?\d+) ([.\w]+)", body))
        starts, patches = half_rows(source), half_rows(static)
        rows = []
        for z in range(-49, 53):
            if z in starts:
                half = starts[z]
            row = patches.get(z, half)
            self.assertEqual(len(row), 34)
            rows.append(row + row[:-1][::-1])
        self.assertEqual(hashlib.sha256(("\n".join(rows) + "\n").encode()).hexdigest(),
                         "40146c17dab0f94030fddbd0ba6b9f54674a3429590d05b6c58ce8fe0defcf09")
        self.assertEqual(sum(c != "." for row in rows for c in row), 3706)

    def test_rotor_runtime_matches_source(self):
        import json
        root = Path(__file__).resolve().parents[1]
        source = json.loads((root / "reference/hull/rotors.json").read_text())
        lua = (root / "core/domination_rotor_profile.lua").read_text()
        pattern = r" (\w+)=\{mount=\{([^}]+)\},axis=(\d),radiusSquared=([\d.]+),axialMin=(-?[\d.]+),axialMax=(-?[\d.]+)\},"
        actual = {}
        for name, pos, axis, radius, lo, hi in re.findall(pattern, lua):
            actual[name] = (list(map(int, pos.split(","))), int(axis), float(radius), [float(lo), float(hi)])
        self.assertEqual(len(actual), 12)
        for name, rotor in source["rotors"].items():
            self.assertEqual(actual[name], (rotor["mount"], "xyz".index(rotor["axis"]) + 1,
                                             rotor["radiusSquared"], rotor["axialInterval"]))
        self.assertEqual(sum(r["sailBlocks"] for r in source["rotors"].values()), 504)
