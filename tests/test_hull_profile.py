"""Verify the active runtime hull and rotor geometry against the current saved voxel grid."""
from pathlib import Path
import base64
import collections
import hashlib
import json
import lzma
import re
import struct
import unittest

ROOT = Path(__file__).resolve().parents[1]
SURVEY = ROOT / "docs/hardware/lz01-domination/2026-12-10"
ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

def decode_rows(src, name):
    body = src.split("local " + name + "=[[", 1)[1].split("]]", 1)[0]
    starts = {int(z): row for z, row in re.findall(r"(-?\d+) ([.\w]+)", body)}
    rows = {}
    for z in range(-49, 53):
        if z in starts:
            row = starts[z]
        assert len(row) in (34, 67)
        rows[z] = row + row[:-1][::-1] if len(row) == 34 else row
    return rows

class HullProfileTest(unittest.TestCase):
    def test_complete_hardware_archive(self):
        import subprocess
        import sys
        subprocess.run([sys.executable, str(ROOT / 'tools/hardware/inspect_domination.py'), '--verify'], check=True, cwd=ROOT)

    def test_exact_extracted_rows(self):
        survey = json.loads((SURVEY / "survey.json").read_text())
        provenance = json.loads((SURVEY / "provenance.json").read_text())
        raw = lzma.decompress(base64.b64decode((SURVEY / "block-state-grid.xz.b64").read_text()))
        self.assertEqual(hashlib.sha256(raw).hexdigest(), provenance["block_state_grid_uncompressed_sha256"])
        palette_json, grid = raw.split(b"\n", 1)
        palette = json.loads(palette_json)
        self.assertEqual(len(palette), 279)
        self.assertEqual(len(grid), 57 * 41 * 102 * 2)
        low, high, types = {}, {}, collections.Counter()
        for i, (state,) in enumerate(struct.iter_unpack("<H", grid)):
            if not state:
                continue
            x, yz = divmod(i, 41 * 102)
            y, z = divmod(yz, 102)
            key = (x - 28, z - 49)
            low[key] = min(low.get(key, y), y)
            high[key] = max(high.get(key, y + 1), y + 1)
            types[palette[state]["Name"]] += 1
        self.assertEqual(sum(types.values()), 32715)
        self.assertEqual(len(low), 3502)
        inventory = json.loads((SURVEY / "inventory.json").read_text())
        self.assertEqual(dict(types), inventory["blocks_by_type"])
        lua = (ROOT / "core/domination_hull_profile.lua").read_text()
        for name, cells in (("lower", low), ("upper", high)):
            rows = {z: "".join(ALPHABET[cells[x,z]] if (x,z) in cells else "."
                               for x in range(-33,34)) for z in range(-49,53)}
            self.assertEqual(decode_rows(lua, name), rows)
            self.assertEqual(survey["static_hull"][name+"Rows_x_minus33_to_plus33"], {str(z):r for z,r in rows.items()})
            self.assertEqual(hashlib.sha256(("\n".join(rows.values())+"\n").encode()).hexdigest(),
                             provenance[name+"_rows_sha256"])
        self.assertIn(survey["source"]["sublevel_sha256"], lua)

    def test_rotor_runtime_matches_source(self):
        source = json.loads((SURVEY / "survey.json").read_text())
        states = json.loads((SURVEY / "rotor-block-states.json").read_text())
        lua = (ROOT / "core/domination_rotor_profile.lua").read_text()
        pattern = r" (\w+)=\{mount=\{([^}]+)\},axis=(\d),radiusSquared=([\d.]+),axialMin=(-?[\d.]+),axialMax=(-?[\d.]+)\},"
        actual = {name:(list(map(int,pos.split(","))),int(axis),float(radius),float(lo),float(hi))
                  for name,pos,axis,radius,lo,hi in re.findall(pattern,lua)}
        self.assertEqual(len(actual),12)
        for name,r in source["rotors"].items():
            self.assertEqual(actual[name],(r["mount"],r["axis"],r["radiusSquared"],r["axialMin"],r["axialMax"]))
            self.assertEqual(len(r["contraption_local_blocks"]), r["assembled_block_count"])
            coords = r["contraption_local_blocks"]
            axes = [i for i in range(3) if i != r["axis"]-1]
            self.assertEqual(max(sum((abs(pos[i])+0.5)**2 for i in axes) for pos in coords),r["radiusSquared"])
            self.assertEqual(len(states[name]["state_indices"]),len(coords))
        self.assertEqual(sum(r["sails_saved"] for r in source["rotors"].values()),800)
