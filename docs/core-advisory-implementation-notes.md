## Comments relocated from executable Core for installed bootstrap compatibility


## core/domination_test_flight.lua

- All entries are fixed onboard policy, never arbitrary motor orders from Bridge.
- Rebase monotonic timers after a computer reboot. Keep completed results
- Consecutive qualified observations only; smaller windows remain unqualified.
- No raw actuator override is legal here. Verify fresh observations and
- Active destructive pulses deliberately tolerate attitude, low clearance and
- A near-contact reading after a substantial fall is evidence of contact,
- Brake at the attained speed, without an intervening coast or recovery.
- Collective saturation is a useful result of a vertical performance test,
- Repeat an interrupted turn only after safely returning to its original
- Same 6-block displacement relative to the original heading, reverse direction.
- Publish the next target, not a stale climb command, in the new generation.

## core/domination_mixer.lua

- Surveyed physical wrench in plot-local coordinates. Predicted and observed
- Propagate the observed force interval through every acknowledged command

## core/domination_balloons.lua

- Fresh per-chamber raw lift/volume establishes the relative effectiveness
- Pair agreement is essential; individual/partial burner reads must not
- Legacy equal fractional fill baseline; transfer volume from one end to the other.
- Only remove volume when upper headroom is the limiting factor. MID remains unchanged.
- Four longitudinal chambers, two pitch-transfer pairs. The equivalent trim is
- The sum of positive headroom deficits may not exceed budget. Its three
- Exact integer distribution, with at most 1 m3 difference within a chamber.
- Round the four setpoints together so a pitch-only redistribution cannot
- Near departure height, let the fast lift loop correct height and the slow
- Do not trim lift in a direction that would worsen predicted altitude error.
- Slow outer loop: collective lift plus independently allocated pitch trim.
- Integrate the nominal lift request, not the intentionally withheld trim volume.
- Small radar target changes must not bypass the fast loop's acceleration
- Anticipate overshoot even when a full balloon has a long fill/empty time.
- Explicitly timestamped diagnostics that fail qualification may not feed
- Do not command a further gas reduction while sinking inside the floor's braking envelope.
- Slow transfer integrates sustained actual fast pitch effort, not the instantaneous angle.
- A full balloon can only create pitch moment by giving up some lift. Never
- Each transfer pair has its own tracking gate: a slow middle pair must not
- Track allocation limits to avoid accumulating an unreachable differential.
- Do not abruptly rebalance a pre-existing nonuniform fill. Rate limit each chamber
- A common interpolation fraction keeps the commanded total on the line
- Freeze decreases without turning trim redistribution into extra net fill.

## core/domination_mission.lua

- Planning and authorization are separate. A pending destination never becomes a navigation target.
- Use a local maneuver only when fresh full-direction observations already
- Keep horizontal motion inhibited until altitude and reserve are both
- Stay below the reserve check's 0.25 b/s settling boundary. The normal
- Only commit completion after the final actuator safety guard has accepted
- This is a Core navigation estimate, not positioning authority or client math.

## core/domination_vertical.lua

- Command headroom can constrain the old model but can never strengthen it.
- Preserve the mission/clearance; apply the floor to its actuator goal. A submerged
- A recovery overlay cannot survive route revocation or generation change.
- One qualification contract for the live gas worker. Legacy offline fixtures
- Never slew through a newly imposed safety cap. Only acceleration away from zero is limited.
