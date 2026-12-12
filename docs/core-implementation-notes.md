# Core implementation notes relocated for installed bootloader compatibility

The existing bootstrap validates the complete role at 655,360 bytes before installing a newer bootstrap. To preserve direct upgrades, full-line explanatory comments were moved here, without changing executable statements. References below identify source locations at commit af11d445500de2f04f18884b7c68fb1822bad695.

## core/domination_core.lua

**Original lines 34–34**

Audio preference is independent of flight authorization and sensor health.

**Original lines 91–91**

Checkpoint remains independent from the asynchronous Flight Recorder.

**Original lines 96–96**

Do not let another coroutine reuse the transaction files while a write yields.

**Original lines 123–123**

All propulsion commands are written from a single loop. Slow I/O is isolated.

**Original lines 138–138**

Initialize a new checkpoint before accepting orders; do not overwrite unreadable files.

**Original lines 145–145**

Recovery is an overlay: preserve route, flight ID and announcement history until a real fault.

**Original lines 172–172**

An idle propulsion motor no longer trips the loaded-drive watchdog.

**Original lines 236–236**

Compact, non-evicted evidence even when full-rate replay segments rotate.

**Original lines 270–270**

Unclear/held routes do not seek a stale parked pose across a restart.

**Original lines 283–283**

Re-evaluate the braking/holding proposal in the new generation.

**Original lines 308–308**

Main-thread peripheral writes may already have yielded for a tick.

**Original lines 359–359**

The normal row already contains the post-step draft. Retain a

**Original lines 419–419**

The 42 burner reads may yield across several pose/intent revisions.

**Original lines 453–453**

Do not wait for command execution or a modem ACK to fence actuators.

**Original lines 492–492**

Recorder orders never change flight authority, checkpoint or motor goals.

**Original lines 507–507**

Keep the previous revision until the entire order, including persistence,

**Original lines 516–516**

Snapshot history at the toggle so missed muted packets cannot cause replay.

**Original lines 523–523**

HOLD always revokes current authority, even when persistence is broken.

**Original lines 583–583**

Receipt fences hardware through the generation immediately. Publish the

**Original lines 712–712**

Unexpected critical worker faults revoke route authority before retry.

## core/domination_recorder.lua

**Original lines 36–36**

Make a detached JSON-compatible snapshot without following cycles or userdata.

**Original lines 54–54**

Sparse arrays caused by unknown readings are represented as keyed objects.

**Original lines 62–62**

Only remove exact aliases, on the detached record. Each row remains

**Original lines 96–96**

Same-stream revision references are created ONLY by the writer, after

**Original lines 159–159**

Repetitive actuator diagnostics must not consume the bounded reserve

**Original lines 165–165**

Static mount/direction and duplicated hit geometry are reconstructible

**Original lines 182–182**

The large arrival assessment and accumulated test results often match

**Original lines 230–230**

A restart while docked records provenance only, not a new telemetry tail.

**Original lines 255–255**

Commit the captain's stop independently of the asynchronous manifest writer.

**Original lines 335–335**

The temporary file must fit without using checkpoint space. Once the

**Original lines 359–359**

Keep the old recording at its usual path if promotion fails. If the

**Original lines 365–365**

Record the exact values behind a capacity decision. The API reports the

**Original lines 466–466**

A committed manifest is authoritative. Remove only unreferenced detail

**Original lines 480–480**

A new segment begins on a fresh line even after a truncated last write.

**Original lines 488–488**

Never destroy an unrelated latest recording simply because a checkpoint

**Original lines 502–502**

A complete candidate must exist before we touch the sole good recording.

**Original lines 507–507**

Reserve-check failures are retryable, unlike ambiguous partial writes.

**Original lines 522–522**

Rotate only between complete encoded batches. The next batch starts with

**Original lines 580–580**

Preserve bounded provenance at a flight extremum even if its raw

**Original lines 614–614**

Events are written first; storage failure in a later stream cannot lose them.

**Original lines 644–644**

If the previous process stopped during promotion, a complete staged

**Original lines 667–667**

Stop accepting samples once post-flight capture ends, but drain the queue.

## core/domination_collision.lua

**Original lines 18–18**

A reverse request is not actuator permission. Recheck the latest scan and

**Original lines 40–40**

Same swept envelope for navigation, collision and write-lease recheck.

**Original lines 60–60**

Latest snapshot, no automatic climb around a detected obstacle; preserve route.

**Original lines 93–93**

Full cruise seeks the available motor RPM, not a nominal reference

**Original lines 129–129**

Permit a sub-block reverse correction only toward the actual arrival

**Original lines 141–141**

A fixed-heading translation is a swept displacement in every horizontal direction.

**Original lines 228–228**

A curved path is a proposal, never a swept-volume certificate. Require

**Original lines 244–244**

Bound the commanded and residual yaw, including reaction and braking.

**Original lines 290–290**

A heading disagreement with an otherwise clear swept corridor calls

**Original lines 319–319**

Shadow only. Use signed motion and service stopping distance, not

**Original lines 346–346**

A failed precision gate must not cap emergency braking authority.

**Original lines 352–352**

Loss of concurrent horizontal permission is not a vertical collision.

**Original lines 356–356**

Resource loss forbids new curve motion but is not collision evidence.

**Original lines 370–372**

A positive, stationary stand-off restriction is not an exhausted
stopping envelope. Keep all existing motion prohibitions, but avoid
counterthrust when every actual velocity is within the service margin.

**Original lines 395–396**

Missing braking capacity is a real motion prohibition, not evidence
of collision when the entire observed envelope is stationary/clear.

**Original lines 403–406**

Takeoff from a parked low-clearance position is a separate motion
contract: no translation/yaw/descent, verified positive separation,
and independently stoppable ascent. Transport stand-off is not a
collision when the vessel is moving away from the surface.

**Original lines 447–447**

Keep a certified vertical-only reapproach independent of horizontal holds.

**Original lines 451–451**

Independent signed translation envelopes only for observed straight motion.

**Original lines 461–461**

Local translation already proved the full intended displacement and

**Original lines 478–478**

A newer safe measurement may raise the conservative target, but never

## core/domination_sensors.lua

**Original lines 30–30**

Ignore implausible native disagreement; pose remains independent fallback.

**Original lines 40–40**

Pressure is sampled by its own slow worker, not by the attitude loop.

**Original lines 44–44**

Retain the native position from getLogicalPose, as in the working preflight.

**Original lines 57–57**

Read mass and tensor in the slow worker; never call physics peripherals in the 20 Hz allocator.

**Original lines 71–71**

Only bridge one short, aligned, lower derivative disagreement after a

**Original lines 119–119**

Never derive a rate across a failed pose read. Native unit calibration is retained.

**Original lines 124–124**

Independent physics observation, without assuming that COM and pose

**Original lines 142–142**

Select CFC only when current physical reference point, units and frame

**Original lines 173–173**

Compare each component independently. A vector-magnitude tolerance

## core/domination_translation.lua

**Original lines 55–55**

Seek the maximum currently permitted RPM whenever there is sufficient

**Original lines 62–62**

Retain learned drag compensation during small target changes; release

**Original lines 72–72**

Follow the forward tangent, not a lateral shortcut to the lookahead.

**Original lines 87–87**

Translation during alignment uses the strict warning thresholds and

**Original lines 96–96**

T1 has its own budget: the longitudinal precision ramp must not cap

**Original lines 104–104**

Ordinary drag compensation preserves speed without demanding a large

**Original lines 112–112**

PI drag compensation: preserve the steady-state RPM across the target

**Original lines 115–115**

Replace, do not add to, the fallback PI bias when the calibrated

**Original lines 131–131**

Full allowed thrust outside the transition band, smoothly reduced

**Original lines 136–136**

Only the explicit experimental acceleration goal requests a step to

**Original lines 160–160**

Isolated tests show asymmetric lateral drag. Use only a fraction of

**Original lines 178–178**

Use the same signed stopping demand for local/approach motion on each

**Original lines 194–194**

Active counter-thrust, not merely cutting the motors. Oppose the

**Original lines 202–203**

Soft speed targets reduce RPM at the existing fall rate. Actual hard
limits still cut forward thrust immediately; no slew through safety.

**Original lines 209–209**

Do not slew through an already exhausted directional speed envelope.

**Original lines 221–221**

Do not spend ~11 seconds slewing from zero to maximum counter-thrust.

**Original lines 226–226**

Never keep driving an already overspeed lateral axis while slewing

**Original lines 232–232**

Revoke high lateral authority in the same tick when entering a lower

## core/domination_guidance.lua

**Original lines 39–39**

Select a lower rolling-corridor altitude only from a complete, fresh radar

**Original lines 45–45**

Project the destination onto the currently observed body axes; require

**Original lines 84–84**

Plan once from a live pose to the operator's final position AND heading.

**Original lines 93–93**

Observed contacts can only RAISE a planned height. Sample the local

**Original lines 133–133**

A tracking error is not itself collision evidence. Service braking

**Original lines 150–150**

A reserve gap is an execution constraint, not a geometric failure.

**Original lines 217–217**

Replan from actual position, course and speed while still moving.

**Original lines 243–243**

Correct drift while there is still room, before the tracking abort band.

**Original lines 322–322**

Keep the heading fixed; choose only an independently guarded short

**Original lines 367–367**

If the local exit remains blocked at settled cruise height, release the

**Original lines 402–402**

Accelerate in the established curve after vertical settling, not only

**Original lines 431–432**

A failed concurrent turn/translation is not permission to freeze
the climb. Revalidate a separate vertical-only goal from this pose.

**Original lines 455–455**

Sea-floor arrival is evaluated by absolute height, not the distance to the seabed.

**Original lines 464–464**

Small parked deviations are handled without relaunching the route.

**Original lines 472–472**

No reverse/cruise/realignment state can re-enter flight after arrival.

**Original lines 491–491**

Hold the departure heading and XZ until the full vertical climb has settled.

**Original lines 505–505**

Physical settling and reserve qualification are independent evidence.

**Original lines 536–536**

Start turning while still climbing, only after the swept hull has

**Original lines 547–547**

Do not turn back toward the old heading on a transient lost corridor.

**Original lines 590–590**

Capture an almost-complete approach in the terminal body frame, not

**Original lines 595–595**

Stabilize final heading before retrying translation, not a new route.

**Original lines 602–602**

For a short overshoot behind the bow at cruise height, preserve heading

**Original lines 624–624**

If reverse is unsuitable at cruise altitude and the destination is

**Original lines 639–639**

Already aligned departure can start without an unnecessary stationary dwell.

**Original lines 672–672**

A committed transit altitude is not itself a descent request. Keep

**Original lines 677–677**

Never lower a committed straight transit altitude on a new ray.

**Original lines 704–704**

With no qualified descent, keep the target and forbid a new sink.

**Original lines 709–709**

Do not turn toward final docking heading during horizontal approach.

## core/domination_performance.lua

**Original lines 14–14**

Estimate only spare propeller command authority, not total buoyancy or

**Original lines 30–30**

Fail closed unless the complete snapshot below explicitly establishes

**Original lines 39–39**

A fresh signed observation of all eight lift bearings is mandatory.

**Original lines 154–154**

Headroom is pressure/mass-normalized command authority, not measured

**Original lines 197–197**

Reduce the physical yaw envelope if the shared main-drive authority is

**Original lines 209–209**

Shared route accounting. Estimates rank local choices, not permissions.

**Original lines 267–267**

Accept only paired, reviewed altitude bands for this installation. A single

**Original lines 313–313**

Preserve the existing conservative choice for unpaired conditions.

**Original lines 331–331**

Ignore tiny predicted wins within the existing settle tolerance.

**Original lines 357–357**

A live explicit speed envelope is part of the current route cost.

**Original lines 373–373**

Do not count down against the clock when the vessel is stationary.

**Original lines 393–393**

One evidence dwell for normal flight and experiment setup. A verified

**Original lines 412–412**

Compare independently sampled telemetry against the evaluation clock, not the earlier pose timestamp.

**Original lines 458–458**

Bounded observations of one Domination, not an extra control authority.

**Original lines 516–516**

Poor or absent response stays relevant until explicit service/reboot.

**Original lines 547–547**

Partial service braking cannot calibrate full available braking.

**Original lines 555–555**

Signed lateral braking requires actual counter-thrust from a fresh

**Original lines 605–605**

Separate actuator capability from route geometry. No hardware writes or

**Original lines 607–607**

V2 independent signed-axis observation. This describes stand-off and

**Original lines 636–636**

Only explicitly identified timing gaps avoid counting as a physical

**Original lines 641–641**

Execution state owns temporary resource loss, not the route. An evidence

**Original lines 658–658**

A contradiction during a timing pause is a new physical incident.

**Original lines 668–668**

Do not switch control regimes while still moving, and never admit a

## core/domination_engine.lua

**Original lines 25–25**

Sole V2 command journal; invalidate cached intervals on both write edges.

**Original lines 27–27**

Optional identities disappear on an unloaded RSC. Keep the last definite

**Original lines 30–30**

The cap is learned per actuator group, with symmetric lift/main allocation.

**Original lines 95–95**

For an unverified stopped drive retry at the next health sample, not on

**Original lines 130–130**

T1 is a surveyed idle controller. A main/lift source that failed

**Original lines 149–149**

Poll target AND network state. RSC getSpeed is network RPM, not actual propeller RPM.

**Original lines 168–168**

Revision capture and health policy stay here; raw reads belong to HAL.

**Original lines 200–200**

Never infer propeller RPM from RSC network speed. An idle/transitioning motor may have no source.

**Original lines 214–214**

Readback/polling faults revoke ordinary allocation, not reachability

**Original lines 272–272**

Recalculate against the live journal, not just the published revision.

**Original lines 299–299**

Rotor evidence can change independently of the RSC health revision.

**Original lines 386–386**

Observe before issuing a new command, against the independently read

**Original lines 400–400**

Persist the compact qualified model input once, not the live journal

**Original lines 405–405**

Same existing command path and order: diagnostics never touch hardware.

**Original lines 423–423**

The candidate integrators never become authoritative on an incomplete batch.

**Original lines 427–427**

Preserve previously committed hover/attitude trim through an aborted

**Original lines 432–432**

A yielding write cannot be cancelled. Correct the propulsion motors at

**Original lines 443–443**

Project already-observed control/health into a small display contract.

**Original lines 469–469**

Separate slow hardware sampling, one reading per known chamber for volume accounting.

**Original lines 493–493**

Forecast under a fixed hypothetical command. Do not equate the target

**Original lines 500–500**

Per-device health/target every cycle; shared chamber values once per

**Original lines 535–535**

A failed/missing representative does not fabricate chamber data. Try

**Original lines 564–564**

Validate exact mapped burner names and surveyed chamber capacities.

**Original lines 610–610**

Use the surveyed controller minimum for every path, including fill-only.

## core/domination_sensors.lua (long-trip update)

- Some Sable versions expose per-tick deltas, others physical rates.
- Try the exact preflight pattern once, in this slow worker only.
- A physics tick can be delivered late: one short derivative is low, the
- next is high. Qualify an isolated high derivative only when the calibrated
- native observation, the longer window AND the adjacent two-interval
- displacement agree, with a recent independent agreement anchor. Keep raw
- rates in telemetry; never discard an uncorroborated or sustained rate.
- q_new * conj(q_old): world rotation, not Euler differences.
- Independent safety envelope: take the outward component of every
- Native pose and slow physics reads can finish on different ticks.

## core/domination_collision.lua (long-trip update)

- A moving ship has unknown relative velocity: never use the more
- Detour preparation room is relevant to observed terrain, not the
- The signed axis speed caps above replace a forward-only cap.
- Do not permit a commanded search to coast past its authorized disk.
- Straight climb's reserve-dependent speed is a soft reduction, not a
- reason to emergency-stop. All signed physical margins still apply.
- Invert the same live sweep constraints before they become a hard stop.
- Keep the physical guard below unchanged. A five-block planning reserve
- and comfort deceleration act on the reference, not the emergency cap.
- Revalidate vertical profile independently of the tangent.
- A blocked planned sweep is not proof of an imminent collision.
- A future planned sweep is not an imminent collision. Only a clear,
- near-straight static corridor with a verified service stopping margin
- may use ordinary braking; unknown evidence, actual yaw, dynamic contacts
- and exhausted physical margins keep the original emergency protection.

## core/domination_translation.lua (long-trip update)

- In normal cruise solve v*delay+v^2/(2*a)<=distance directly.
- A normal forward voyage uses drag/zero thrust for speed reductions.
- Never replace the independently qualified stopping envelope with an
- assumed passive deceleration. Explicit tests and precision modes keep
- their original response. A conservative comfort target gives coasting
- room before the hard destination/radar envelope is reached.
- A live speed limit is not merely a tuning target. Remove forward
- Normal speed changes use reduced forward power, then zero thrust.
- Only use active service counter-thrust if the live physical stopping
- envelope is being approached/exceeded, rather than a comfort target.

## core/domination_safety.lua (long-trip update)

- Never trust a marker on an incoming goal. Only Core's current authorized
- A campaign label is not an actuator override. Only a live, authorized
- The first sample has no verified velocity; never command counterthrust
- An unavailable V2 interval removes ordinary movement authority. Keep
- the independent stabilization/recovery and braking path; this is not
- a switch to an older controller.
- Recheck the lease at each actuator write. A newer radar scan can invalidate
- Intentional crash pulses are not collision-limited. Pose freshness,
- Small changes far outside current motion cannot exhaust the
- Gas authority is isolated from propulsion and is fill-only. A failed
- Reconciliation itself cannot grant fill authority. Require a live
- Recovery gas has no navigation intent; Core's generation lease and
- A yielding peripheral batch may cross an intent renewal. A NEW fresh
- Recheck after each yield: a fill plan from just before the threshold
- Only actual arrest, not ordinary authorized sinking, can override
- Revoke a materially changed vertical target before expiry as well.
- Do not keep descending toward a superseded lower target.
- Compare the physical lower bound, not a slightly different buffered

## core/domination_recorder.lua (long-trip update)

- Keep enough room to stage the next recording before releasing this one.
- Locally selected commit, never the current remote main.
- The old marker belongs to a different, already stopped recording.
- JSON object key order is not a property of the recorded values.
- Keep metadata in the manifest even if event flushing fails.
- Best effort once per pause, not a write on every low-space tick.

## core/domination_guidance.lua (long-trip update)

- The local leg includes a final swept turn, so use the full turn
- Pause altitude is independent of the planned transit height.
- REALIGN may be unable to turn even when the ship is stationary and
- Use the same path geometry and regulator as arrival, but join the
- Admission may precede the first fresh radar scan. Reconsider a
- REALIGN is departure/reacquisition, distinct from arrival ALIGN.
- Drift outside the certified local maneuver: reacquire normally.
- The curve is now planned at cruise speed, before any braking.

## core/domination_performance.lua (advisory transit)

- The setpoint may have fallen while the rotor is still spinning.
- Only an already qualified V2 interval may be retained, and never
- Project existing reactive/predictive actuator limits, with no new
- Forecast only this braking axis. Other axes retain their charged
- Straight concurrent climb only: more observed lift headroom permits
- more speed, but never overrides the live radar or kinetic allocator.
- Navigation estimate only; not evidence of available emergency authority.
- One horizontal braking envelope. The physical coefficient is an
- After ten seconds of uninterrupted fresh tracking, subsequent

## core/domination_collision.lua (advisory transit)

- In Minecraft transport, an absent/no-return beam is not a contact.
- Only a fresh actual hit in the swept direction can request counterthrust.
- An observed contact within the actual stopping corridor, not an
- unavailable model or a distant planned sweep, warrants braking.

## core/domination_control.lua (advisory transit)

- Intentional reverse requires fresh actuator-level permission. Otherwise
- negative forward thrust remains braking only, including below cruise.
- T1 may cover the protected yaw-rate loop's outstanding demand while
- the differential output ramps. The main moment is never traded out.
- Reserve positive forward force only in a live, normally tracking
- curve. Severe heading error, actual braking, degraded drive or loss
- of the safety corridor always restore the original priority.
- Each integrator can unwind independently. Freeze only increments
- trying to push farther into an unfulfilled axis; use realized output
- after integer commands, outages and measured network constraints.

## core/domination_avoidance.lua (advisory transit)

- Reacquire stationary, continuously valid clearance after an interruption.
- Never resume a turn or a leg just because a single scan becomes available.
- The original episode/turn deadlines and attempt count still apply.
- If the original obstruction went away before any turn, return to mission logic.
- Do not turn while coasting; stop and settle first, even near a waypoint.
