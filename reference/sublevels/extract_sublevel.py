#!/usr/bin/env python3
"""Extract the pinned LZ01 Sable sublevel record without copying the whole world."""
import argparse
import gzip
import hashlib
import json
import struct
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
METADATA = json.loads((HERE / "lz01-2026-12-08.json").read_text(encoding="utf-8"))["source"]

def extract(archive):
    # This extractor targets a specific verified snapshot, not arbitrary Sable formats.
    if hashlib.sha256(archive.read_bytes()).hexdigest() != METADATA["archive_sha256"]:
        raise ValueError("Wrong source ZIP; expected the pinned updated sublevel")
    with zipfile.ZipFile(archive) as z:
        region = z.read(METADATA["region"])
    record = struct.unpack_from(">I", region, METADATA["record_index"] * 4)[0]
    sector, sectors = record >> 8, record & 255
    if (sector, sectors) != (METADATA["sector"], METADATA["sectors"]):
        raise ValueError("Unexpected record location")
    start = sector * METADATA["sector_size"]
    length = struct.unpack_from(">I", region, start)[0]
    end = start + 4 + length
    if length <= 1 or end > len(region) or end > start + sectors * METADATA["sector_size"]:
        raise ValueError("Invalid record length")
    # Skip the four-byte record length and one-byte record header.
    payload = region[start + 5:end]
    if len(payload) != METADATA["compressed_nbt_bytes"] or not payload.startswith(b"\x1f\x8b\x08"):
        raise ValueError("Unexpected gzip NBT payload")
    if hashlib.sha256(payload).hexdigest() != METADATA["compressed_nbt_sha256"]:
        raise ValueError("NBT checksum mismatch")
    raw = gzip.decompress(payload)
    if len(raw) != METADATA["decompressed_nbt_bytes"] or not raw.startswith(b"\x0a"):
        raise ValueError("Unexpected NBT root")
    return payload

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, default=HERE / "LZ01-Domination-2026-12-08.nbt")
    args = parser.parse_args()
    payload = extract(args.archive)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(payload)
    print(f"{args.output}: {len(payload)} bytes; SHA256 verified")

if __name__ == "__main__":
    main()
