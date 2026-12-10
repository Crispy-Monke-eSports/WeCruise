# Transport performance recovery

Changes from the review of flights on `8f9f7e4` retain the hard hardware bounds, generation fencing, sea floor, terrain evidence and final arrival clearance.

- Expected idle controllers and missing optional anchors no longer invalidate verified kinetic identity. Legacy saved caps are retained and reprobed instead of blindly erased.
- Direct local arrivals reuse the alignment and terrain assessment. Safe final settling remains authorized even when coarse progress increments cannot be met. Actual stalls still stop.
- Fine hover filters collective and bounds gas lead. Dwell hysteresis retains the inner completion threshold. Gas writes may be revalidated against bounded fresh equivalent intents, never across generations.
- Long trips may select a lower rolling corridor. Protected concurrent climb requires live lift headroom. Verified en-route restart can resume cruise; lost evidence falls back to guarded departure.
- Approach lookahead accounts for descent and braking. Local translation uses signed displacement and velocity margins; larger sub-block corrections may access more RPM above verified clearance. Partial braking cannot poison a global full-authority coefficient.

## Follow-up regression fixes

Repeated downward ranges retain the original verified source pose and one-second expiry; fresh horizontal and ceiling observations are published independently. The final arrival assessment uses the downward timestamp and source heading as well as current directional evidence. Transit descent authority is revoked on missing geometry even after the turn completes.

Gas leases now reject changed vertical goals before expiration, including recovery fill into a blocked roof. A skipped or pending write cannot advance the outer integrator as if the batch finished. Fine hover requires current matching fast diagnostics. Straight-motion actuator leases evaluate the actual signed wrench rather than invalidating unused directional caps. Safe final settling has a finite extra grace period and must remain vertically stable.

Expected-idle unknown motors are explicit missing fields in persisted kinetic identity. Known active groups can retain caps independently of an initially unobserved T1; the unknown group's upward probe remains fenced until identity is observed. A genuine known topology mismatch remains conservative. Buffered approach altitude is checkpointed and must be revalidated against live geometry after restart; no final descent authorization is restored.

## In-game acceptance

Repeat both previous routes and a matched free 1,000-block route, using the same geometry, mass, destination and conditions. Compare total time and time per phase, median transport speed, applied motor RPM, observed overload, gas supersessions, recovery episodes, arrival dwell and terminal status. Record restart and obstacle cases separately. Initial targets: sub-block arrival 10–30 s if already aligned and near the requested height; the 716-block route 4–6 min under favorable clearance, no restart. Targets are hypotheses, not measured results. Straight motion now has independent signed fore/aft/port/starboard speed envelopes; an exhausted axis cuts thrust immediately and weaker live limits invalidate the actuator lease. Combined swept-volume authorization beyond the verified maneuvers still requires additional geometry and replay; global collision holds remain for unknown geometry and real stopping violations. The existing cruise lift offload is retained; measured gas lead limiting applies during final arrival. Set dynamicCruiseRolling=false to retain the former distance-limited altitude policy.

Ordinary en-route navigation now publishes the unmodified authorized proposal separately from the protected mission snapshot so fresh radar can re-evaluate rather than inherit old flags. Arrival, recovery, detour and experimental states retain their protected goals. The final rotation can overlap a buffered transit descent while the full swept corridor is observed. No final descent authorization is inferred from this overlap. CI is pinned to Ubuntu 24.04 to avoid the missing Lua compiler seen on the Ubuntu 26.04 runner.
