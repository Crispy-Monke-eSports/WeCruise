# LZ01 Domination – authoritative sublevel snapshot

The updated `sublevels(1).zip` supplied on 2026-12-08 supersedes the older archive and schematic for the actual radar geometry. This folder contains a machine-readable extraction of the 19 radar and 12 propeller bearing mounts from the Avionics PeripheralNames registry, matched against block entities and decoded block-state palettes.

- `lz01-2026-12-08.json`: source hashes, record provenance, coordinates and verified facings. Names are relative to the prefixes `ship_radar_` and `ship_propeller_bearing_`.
- `extract_sublevel.py`: Python 3 standard-library extractor for the pinned ZIP. It verifies the archive, record and NBT hashes and extracts the original gzip payload, without reserializing the NBT.
- Intended full binary reference: `LZ01-Domination-2026-12-08.nbt`. The binary is **not included by this commit** because the current connector cannot transfer the local binary attachment at this size. Reproduce it from the supplied updated ZIP:
  ```sh
  python3 reference/sublevels/extract_sublevel.py 'sublevels(1).zip'
  git add reference/sublevels/LZ01-Domination-2026-12-08.nbt
  ```

The extracted file is a Sable sublevel NBT compound, not a Create structure schematic or a complete world archive; no claim of direct schematic import is made. The region contained an obsolete copy of the active record: use the header's record index 1 (sector 33), not the first gzip signature. Only the active ship record is extracted, not other sublevels. The NBT does not prove assembled rotor blade dimensions.

Verified change from the original archive: `down_6` became `aft_0` at offset (0, 7, -33), facing north rather than down. All 18 other radar positions/facings and all 12 bearing positions/facings match. No independent physical flight test.
