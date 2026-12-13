# Emergency recovery

Core retains the validated interrupted route or pending plan in the durable checkpoint without active authorization. Confirmed contact emergency, persistent hardware fault, terminal avoidance/search failure or no-progress timeout latches FAULT (Bridge: Nödstoppat). Transient advisory radar uncertainty is not an emergency. `ack_fault` requires healthy systems and moves to HOLD, retaining the interrupted plan. `resume_fault` is the captain's complete departure authorization, including a previously pending plan: replan from current pose, persist and authorize the previous mission without another clearance. Existing automatic flight protections still apply. Exhausted detours are retried; an exhausted site search is re-assessed without automatically extending its prior authorization. `hold` discards the interrupted plan; no automatic restart. Existing order-revision/session fences apply. Stabilization remains active when possible. Recorder controls remain independent.

## Relocated checkpoint comments

 -- No writes for changing coordinates, clock or message alone.
-- independent values, but reject cycles and unsupported table keys.

Confirmed-contact emergency counterthrust stays active only while the live advisory contact check still confirms danger. Clearing the contact never restores route authority. HOLD is the deliberate captain choice, not an automatic terminal flight state.


core/domination_guidance.lua: Guidance owns local departure and en-route goal construction, not authority or actuator writes.

core/domination_performance.lua: Conservative load-dependent envelope; no changes to the calibrated attitude PID.

core/domination_translation.lua: Horizontal demand, stopping-distance speed profile, cruise bias and emergency counter-thrust.

Terminal test campaign errors are intercepted by Flight Manager before automatic base return. The failed measurement is journalled separately, while the pre-interruption campaign state remains in the emergency checkpoint. Explicit continue revalidates the interrupted trial; successful test completion may still return automatically. Yaw telemetry fault acknowledgement additionally requires live braking estimate, radar and physics. A legacy checkpoint already in ABORT may only return home after explicit continue.

### Relocated core/domination_test_flight.lua comments

-- A/B comparisons use the same nominal speed and alternating directions.
-- A named follow-up campaign defines the allowed order. The journal only
-- Keep journal ordinals and completed measurements. Restart only the
-- Keep the controlled method's protective envelope (it is what we are
-- Experimental vertical target remains inside the observed corridor.
-- An unreachable altitude is a measured outcome, not a failed mission.

### Relocated core/domination_test_journal.lua comments

-- Identity and provenance are generated once, before the flight checkpoint.
-- No I/O here: the Recorder worker still owns the durable journal writes.
-- Re-enqueue with the original commit/session. The writer deduplicates
-- against committed files, not against the checkpoint's mere presence.
-- Completeness here is only evidence that a comparable trial was recorded.
-- It is not approval of the performance or a source of movement authority.
-- A failed/ambiguous move may have committed; rescan before retrying.

**Telemetry correction:** An unavailable braking/capability prediction or missing measurement input is not a terminal test failure. Protected measurement trials automatically revalidate and retry with their original flight authority; the incomplete attempt is not accepted as a result. The gap does not consume timeout budget. While waiting, the fast guard coasts without counterthrust unless a fresh observed contact independently warrants it. Verified physical faults remain eligible for a latched emergency. Earlier yaw-telemetry fault handling remains readable for old checkpoints only.

### Relocated core/domination_test_flight.lua comments

-- Isolate T1: no main propulsion or differential yaw can mask its
-- No experimental motion has started. Continue only the ordinary
-- A measured overload terminates just the current direct experiment.
-- Incomplete acceleration/braking pairs are not valid measurements.
-- Destructive pulses are deliberately unprotected. Settling is useful
-- Complete the remaining actuator experiments before the deliberate
-- Do not continue a comparison on a different corridor, an unknown
-- Best-effort recovery before the next destructive pulse. The repeat
-- The new stage's exact actuator authority is issued immediately.
-- Transfer ownership of the completed measurements to the result.

### Relocated core/domination_core.lua comments

-- Keep the live regulator's accumulated state; recovery has already
-- Revoke existing leases and fence motion/navigation while durable
