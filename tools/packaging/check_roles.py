"""Validate current commit-pinned role packages and the old bootstrap bridge."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
ROLE_BYTE_LIMIT = 1024 * 1024
ROLES = ("core", "bridge", "passenger", "audio")
REQUIRE = re.compile(r"""\brequire\s*\(?\s*['"]((?:domination_|wecruise_)[A-Za-z0-9_]+)['"]""")
NAME = re.compile(r"[A-Za-z0-9_]+\.lua\Z")
BUS = "domination_bus.lua"
AUDIO_SHARED = {"domination_audio_service.lua", "domination_audio_events.lua", "domination_audio_player.lua"}
BRIDGE_ALIAS = "domination_bridge_view.lua"
LEGACY_BUS_HEADER = "-- Compatibility copy for bootstrap revisions 1–3; the current installer uses src/shared/domination_bus.lua.\n"
# Revision 1–3 fetch their next bootstrap only after installing a role.
# Do not remove these old required members until installed machines have
# migrated. The current bootstrap fetches the shared bus, not these copies.
LEGACY = {
    "core": {BUS, "domination_core.lua", *(f"domination_{n}.lua" for n in (
        "avoidance", "balloons", "blackbox", "config", "control", "engine",
        "math", "mission", "performance", "radar", "sensors", "vertical"))},
    "bridge": {BUS, "domination_bridge.lua", "domination_bridge_graphics.lua", BRIDGE_ALIAS},
    "passenger": {BUS, "domination_display.lua", "domination_display_pages.lua"},
    "audio": {BUS, "domination_audio.lua", "domination_audio_events.lua",
              "domination_audio_player.lua", "wecruise_announcement.lua"},
}


def validate_checkpoint_metadata(source):
    """The bootstrap reads these comment declarations as runtime metadata."""
    readable = re.search(r"^-- wecruise-checkpoint-readable: ([0-9]+(?:,[0-9]+)*)$", source, re.M)
    writable = re.search(r"^-- wecruise-checkpoint-write: ([0-9]+)$", source, re.M)
    runtime = re.search(r"local X=\{[^\n}]*\bversion=(\d+)\b", source)
    if not readable or not writable or not runtime:
        raise ValueError("core/domination_blackbox.lua: missing checkpoint schema metadata")
    supported = {int(v) for v in readable.group(1).split(",")}
    written = int(writable.group(1))
    if written not in supported or written != int(runtime.group(1)):
        raise ValueError("core/domination_blackbox.lua: checkpoint metadata does not match runtime schema")


def inspect(root=ROOT, syntax=False):
    validate_checkpoint_metadata((root / "core/domination_blackbox.lua").read_text(encoding="utf-8"))
    boot = (root / "boot/wecruise_boot.lua").read_text()
    if f"local roleByteLimit={ROLE_BYTE_LIMIT}\n" not in boot:
        raise ValueError("Bootloader and packaging byte limits differ")
    report = {}
    shared = root / "src/shared" / BUS
    if not shared.is_file():
        raise ValueError(f"Missing common source: {shared}")
    source = shared.read_text(encoding="utf-8")
    trailer = "return create\n"
    if not source.endswith(trailer):
        raise ValueError(f"{shared}: expected common bus factory")
    for role in ROLES:
        match = re.search(r"\b" + role + r"=\{([^}]+)\}", boot)
        if not match:
            raise ValueError(f"No required files for {role}")
        required = {n + ".lua" for n in re.findall(r'"([^"]+)"', match.group(1))}
        entries = list((root / role).iterdir())
        legacy = {p.name: p for p in entries if p.is_file() and p.suffix == ".lua"}
        if not LEGACY[role] <= legacy.keys():
            missing = sorted(LEGACY[role] - legacy.keys())
            raise ValueError(f"{role}: old bootstrap cannot migrate; missing {missing}")
        legacy_bus = LEGACY_BUS_HEADER + source[:-len(trailer)] + f"return create('{role}')\n"
        if legacy[BUS].read_text(encoding="utf-8") != legacy_bus:
            raise ValueError(f"{role}: temporary legacy bus does not match canonical bus")
        for name, path in legacy.items():
            deps = {n + ".lua" for n in REQUIRE.findall(path.read_text(encoding="utf-8"))}
            if deps - legacy.keys():
                raise ValueError(f"{role}/{name}: old bootstrap missing {sorted(deps - legacy.keys())}")
        # Check both layouts against the current release budget.
        legacy_total = sum(p.stat().st_size for p in legacy.values())
        if legacy_total > ROLE_BYTE_LIMIT:
            raise ValueError(f"{role}: role directory byte budget exceeded: {legacy_total}/{ROLE_BYTE_LIMIT}")
        files = {n: p for n, p in legacy.items() if n not in {BUS, BRIDGE_ALIAS}}
        files[BUS] = shared
        if role in {"audio", "passenger"}:
            for name in AUDIO_SHARED:
                canonical = root / "src/shared" / name
                if name not in legacy or legacy[name].read_bytes() != canonical.read_bytes():
                    raise ValueError(f"{role}/{name}: temporary audio copy differs from canonical source")
                files[name] = canonical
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
        if total > ROLE_BYTE_LIMIT:
            raise ValueError(f"{role}: package exceeds bootloader byte budget: {total}/{ROLE_BYTE_LIMIT}")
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
