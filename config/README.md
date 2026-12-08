# LZ 01 Domination configuration

These six Lua tables are the canonical sources. No generic ship profiles are introduced.

- hardware: motor IDs, polarity, exact burner zones and bearing groups.
- geometry: radar mounts, reference origin, hull and provisional propeller envelopes.
- calibration: measured reference values and provisional model parameters.
- tuning: unchanged PID/mixer, gas and adaptive parameters.
- limits: safety, RPM, altitude and local correction limits.
- operations: timing, navigation/arrival tolerances and recorder policy.

Run `python3 tools/packaging/sync_config.py` after editing. The generated core/domination_config.lua provides the same flat effective object required by the existing program and older bootloaders. CI checks the generated file and compares all prior configuration values against baseline commit 062fb1d. New policy and geometry fields are additive. No physical values were retuned; actual propeller radii, mapping and model assumptions still need validation in Minecraft.
