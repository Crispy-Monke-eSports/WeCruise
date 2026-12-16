# Core source annotations (bootloader compatibility)

The deployed bootstrap accepts at most 640 KiB (655360 bytes) of Lua per role. This release moves explanatory comments out of the installed Core package without changing any executable Lua or source line numbers. The original comments below remain available alongside their source locations. Do not remove the legacy size guard until the installed bootstraps have migrated.


## `core/domination_actuators.lua`

Lines 1–3:

```lua
-- Exclusive boundary for flight-critical motor and burner writes.
-- The caller owns controller policy. This gateway enforces physical target
-- bounds and a caller-supplied generation/freshness lease at write time.
```

Lines 32–32:

```lua
-- are separate facts: writing zero alone is not verified zero.
```


## `core/domination_approach_path.lua`

Lines 1–1:

```lua
-- Bounded-curvature, forward-only terminal path in X/Z. Pure geometry:
```

Lines 10–10:

```lua
-- All six Dubins words. Angles use ordinary mathematical orientation,
```

Lines 37–37:

```lua
  -- Endpoint verification catches degenerate or numerically unstable words.
```

Lines 61–61:

```lua
-- Quintic Hermite transitions match position, tangent AND curvature
```


## `core/domination_arrival.lua`

Lines 1–3:

```lua
-- Arrival assessment for LZ01. Central radar defines the order; all other
-- observations constrain feasibility. A SAFE result covers observed rays and
-- the configured conservative envelope, not unobserved volume.
```

Lines 42–42:

```lua
 -- establish a collision at the destination heading.
```


## `core/domination_arrival_guidance.lua`

Lines 1–2:

```lua
-- Arrival sequencing: assessment, reapproach, descent permission and completion dwell.
-- Mission state is owned by Flight Manager; this module mutates only its supplied draft.
```


## `core/domination_attitude.lua`

Lines 1–1:

```lua
-- Attitude demand and trim; mutable state belongs to the controller instance.
```

Lines 20–20:

```lua
 -- q^-1 * desired level heading: local shortest-path quaternion error.
```


## `core/domination_avoidance.lua`

Lines 1–2:

```lua
-- Bounded local detours using only Domination's existing fixed radar groups.
-- No claimed free volume, no reverse search, no change to the authorized destination.
```


## `core/domination_blackbox.lua`

The original header remains in the runtime source. `wecruise-checkpoint-readable` and `wecruise-checkpoint-write` are machine-readable release metadata used by the bootstrap; never strip them or move them into documentation.

## `core/domination_collision.lua`

Lines 1–2:

```lua
-- Collision policy over the latest observed environment and braking envelope.
-- Extended implementation notes: docs/core-implementation-notes.md.
```

Lines 6–6:

```lua
-- A low-clearance exception only for bounded final-position corrections.
```


## `core/domination_communication.lua`

Lines 1–2:

```lua
-- Communication gateway: validates, fences, queues and acknowledges orders.
-- The flight manager alone applies logical effects. Network sends are external.
```

Lines 76–76:

```lua
 -- replace a newer one. A restarted bridge starts at sequence one.
```


## `core/domination_core.lua`

Lines 1–2:

```lua
-- Only Core writes propulsion and burner targets.
-- Extended implementation notes: docs/core-implementation-notes.md.
```

Lines 99–99:

```lua
 -- Never overwrite a staged approval with an unrelated checkpoint.
```

Lines 164–164:

```lua
-- Acknowledgement never grants movement authority.
```

Lines 424–424:

```lua
  -- Once, without sleeping or reusing the revoked intent. A second
```


## `core/domination_engine.lua`

Lines 1–2:

```lua
-- Hardware boundary: only the flight coroutine writes motors, only the gas coroutine writes burners.
-- Extended implementation notes: docs/core-implementation-notes.md.
```

Lines 551–551:

```lua
 -- Count each surveyed chamber once, not once per burner.
```


## `core/domination_environment.lua`

Lines 1–2:

```lua
-- Pure radar environment projection and observed-clearance model.
-- Inputs are detached driver rows and the associated pose; no peripheral I/O.
```

Lines 20–20:

```lua
  -- A read returns a cached beam. The source tick is not exported by
```

Lines 66–66:

```lua
-- ray segments, never a voxel/volume clearance certificate.
```

Lines 92–92:

```lua
    -- endpoint. Unknown readings never imply a free segment.
```

Lines 159–159:

```lua
-- Downward radar may see the seabed rather than the water surface.
```


## `core/domination_estimator.lua`

Lines 1–2:

```lua
-- State Estimator: independent acquisition stamps and atomic composite views.
-- Native position is borrowed read-only for the existing pressure driver.
```

Lines 33–33:

```lua
-- with the newer pose manufactured a moving ground surface.
```

Lines 59–59:

```lua
  -- Retain the original downward source; fresh side and roof contacts
```

Lines 79–80:

```lua
-- Current pose projection of retained observations, not a new scan.
-- Nested tables in published views are read-only by contract.
```


## `core/domination_flight_events.lua`

Lines 1–2:

```lua
-- Ordered announcement names are both durable milestones and sound keys.
-- Ordinal within a flight identifies each playback occurrence.
```

Lines 37–38:

```lua
-- Metadata only, derived from the supplied local DFPWM assets.
-- Never bundle or download the actual music or speech in WeCruise.
```


## `core/domination_flight_manager.lua`

Lines 1–1:

```lua
-- Flight Manager: owns mission, authority, generation and NavigationIntent.
```

Lines 54–54:

```lua
-- Manual thrust is volatile; the approved mission and its checkpoint are unchanged.
```


## `core/domination_geometry.lua`

Lines 1–2:

```lua
-- LZ 01 confirmed underside and independently measured rotor swept envelopes.
-- Rotation point and world pose are not the radar's physical mounting point.
```

Lines 56–56:

```lua
-- unobserved volume is free.
```

Lines 116–116:

```lua
-- Lowest point of a signed full-block swept cylinder intersecting a
```


## `core/domination_hardware.lua`

Lines 1–3:

```lua
-- Read-only HAL for the seven rotation controllers, bearings and 42 burners.
-- No actuator writes or health/mission decisions. The caller owns timestamps
-- around the complete device/revision observation and partial row on error.
```

Lines 89–89:

```lua
 -- caller-side policy callback and receives no peripheral handle.
```


## `core/domination_kinetic.lua`

Lines 1–1:

```lua
-- Optional predictive stress budget for a surveyed, measured network.
```

Lines 5–5:

```lua
-- Parallel writes cannot spend a pending reduction. Check the peak of
```

Lines 96–96:

```lua
    -- No credit for pending decreases: writes run in parallel.
```


## `core/domination_kinetic_calibration.lua`

Lines 1–1:

```lua
-- Best-effort calibration only. This file never carries mission authority.
```

Lines 62–62:

```lua
-- or an omitted optional anchor on the SAME observed network.
```

Lines 81–81:

```lua
-- Known network IDs and configuration must still match.
```

Lines 194–194:

```lua
    -- Do not overwrite a validated backup with the corrupt primary.
```


## `core/domination_mixer.lua`

Lines 1–1:

```lua
-- Pure lift force conversion and actuator allocation.
```

Lines 210–210:

```lua
-- V2 sole allocation path. All seven commands share the same wrench
```

Lines 235–235:

```lua
-- Project the inverse wrench onto the common lift feasible set. A
```

Lines 367–367:

```lua
 -- Most healthy allocations fit the measured budget without another
```

Lines 432–432:

```lua
 -- For a shared uncertain offset, the difference of two squared
```


## `core/domination_replay_context.lua`

Lines 1–2:

```lua
-- Compact input provenance for offline replay. These are observations only,
-- never a persisted clearance or an input to live safety authority.
```

Lines 11–11:

```lua
-- This is the gateway result, not motor readback. The safety decision,
```

Lines 35–35:

```lua
-- Gas planning consumes aggregate chamber observations, not the 42 raw
```


## `core/domination_safety.lua`

Lines 1–1:

```lua
-- Safety Supervisor: evaluates current observations and expiring navigation
```

Lines 107–107:

```lua
 -- Only a generation-fenced, explicitly authorized manual goal bypasses horizontal radar limits.
```

Lines 176–176:

```lua
  -- Radar revisions may still revoke vertical authority, but not manual longitudinal thrust.
```


## `core/domination_site_search.lua`

Lines 1–2:

```lua
-- Bounded, deterministic alternative-site search. Pure except injected clock.
-- The original clearance/heading stay fixed. No terrain map is fabricated.
```

Lines 78–78:

```lua
  -- but does not consume an otherwise valid selected candidate.
```

Lines 109–109:

```lua
  -- adequate attitude/collective reserve before translation.
```


## `core/domination_state.lua`

Lines 1–2:

```lua
-- Owned state values. Writers publish whole tables; readers treat published
-- views as read-only. copy() is used at legacy mutating-module boundaries.
```


## `core/domination_vertical.lua`

Lines 1–1:

```lua
-- Common vertical target for mission, fast gyro and slow gas regulator.
```

Lines 3–3:

```lua
-- The floor is independent of the downward radar's terrain return.
```

Lines 8–8:

```lua
-- One stopping model for sea floor, arrival and gas planning. Actual
```

Lines 96–96:

```lua
  -- Include the same reaction delay used by the sea-floor guard.
```

Lines 164–164:

```lua
 -- An arrest-only correction may rejoin a live, safely stoppable
```

Lines 203–203:

```lua
-- Shared deficit policy for gas planning and the live write lease.
```


## `core/domination_yaw.lua`

Lines 1–1:

```lua
-- Heading rate loop and anti-windup; differential yaw is mixed by the coordinator.
```

Lines 7–7:

```lua
 -- Heading hold is active even in standby, independent of translation.
```

Lines 48–48:

```lua
  -- Do not keep turning into an opposite heading error near capture.
```

Lines 62–64:

```lua
 -- Full-power T1 produces about 1.36 deg/s steady yaw versus roughly
 -- 7 deg/s from full differential mains. This is not a torque
 -- measurement; start with a conservative local-only coefficient.
```
