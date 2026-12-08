"""Generate flat role modules for backwards-compatible commit packaging."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "src/shared/domination_bus.lua"
HEADER = "-- GENERATED: edit src/shared/domination_bus.lua, then run tools/packaging/sync_bus.py.\n"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    source = SOURCE.read_text(encoding="utf-8")
    marker = "return create\n"
    if not source.endswith(marker):
        raise SystemExit("Shared transport must end with return create")
    mismatches = []
    for role in ("core", "bridge", "passenger", "audio"):
        target = ROOT / role / "domination_bus.lua"
        expected = HEADER + source[:-len(marker)] + f"return create('{role}')\n"
        if args.check:
            if not target.exists() or target.read_text(encoding="utf-8") != expected:
                mismatches.append(str(target.relative_to(ROOT)))
        else:
            target.write_text(expected, encoding="utf-8")
    if mismatches:
        raise SystemExit("Generated transport out of sync: " + ", ".join(mismatches))

if __name__ == "__main__":
    main()
