# Emergency recovery implementation notes

## core/domination_flight_manager.lua
-- Read-only published view; callers must not mutate it or nested tables.
-- Recording authority is durable, distinct from accepting a flight plan.
-- Prepare on a private copy. Core persists this draft before publication.
-- Watch meaningful progress toward the authorized target, not time in a

## core/domination_blackbox.lua
-- The old format accumulated optional fields while still reporting schema 1.
-- Validate the migrated copy; the disk is not changed until an ordinary
-- durable save. Preserve existing authority only, never infer a new clearance.
-- Older checkpoints contain old-boot monotonic stage timestamps only.
-- CraftOS rejects repeated table identities even when there is no cycle.
-- Checkpoints represent values, not identity. Expand harmless aliases into
-- A newer HOLD can arrive while a peripheral/filesystem operation yields.
-- Leave the existing transaction marker until that revoked state is saved.
-- A full/read-only disk might prevent creating a marker. If possible, invalidate the old
-- checkpoint rather than allowing a stale clearance to be restored after a reboot.

## core/domination_geometry.lua
-- Retain surveyed global hull bounds. Add the confirmed static underside
-- footprint and measured full-block cylinders; never infer interior or mass.
-- pure numerical envelope, keyed by every mutable input, even in replay.
-- world-yaw interval, in each current body radar direction. The continuous
-- sinusoidal extrema are evaluated analytically, not just at endpoints.
-- Separate static column evidence from measured moving rotor envelopes.
-- An empty static column is not unknown if the rotor alone occupies it.
-- A point outside both modeled surfaces still uses conservative fallback.
