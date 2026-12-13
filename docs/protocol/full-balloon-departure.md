# Full-balloon departure policy

Normal departures (excluding local precision relocation and measurement campaigns) command all surveyed balloon chambers to their capacities, without requiring the old dynamic Y115/Y185 target. Chamber volume must be freshly measured within one unit of each chamber capacity; a 98% aggregate or a burner target alone is not enough. Once full and safely clear of the ground, ordinary cruise/heading regulation takes over immediately; there is no altitude/collective dwell. Natural continued ascent is allowed and the coarse cruise reference tracks it. Full chamber targets are maintained until an approach/descent is planned, subject to roof/absolute ceiling clearance and ordinary hardware protection. Actual equilibrium altitude is not inferred solely from filling percentage; the ship may still be ascending. The existing per-burner rate limiter and write leases remain active. Local corrections and calibrated test profiles retain their previous altitude policies. Real integration tests with fixed-height mock gas are explicitly configured for the legacy mode, with a separate full-balloon regression using measured chamber volumes. No live flight has verified this mode. The preceding checkpoint regression compared decimal values for exact equality after Lua text serialization; tolerance corrected.

## Relocated core/domination_config.lua comments

-- Signed motor effectiveness multipliers. Keep the unmeasured directions
-- at the symmetric baseline until repeatable +/- RPM trials identify them.
-- Optional surveyed stressometers keyed by the exact read-back network ID.
-- A row needs name and measured impact (stress units/target RPM) per motor.
-- The RSC alone does not provide verified stress/capacity numbers.
-- Surveyed main network. Live meter identity/values are required; provisional
-- impact bounds can only restrict existing caps, never grant new power.

## Relocated core/domination_mission.lua comments

-- Reacquire an already authorized route with a fresh pose and radar.
-- Restore a buffered transit approach only after fresh geometry proves
-- A verified en-route restart need not repeat takeoff. Lost evidence
-- Same existing one-block reapproach threshold, not a new flight.
-- A low-route candidate is not a map. If live forward terrain blocks
-- Ordinary flight always shares one fast vertical reference and slow
-- Keep mission completion separate from current station-keeping health.
-- A verified arrival at the test base is an intermediate waypoint.
-- The prior arrival goal belongs to the old generation. Publish only
-- An alternate site or nonstandard arrival is not the fixed test area.

## Relocated core/domination_balloons.lua comments

-- Geometry and effective buoyancy calibration are different quantities.
-- The fast lift motors control velocity. Avoid pumping hundreds of
-- Average collective only in the fine regime; reset on entry from a
-- Limit fine-hover target lead while the measured buoyancy catches up.
-- Reinflate before the altitude target is reached. A high collective or
-- The observed volume follows the target slowly. During final descent
-- With measured fast lift in reserve, arresting a mild sink can cancel
-- Fast lift motors own velocity. Gas is slow collective offload during
-- Do not unload lift when already sinking faster than the shared
-- Cancel negative offload and pending vent demand; support unmet lift.
-- Mild arrest cancels outstanding venting first. Add new buoyancy

## Relocated core/domination_flight_manager.lua comments

-- A durable accepted route remains authorized; boot recovery fences
-- Only contiguous observations count. Time in another leg, sensor
-- Near a verified arrival, position/heading/height cannot improve by

## Relocated core/domination_engine.lua comments

-- Missing budget is a loss of prediction, not observed overload.
-- A newly published V2 budget may restrict an in-flight batch even
-- Real health publications always have a meter collection (possibly
-- A new epoch can preserve exactly the same projected capability.

## Relocated core/domination_vertical.lua comments

-- The live approved height covers both the requested center clearance
-- If a fresh safe bound is above us, allow a slow corrective climb,
-- Alignment/repositioning can need the exact same clearance restoration
-- One fill guard for the planner, per-burner write path and live lease.
-- A no-return is only a lower bound if the radar's range is known.
-- Keep the documented cruise-independent hard cap. Use measured ascent
-- A brief rate excursion with near-level attitude and abundant observed
-- Use the ordinary regulator for reacquisition, not a second controller.
-- A mild overspeed well clear of the landing surface needs braking, not
-- Mild transit overspeed is a vertical brake, not a new destination or
-- Only use the gentler response during a still-authorized descent with
-- A radar hold may rewrite the actuator target to the present position.
-- Slow smoothly toward the buffered transit altitude. The fourth return
-- A single committed fast-loop reference. Jerk-limited acceleration away

## Relocated core/domination_throttle.lua comments

-- Cruise envelope: one learning update per incident, not per recovery tick.
-- Only a protected alignment maneuver receives relaxed transient attitude
-- thresholds. Cruise and precision/arrival hold retain their existing limits.
-- Immediately stop increasing thrust, even if the envelope was well ahead of actual RPM.
-- Capture the loaded command at the start; never learn from the decelerating command.
-- Precision and braking do not inherit cruise learning. Hard faults still win.
