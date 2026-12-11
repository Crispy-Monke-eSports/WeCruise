#!/usr/bin/env python3
"""Verify/export the current Domination survey; extract pinned active Sable NBT."""
import argparse
import base64
import collections
import csv
import gzip
import hashlib
import json
import lzma
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIR = ROOT / "docs/hardware/lz01-domination/2026-12-10"
META = json.loads((DIR / "provenance.json").read_text())
SURVEY = json.loads((DIR / "survey.json").read_text())
ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

def sha(data):
    return hashlib.sha256(data).hexdigest()

def file_sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024*1024), b""):
            h.update(chunk)
    return h.hexdigest()

def unpack(name, digest):
    raw = lzma.decompress(base64.b64decode((DIR / name).read_text()))
    if sha(raw) != META[digest]:
        raise ValueError(f"{name}: checksum mismatch")
    return raw

def load_grid():
    raw = unpack("block-state-grid.xz.b64", "block_state_grid_uncompressed_sha256")
    palette_text, grid = raw.split(b"\n", 1)
    palette = json.loads(palette_text)
    if len(grid) != 57*41*102*2 or len(palette) != 279 or palette[0] is not None:
        raise ValueError("Invalid grid dimensions or palette")
    cells = {}
    for i, (state,) in enumerate(struct.iter_unpack("<H", grid)):
        if state:
            x, yz = divmod(i, 41*102)
            y, z = divmod(yz,102)
            cells[x-28,y,z-49] = palette[state]
    return cells

def load_entities():
    return json.loads(unpack("block-entities.xz.b64","block_entities_uncompressed_sha256"))

def verify():
    cells = load_grid()
    entities = load_entities()
    counts = json.loads((DIR / "inventory.json").read_text())
    assert len(cells) == 32715
    assert len(entities) == 1129
    assert dict(collections.Counter(v["Name"] for v in cells.values())) == counts["blocks_by_type"]
    assert dict(collections.Counter(e["id"] for e in entities)) == counts["block_entities_by_type"]
    assert all(tuple(e["pos"]) in cells for e in entities)
    assert file_sha(DIR / "peripheral-registry.csv") == META["registry_csv_sha256"]
    with (DIR / "peripheral-registry.csv").open(newline="") as f:
        registry = {r["name"]: tuple(int(r[k]) for k in ("x","y","z")) for r in csv.DictReader(f)}
    assert len(registry) == 521
    for name,p in SURVEY["controllers"].items():
        assert registry[p["peripheral"]] == tuple(p["mount"]), name
    for name,p in SURVEY["radars"].items():
        assert registry["ship_radar_"+name] == tuple(p["mount"]), name
        assert cells[tuple(p["mount"])]["Properties"]["facing"] == p["facing"], name
    for name,p in SURVEY["rotors"].items():
        assert registry["ship_propeller_bearing_"+name] == tuple(p["mount"]), name
        assert cells[tuple(p["mount"])]["Properties"]["facing"] == p["facing"], name
        axes = [i for i in range(3) if i != p["axis"]-1]
        assert max(sum((abs(v[i])+.5)**2 for i in axes) for v in p["contraption_local_blocks"]) == p["radiusSquared"]
    assert len(SURVEY["rotors"]) == 12
    assert sum(r["sails_saved"] for r in SURVEY["rotors"].values()) == 800
    assert sum(r["air_cell_count"] for r in SURVEY["balloons"].values()) == 13500
    burners = [name for r in SURVEY["balloons"].values() for name in r["burners_with_air_above"]]
    assert len(burners) == len(set(burners)) == 42
    assert all(name in registry for name in burners)
    low, high = {}, {}
    for x,y,z in cells:
        low[x,z] = min(low.get((x,z),y),y)
        high[x,z] = max(high.get((x,z),y+1),y+1)
    assert len(low)==3502
    for label, heights in (("lower",low),("upper",high)):
        rows = {str(z):"".join(ALPHABET[heights[x,z]] if (x,z) in heights else "." for x in range(-33,34)) for z in range(-49,53)}
        assert rows == SURVEY["static_hull"][label+"Rows_x_minus33_to_plus33"]
        assert sha(("\n".join(rows.values())+"\n").encode())==META[label+"_rows_sha256"]
    print("Verified 32715 blocks, 1129 block entities, 521 named peripherals, 12 rotors, 19 radar mounts and 42 burner assignments")
    return cells, entities

def export(directory):
    cells, entities = verify()
    directory.mkdir(parents=True,exist_ok=True)
    with (directory/"static-blocks.csv").open("w",newline="") as f:
        w=csv.writer(f);w.writerow(["x","y","z","block","properties_json"])
        for (x,y,z),st in sorted(cells.items()):
            w.writerow([x,y,z,st["Name"],json.dumps(st.get("Properties",{}),sort_keys=True)])
    (directory/"block-entities.json").write_text(json.dumps(entities,indent=2)+"\n")
    print(f"Exported to {directory}")

def extract(archive, output):
    if file_sha(archive)!=META["world_archive_sha256"]:
        raise ValueError("Archive differs from surveyed source; do not silently reuse the old coordinate model")
    with zipfile.ZipFile(archive) as z:
        region=z.read(META["archive_member"])
    if sha(region)!=META["sublevel_sha256"]:
        raise ValueError("Region hash mismatch")
    record=struct.unpack_from(">I",region,4*META["sublevel_header_slot"])[0]
    sector,sectors=record>>8,record&255
    if (sector,sectors)!=(META["sector"],META["record_sectors"]):
        raise ValueError("Active record mismatch")
    start=sector*META["sector_size"]
    length=struct.unpack_from(">I",region,start)[0]
    end=start+4+length
    if length<=1 or end>min(len(region),start+sectors*META["sector_size"]):
        raise ValueError("Invalid record length")
    payload=region[start+5:end]
    if len(payload)!=META["compressed_nbt_bytes"] or sha(payload)!=META["compressed_nbt_sha256"]:
        raise ValueError("NBT hash mismatch")
    if len(gzip.decompress(payload))!=META["decompressed_nbt_bytes"]:
        raise ValueError("NBT length mismatch")
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_bytes(payload)
    print(f"{output}: verified active sublevel NBT")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify",action="store_true")
    parser.add_argument("--export",type=Path)
    parser.add_argument("--extract-sublevel",type=Path)
    parser.add_argument("--output",type=Path,default=Path("domination.nbt"))
    a=parser.parse_args()
    if not (a.verify or a.export or a.extract_sublevel): parser.error("Choose --verify, --export or --extract-sublevel")
    if a.verify: verify()
    if a.export: export(a.export)
    if a.extract_sublevel: extract(a.extract_sublevel,a.output)

if __name__=="__main__":
    main()
