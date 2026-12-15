# Automatic terrain detour after contact warning

A captain reported a flight interruption in front of a mountain (screenshot, 2026-12-15). The screenshot shows terrain and radar beams, but not the actual fault code or clearance measurements. Code audit found an unconditional latched fault on observed-contact emergency braking, before navigation could initiate the existing terrain detour. The advisory transport admission also waited for emergency braking, consuming the turning reserve. Now ordinary travel starts the detour when fresh forward terrain enters the measured stopping-plus-turning reserve. Fast-loop confirmed terrain contact hands off to the same detour state without changing the route generation or destination; repeated contact does not spend attempts. Emergency counterthrust on actual risk remains active. Stationary terrain detour tries both lateral directions with a live swept-clearance check. Unknown radar or brake evidence during an active detour coasts/revalidates, excluding elapsed missing-evidence time from detour deadlines; the detour-specific watchdog still applies to valid observations. No-progress route watchdog does not independently terminate a bounded detour. Actual unverified passage, exhausted attempts, confirmed hardware faults, ship contacts and precision/test safety rules remain separate. This does not claim global terrain mapping or guaranteed escape from a fully blocked position. New regression tests cover early admission, handoff, repeated contact, and missing evidence. Actual flight verification pending.

## Relocated core/domination_flight_events.lua comments

-- A schema-2 reserve still expects the original planning milestone in
-- a direct flight's checkpoint. It never becomes a playback occurrence.
-- Runtime-only schedule; durable flight milestones are not modified.

## Relocated core/domination_kinetic_calibration.lua comments

-- Read the length-framed identity without treating absent live telemetry
-- Explicitly unknown idle controllers may gain a known identity later.
-- Missing coherent identity freezes upward probing and persistence;
-- A mapping change/invalid file cannot buy a higher limit. Reprobe
-- A reboot during either move uses the previously committed backup.

## Relocated core/domination_arrival.lua comments

-- The source pose of the rays, not merely the latest pose, must also
-- correspond to the final approach. A scan from before a turn cannot
-- Exact static column only for collision evidence. Uncertainty and
-- measured rotor sweep constrain the approved height independently.

## Relocated core/domination_actuators.lua comments

-- Exceptional output must match an exact fixed test-stage command AND
-- A revoked horizontal drive needs a stop even if regular readback or
-- bearings have failed. A present controller and actual target readback
