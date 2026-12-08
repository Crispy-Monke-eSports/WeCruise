"""Generate one flat effective configuration for existing role bootloaders."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SECTIONS = ("hardware", "geometry", "calibration", "tuning", "limits", "operations")
HEADER = "-- GENERATED from config/*.lua by tools/packaging/sync_config.py. Do not edit here.\n"
FOOTER = "\n}\nlocal C={}\nfor _,section in ipairs(sections) do\n for k,v in pairs(section) do assert(C[k]==nil,'Duplicate configuration key '..k);C[k]=v end\nend\nreturn C\n"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    pieces = []
    for name in SECTIONS:
        source = (ROOT / "config" / f"{name}.lua").read_text(encoding="utf-8")
        if not source.startswith("return {\n") or not source.endswith("\n}\n"):
            raise SystemExit(f"Invalid table format: {name}")
        pieces.append(f" -- {name}\n {{\n" + source[len("return {\n"):-len("\n}\n")] + "\n },")
    generated = HEADER + "local sections={\n" + "\n".join(pieces) + FOOTER
    path = ROOT / "core/domination_config.lua"
    if args.check:
        if path.read_text(encoding="utf-8") != generated:
            raise SystemExit("Generated effective configuration out of sync")
    else:
        path.write_text(generated, encoding="utf-8")

if __name__ == "__main__":
    main()
