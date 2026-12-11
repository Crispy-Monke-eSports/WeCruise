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


def region_chunks(raw):
    """Decode allocated Anvil chunks only; no stale sector scanning."""
    if len(raw) < 8192 or len(raw) % SECTOR:
        raise ValueError("Invalid Anvil region")
    for slot in range(1024):
        i = slot * 4
        sector, count = int.from_bytes(raw[i:i + 3], "big"), raw[i + 3]
        if not sector and not count:
            continue
        off = sector * SECTOR
        if sector < 2 or not count or off + count * SECTOR > len(raw):
            raise ValueError("Invalid Anvil sector")
        length = int.from_bytes(raw[off:off + 4], "big")
        if length <= 1 or length + 4 > count * SECTOR:
            raise ValueError("Invalid Anvil chunk length")
        kind = raw[off + 4]
        payload = raw[off + 5:off + 4 + length]
        if kind == 1:
            data = inflate(payload)
        elif kind == 2:
            obj = zlib.decompressobj()
            data = obj.decompress(payload, MAX_NBT + 1)
            if not obj.eof or len(data) > MAX_NBT:
                raise ValueError("Invalid zlib chunk")
        elif kind == 3:
            data = payload
        else:
            raise ValueError("Unsupported Anvil compression")
        yield slot, nbt(data)


def signed(value, bits):
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def block_pos(value):
    value &= (1 << 64) - 1
    return signed(value >> 38, 26), signed(value & 4095, 12), signed((value >> 12) & 0x3ffffff, 26)


def rotor_envelope(entity, mount):
    c = entity["Contraption"]
    anchor = c["Anchor"]
    axis = "XYZ".index(entity["Axis"])
    offsets = [block_pos(row["Pos"]) for row in c["Blocks"]["BlockList"]]
    if not offsets:
        raise ValueError("Empty propeller contraption")
    points = [tuple(a + b - m for a, b, m in zip(anchor, pos, mount)) for pos in offsets]
    radial = [i for i in range(3) if i != axis]
    return {"axis": axis + 1, "radiusSquared": max(sum((abs(p[i]) + .5) ** 2 for i in radial)
                                                    for p in points),
            "axialMin": min(p[axis] - .5 for p in points),
            "axialMax": max(p[axis] + .5 for p in points), "cells": len(points)}


def rotor_survey(archive, root, cfg):
    origin = cfg["radarOrigin"]
    wanted = {tuple(a + b for a, b in zip(origin, p)): n for n, p in cfg["bearingLayout"].items()}
    # A contraption is one block from its bearing; account for a possible
    # region boundary at the mount. Do not scan unrelated player entities.
    regions = {(int((x + dx) // 512), int((z + dz) // 512))
               for x, y, z in wanted for dx in (-1, 0, 1) for dz in (-1, 0, 1)}
    out = {}
    for rx, rz in sorted(regions):
        path = f"{root}/entities/r.{rx}.{rz}.mca"
        if path not in archive.namelist():
            continue
        for _, chunk in region_chunks(archive.read(path)):
            for entity in chunk.get("Entities", []):
                if entity.get("id") != "aeronautics:propeller_bearing_contraption":
                    continue
                mount = tuple(a + b for a, b in zip(entity["Contraption"]["Anchor"], entity["ControllerRelative"]))
                name = wanted.get(mount)
                if name is None:
                    continue
                if name in out:
                    raise ValueError("Duplicate rotor " + name)
                out[name] = rotor_envelope(entity, mount)
    if set(out) != set(cfg["bearingLayout"]):
        raise ValueError("Missing linked rotor contraptions")
    return out


def terrain_cell(archive, root, pos):
    """One saved overworld block, not a loaded-world or collision-shape API."""
    x, y, z = pos
    cx, cz = x // 16, z // 16
    slot = (cx % 32) + 32 * (cz % 32)
    path = f"{root}/region/r.{cx // 32}.{cz // 32}.mca"
    for index, chunk in region_chunks(archive.read(path)):
        if index != slot:
            continue
        for sec in chunk["sections"]:
            if sec["Y"] == y // 16:
                states = unpack_palette(sec["block_states"])
                return states[(x % 16) + 16 * (z % 16) + 256 * (y % 16)]
        return {"Name": "minecraft:air"}
    raise ValueError("Unobserved terrain chunk")


def rotation(q):
    w, x, y, z = (q[k] for k in ("w", "x", "y", "z"))
    if abs(w*w+x*x+y*y+z*z-1) > 1e-4:
        raise ValueError("Non-unit quaternion")
    return ((1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)),
            (2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)),
            (2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)))


def contact_clearance(blocks, rotors, origin, pose, contact):
    """Conservative distance to ONE full terrain cube at ONE pose.

    Each static cube and swept rotor cylinder is enclosed by a world AABB.
    The minimum AABB separation is a lower bound on geometric distance,
    not proof of an entire corridor, actual voxel shape or moving contact.
    """
    R = rotation(pose["q"])
    position = [pose[k] for k in ("x", "y", "z")]
    pivot = pose["pivot"]
    obstacle = [v+.5 for v in contact]

    def distance(center, half):
        c = [position[i] + sum(R[i][j]*(center[j]-pivot[j]) for j in range(3)) for i in range(3)]
        return math.sqrt(sum(max(0, abs(c[i]-obstacle[i])-half[i]-.5)**2 for i in range(3)))

    cube_half = [sum(abs(v) for v in row)/2 for row in R]
    static = min(distance([v+.5 for v in p], cube_half) for p in blocks)
    rotating = math.inf
    for name, rotor in rotors.items():
        axis = rotor["axis"]-1
        center = [a+b+.5 for a,b in zip(origin, rotor["mount"])]
        center[axis] += (rotor["axialMin"]+rotor["axialMax"])/2
        axial_half = (rotor["axialMax"]-rotor["axialMin"])/2
        half = [abs(row[axis])*axial_half +
                math.sqrt(max(0, 1-row[axis]**2))*math.sqrt(rotor["radiusSquared"]) for row in R]
        rotating = min(rotating, distance(center, half))
    return {"staticLowerBound": static, "rotorLowerBound": rotating if math.isfinite(rotating) else None,
            "usableForMotion": False, "scope": "one terrain cube at one recorded pose"}


def survey(world, recording, contact=None, pose=None):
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
                rotors = rotor_survey(archive, parts[0], cfg)
                for name, rotor in rotors.items():
                    rotor['mount'] = cfg['bearingLayout'][name]
                result = {"sourceFile": parts[-1], "sector": sector,
                                "chunks": len(plot["chunks"]), "staticCells": len(blocks),
                                "blockEntities": len(entities), "bounds": bounds,
                                "boundsMatchConfiguration": bounds == cfg["hullBounds"],
                                "entityCounts": dict(sorted(counts.items())),
                                "blockCounts": dict(sorted(Counter(s["Name"] for s in blocks.values()).items())),
                                "mounts": mounts, "savedPose": record["pose"],
                                "savedWorldBounds": record["world_bounds"],
                                "rotors": rotors, "rotatingCells": sum(r['cells'] for r in rotors.values()),
                                "scope": "static plot and linked swept rotors; not clearance authority"}
                if contact is not None:
                    result['contact'] = {'position': contact, 'block': terrain_cell(archive, parts[0], contact)}
                    if pose is not None:
                        result['contact'].update(contact_clearance(blocks, rotors, origin, pose, contact))
                matches.append(result)
    if len(matches) != 1:
        raise ValueError("Expected exactly one active sublevel matching configured mounts")
    return matches[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("world")
    parser.add_argument("recording")
    parser.add_argument('--contact', nargs=3, type=int, help='One saved world block X Y Z')
    parser.add_argument('--pose', help='JSON file with recorded x/y/z, q and pivot (optional)')
    args = parser.parse_args()
    pose = None
    if args.pose:
        with open(args.pose, encoding='utf-8') as file:
            pose = json.load(file)
    print(json.dumps(survey(args.world, args.recording, args.contact, pose), indent=2))
