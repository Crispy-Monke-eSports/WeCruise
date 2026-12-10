# Transport performance recovery

Changes from the review of flights on `8f9f7e4` retain the hard hardware bounds, generation fencing, sea floor, terrain evidence and final arrival clearance.

- Expected idle controllers and missing optional anchors no longer invalidate verified kinetic identity. Legacy saved caps are retained and reprobed instead of blindly erased.
- Direct local arrivals reuse the alignment and terrain assessment. Safe final settling remains authorized even when coarse progress increments cannot be met. Actual stalls still stop.
- Fine hover filters collective and bounds gas lead. Dwell hysteresis retains the inner completion threshold. Gas writes may be revalidated against bounded fresh equivalent intents, never across generations.
- Long trips may select a lower rolling corridor. Protected concurrent climb requires live lift headroom. Verified en-route restart can resume cruise; lost evidence falls back to guarded departure.
- Approach lookahead accounts for descent and braking. Local translation uses signed displacement and velocity margins; larger sub-block corrections may access more RPM above verified clearance. Partial braking cannot poison a global full-authority coefficient.

## In-game acceptance

Repeat both previous routes and a matched free 1,000-block route, using the same geometry, mass, destination and conditions. Compare total time and time per phase, median transport speed, applied motor RPM, observed overload, gas supersessions, recovery episodes, arrival dwell and terminal status. Record restart and obstacle cases separately. Initial targets: sub-block arrival 10–30 s if already aligned and near the requested height; the 716-block route 4–6 min under favorable clearance, no restart. Targets are hypotheses, not measured results. Straight motion now has independent signed fore/aft/port/starboard speed envelopes; an exhausted axis cuts thrust immediately and weaker live limits invalidate the actuator lease. Combined swept-volume authorization beyond the verified maneuvers still requires additional geometry and replay; global collision holds remain for unknown geometry and real stopping violations. The existing cruise lift offload is retained; measured gas lead limiting applies during final arrival. Set dynamicCruiseRolling=false to retain the former distance-limited altitude policy.

Ordinary en-route navigation now publishes the unmodified authorized proposal separately from the protected mission snapshot so fresh radar can re-evaluate rather than inherit old flags. Arrival, recovery, detour and experimental states retain their protected goals. The final rotation can overlap a buffered transit descent while the full swept corridor is observed. No final descent authorization is inferred from this overlap. CI is pinned to Ubuntu 24.04 to avoid the missing Lua compiler seen on the Ubuntu 26.04 runner.
