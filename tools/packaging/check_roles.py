"""Validate role packages as downloaded by the existing commit-pinned bootloader."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
ROLES = ("core", "bridge", "passenger", "audio")
REQUIRE = re.compile(r"""\brequire\s*\(?\s*['"]((?:domination_|wecruise_)[A-Za-z0-9_]+)['"]""")
NAME = re.compile(r"[A-Za-z0-9_]+\.lua\Z")


def inspect(root=ROOT, syntax=False):
    boot = (root / "boot/wecruise_boot.lua").read_text()
    report = {}
    for role in ROLES:
        match = re.search(r"\b" + role + r"=\{([^}]+)\}", boot)
        if not match:
            raise ValueError(f"No required files for {role}")
        required = {n + ".lua" for n in re.findall(r'"([^"]+)"', match.group(1))}
        entries = list((root / role).iterdir())
        files = {p.name: p for p in entries if p.is_file() and p.suffix == ".lua"}
        if not 0 < len(entries) <= 48 or not required <= files.keys():
            raise ValueError(f"{role}: incomplete or oversized listing")
        total = 0
        modules = {}
        for name, path in sorted(files.items()):
            data = path.read_bytes()
            if not NAME.fullmatch(name) or not 0 < len(data) <= 131072:
                raise ValueError(f"{role}/{name}: invalid package member")
            deps = sorted({n + ".lua" for n in REQUIRE.findall(data.decode("utf-8"))})
            missing = set(deps) - files.keys()
            if missing:
                raise ValueError(f"{role}/{name}: missing local dependencies {sorted(missing)}")
            if syntax:
                subprocess.run(["luac5.3", "-p", str(path)], check=True)
            total += len(data)
            modules[name] = {"size": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                             "literalDependencies": deps}
        if total > 524288:
            raise ValueError(f"{role}: package exceeds bootloader byte budget")
        report[role] = {"files": len(files), "bytes": total, "members": modules}
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--syntax", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    packages = inspect(syntax=args.syntax)
    if args.json:
        print(json.dumps(packages, indent=2))
    else:
        for role, p in packages.items():
            print(f"{role}: {p['files']} Lua files, {p['bytes']} bytes; dependency closure OK")
