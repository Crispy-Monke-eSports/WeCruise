# Emergency recovery

Core retains the validated interrupted route or pending plan in the durable checkpoint without active authorization. Confirmed contact emergency, persistent hardware fault, terminal avoidance/search failure or no-progress timeout latches FAULT (Bridge: Nödstoppat). Transient advisory radar uncertainty is not an emergency. `ack_fault` requires healthy systems and moves to HOLD, retaining the interrupted plan. `resume_fault` is the captain's complete departure authorization, including a previously pending plan: replan from current pose, persist and authorize the previous mission without another clearance. Existing automatic flight protections still apply. Exhausted detours are retried; an exhausted site search is re-assessed without automatically extending its prior authorization. `hold` discards the interrupted plan; no automatic restart. Existing order-revision/session fences apply. Stabilization remains active when possible. Recorder controls remain independent.

## Relocated checkpoint comments

 -- No writes for changing coordinates, clock or message alone.
-- independent values, but reject cycles and unsupported table keys.

Confirmed-contact emergency counterthrust stays active only while the live advisory contact check still confirms danger. Clearing the contact never restores route authority. HOLD is the deliberate captain choice, not an automatic terminal flight state.


core/domination_guidance.lua: Guidance owns local departure and en-route goal construction, not authority or actuator writes.

core/domination_performance.lua: Conservative load-dependent envelope; no changes to the calibrated attitude PID.

core/domination_translation.lua: Horizontal demand, stopping-distance speed profile, cruise bias and emergency counter-thrust.
