"""Read-only Sable 2.x active plot survey for WeCruise offline analysis.

Usage: python tools/flight_analysis/survey_world.py world.zip latest.zip
Outputs derived geometry only; never extracts or uploads the save.
Supported format is verified against the 2026-12-11 Sable 2.0.6 world.
Unsupported records fail explicitly, rather than silently assuming air.
"""
import argparse
from collections import Counter
import gzip
import io
import json
import math
import struct
import zipfile
import zlib

SECTOR = 4096
MAX_NBT = 64 * 1024 * 1024


def nbt(payload):
    f = io.BytesIO(payload)

    def read(n):
        if not 0 <= n <= MAX_NBT:
            raise ValueError("Invalid NBT length")
        v = f.read(n)
        if len(v) != n:
            raise ValueError("Truncated NBT")
        return v

    def num(fmt):
        return struct.unpack(">" + fmt, read(struct.calcsize(">" + fmt)))[0]

    def string():
        return read(num("H")).decode("utf-8", errors="replace")

    def value(t, depth=0):
        if depth > 64:
            raise ValueError("NBT too deep")
        if t in (1, 2, 3, 4, 5, 6):
            return num({1: "b", 2: "h", 3: "i", 4: "q", 5: "f", 6: "d"}[t])
        if t == 7:
            return read(num("i"))
        if t == 8:
            return string()
        if t == 9:
            kind, length = num("B"), num("i")
            if not 0 <= length <= MAX_NBT // 4:
                raise ValueError("Invalid NBT list")
            return [value(kind, depth + 1) for _ in range(length)]
        if t == 10:
            out = {}
            while (kind := num("B")):
                name = string()
                out[name] = value(kind, depth + 1)
            return out
        if t in (11, 12):
            length = num("i")
            if not 0 <= length <= MAX_NBT // 8:
                raise ValueError("Invalid NBT array")
            fmt = "i" if t == 11 else "q"
            return list(struct.unpack(">" + str(length) + fmt, read(length * struct.calcsize(fmt))))
        raise ValueError("Unsupported NBT tag " + str(t))

    kind = num("B")
    string()
    if kind != 10:
        raise ValueError("Expected root compound")
    return value(kind)


def inflate(raw):
    obj = zlib.decompressobj(31)
    out = obj.decompress(raw, MAX_NBT + 1)
    if len(out) > MAX_NBT or not obj.eof:
        raise ValueError("Oversized or incomplete gzip payload")
    return out


def active_records(raw):
    if len(raw) < SECTOR or len(raw) % SECTOR:
        raise ValueError("Invalid Sable sector file")
    seen = set()
    for i in range(0, SECTOR, 4):
        sector, count = int.from_bytes(raw[i:i + 3], "big"), raw[i + 3]
        if not sector and not count:
            continue
        if not sector or not count or sector in seen:
            raise ValueError("Invalid/duplicate sector pointer")
        seen.add(sector)
        off = sector * SECTOR
        if off + count * SECTOR > len(raw):
            raise ValueError("Sector outside file")
        length = int.from_bytes(raw[off:off + 4], "big")
        # Sable records have a five-byte header; the validated save uses
        # compression marker 0 and gzip. Limit to the allocated sectors.
        if length <= 0 or length + 4 > count * SECTOR or raw[off + 4] != 0:
            raise ValueError("Unsupported record header")
        yield sector, nbt(inflate(raw[off + 5:off + count * SECTOR]))


def unpack_palette(bs):
    palette = bs["palette"]
    if not palette:
        raise ValueError("Empty palette")
    if len(palette) == 1:
        return [palette[0]] * 4096
    bits = max(4, (len(palette) - 1).bit_length())
    per = 64 // bits
    data = bs["data"]
    if len(data) != math.ceil(4096 / per):
        raise ValueError("Unsupported packed palette")
    mask = (1 << bits) - 1
    return [palette[(data[i // per] >> ((i % per) * bits)) & mask] for i in range(4096)]


def chunk_key(key):
    v = int(key)
    return v & 0xffffffff, (v >> 32) & 0xffffffff


def cells(plot):
    chunks = plot["chunks"]
    # Recover plot offsets from actual block-entity coordinates rather
    # than hardcoding the world or its plot index.
    offsets = set()
    entities = []
    for key, chunk in chunks.items():
        cx, cz = chunk_key(key)
        for be in chunk.get("block_entities", []):
            offsets.add((be["x"] // 16 - cx, be["z"] // 16 - cz))
            entities.append(be)
    if len(offsets) != 1:
        raise ValueError("Cannot establish unique plot offset")
    ox, oz = offsets.pop()
    raw = {}
    for key, chunk in chunks.items():
        cx, cz = chunk_key(key)
        for sy, sec in chunk["sections"].items():
            if "block_states" not in sec:
                continue
            for i, state in enumerate(unpack_palette(sec["block_states"])):
                if state["Name"] in ("minecraft:air", "minecraft:cave_air", "minecraft:void_air"):
                    continue
                pos = ((cx + ox) * 16 + i % 16, int(sy) * 16 + i // 256,
                       (cz + oz) * 16 + (i // 16) % 16)
                raw[pos] = state
    # Section index in the saved overworld is relative to minY=-64.
    # Require unique agreement with every entity namespace to avoid
    # silently decoding incompatible vertical formats.
    shifts = []
    for shift in (-64, 0, 64):
        if all(raw.get((b["x"], b["y"] - shift, b["z"]), {}).get("Name", "").split(":")[0]
               == b["id"].split(":")[0] for b in entities):
            shifts.append(shift)
    if len(shifts) != 1:
        raise ValueError("Vertical coordinate validation failed")
    return {(x, y + shifts[0], z): state for (x, y, z), state in raw.items()}, entities


def relative(pos, origin):
    return tuple(a - b for a, b in zip(pos, origin))


def survey(world, recording):
    with zipfile.ZipFile(recording) as archive:
        cfg = json.loads(archive.read("latest/configuration.json"))
    origin = cfg["radarOrigin"]
    wanted = {"create_avionics:radar": {tuple(p) for p in cfg["radarLayout"].values()},
              "aeronautics:propeller_bearing": {tuple(p) for p in cfg["bearingLayout"].values()}}
    matches = []
    with zipfile.ZipFile(world) as archive:
        for name in archive.namelist():
            parts = name.split("/")
            if len(parts) != 3 or parts[-2] != "sublevels" or not name.endswith(".slvls"):
                continue
            for sector, record in active_records(archive.read(name)):
                plot = record["plot"]
                ents = [b for c in plot["chunks"].values() for b in c.get("block_entities", [])]
                actual = {kind: {relative((b["x"], b["y"], b["z"]), origin)
                                 for b in ents if b["id"] == kind} for kind in wanted}
                if actual != wanted:
                    continue
                blocks, entities = cells(plot)
                rel = [relative(p, origin) for p in blocks]
                bounds = [[min(p[i] for p in rel) for i in range(3)],
                          [max(p[i] for p in rel) + 1 for i in range(3)]]
                counts = Counter(b["id"] for b in entities)
                mounts = {}
                for key in ("radarLayout", "bearingLayout"):
                    mounts[key] = {n: {"position": p,
                                      "facing": blocks[tuple(a + b for a, b in zip(p, origin))]
                                      .get("Properties", {}).get("facing")}
                                   for n, p in cfg[key].items()}
                matches.append({"sourceFile": parts[-1], "sector": sector,
                                "chunks": len(plot["chunks"]), "staticCells": len(blocks),
                                "blockEntities": len(entities), "bounds": bounds,
                                "boundsMatchConfiguration": bounds == cfg["hullBounds"],
                                "entityCounts": dict(sorted(counts.items())),
                                "blockCounts": dict(sorted(Counter(s["Name"] for s in blocks.values()).items())),
                                "mounts": mounts, "savedPose": record["pose"],
                                "savedWorldBounds": record["world_bounds"],
                                "scope": "static plot only; excludes moving rotor blades; not clearance authority"})
    if len(matches) != 1:
        raise ValueError("Expected exactly one active sublevel matching configured mounts")
    return matches[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("world")
    parser.add_argument("recording")
    args = parser.parse_args()
    print(json.dumps(survey(args.world, args.recording), indent=2))
