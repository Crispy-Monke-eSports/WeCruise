# Physical feedback, authority and bounded computation

Review of the changes addressing the 16 open issues on baseline
`0baa854a1f83cd5470033f4557458c0092a07de5`.
This is an implementation review, not a declaration that the issues are closed.

## Architectural decisions

| Decision | Reason and trade-off |
| --- | --- |
| Keep Core as the single flight authority and Engine/Gateway as the only hardware write path. | Physical measurements constrain the existing regulator and allocator; a second controller or safety owner would create competing leases, ambiguous HOLD and duplicate state. |
| Separate a proposed regulator state from its committed state. | A yield can revoke a lease or leave a partial motor batch. A proposed integral/ramp must not be treated as applied. On abort retain the last committed attitude state when lift is known, invalidate diagnostics and reconcile drive state with acknowledged commands. |
| Give the kinetic allocator a shared measured budget and keep actual bearing feedback separate from RSC input speed. | T1 is a speed controller, not an independent power source. Idle topology can be absent, but active unknown topology is not budget evidence. A measured budget may restrict authority; it never replaces reactive overload handling. |
| Extend the current mixer with physical wrench diagnostics and bounded physical coupling, rather than replace all calibrated gains. | The survey provides real lever arms and the log supports relative raw forces. It does not establish a validated absolute acceleration model for every rotor/direction. The calibrated control basis stays in use; the final budget pass may reduce nonessential propulsion to preserve attitude/lift. A fully identified six-axis allocator would need additional model validation. |
| Poll burners individually but shared chamber measurements once per chamber between full checks. | Forty-two actuators share four volumes. Individual target/health checks and periodic full polling remain mandatory. A representative does not establish chamber membership by itself; the surveyed mapping is the starting assumption. |
| Memoize pure numeric geometry only. | The same envelope/local terrain math is repeated. Cache keys are numeric inputs, not authority or mutable sensor objects. Safety decisions, expiry and generations are recomputed. Cache entries are bounded and returned detached. |
| Compress Recorder references only after dequeue. | A dropped producer row must never become a dependency. References are direct, same-stream/same-session, bounded by full checkpoints; readers reject invalid references rather than invent evidence. Critical rows remain independently interpretable. |

## Physical evidence and limits

Source: [survey](../hardware/lz01-domination/2026-12-10/survey.json), the
provided `latest.zip` (SHA-256
`37a00e1215c5c2749e6f2b3ed2dd7d961da09b82f7362fd46101bea4faa6347a`),
recorded on `8f9f7e410f0398130e7b85d1b8145f249f61595d`, not the new build.
The survey identifies eight lift rotors with 84 sails, two mains with 56,
and two T1 rotors with eight. The observed coefficients below are the
absolute raw API thrust divided by absolute bearing rotation, filtered
to rotation > 3 degrees/tick. They are **not acceleration coefficients**.

| Rotor family | First session count / median | Second session count / median |
| --- | ---: | ---: |
| Lift | 1464 / 513.2484718 | 3312 / 513.2484769 |
| Main | 192 / 279.3770852 | 291 / 279.3770844 |
| Side | 4 / 15.0849441 | 2 / 15.0849440 |

Training session `2-1796937625316`; holdout session
`2-1796938773086`. These sessions are from the same recording and repeated
rotor rows are correlated. The tiny side sample cannot validate braking
in both directions. Reproduce the split and report per-family and
per-bearing signed sample coverage/residuals with
`python tools/flight_analysis/fit_rotors.py /path/to/latest.zip`.
No fitting tool writes config or motor commands.

Predicted vs measured force and moment are separate. Measured values are
qualified by rotor completeness/freshness and live COM; force and
moment are in raw API units and API units times blocks. The old
lateral brake ratio 0.2 is replaced by a provisional 0.05 (observed
side/main raw thrust ratio about 0.054); signed braking observations can
lower it, not justify an unmeasured increase.

The main network saved capacity/load are 196608/59872 SU. Live meter
capacity, topology and coherent command revisions are required; saved
values are not live budgets. M/T cost coefficients are provisional
restrictive estimates, not proven upper bounds. The measured budget
reserves idle T1 startup and prioritizes lift over ordinary propulsion;
if the meter/API is unavailable, reactive limits remain.

The geometric middle/end balloon lever ratio is 0.2168123555. In 754
complete historical gas rows the relative middle/end lift-per-volume
ratio was about 0.99986–1.00011 (median 1). The runtime model uses the
geometry times qualified live relative lift and slews to the previous
configured 1/3 coefficient when measurements are inadequate. This is
not an independent measurement of the actual center of buoyancy.

## Traceability

| Issue | Implementation / review |
| --- | --- |
| #9 | Existing allocator: shared-budget lift/attitude priority, residuals, physical T1 yaw coupling; not a new fully identified 6-axis control basis. |
| #13 | Live reserve required before departure; simultaneous lift limits, rotor observations and freshness. Unrevisioned historical/synthetic pose fixtures remain compatible; they are not live authority. |
| #18 | Independent bearing rotation and thrust quality, weak/stalled/missing/stale evidence, grace/dwell, degradation of available braking. |
| #23 | Shared gas diagnostic validity: timestamp, generation, goal and mode; prior committed feedforward retained when fresh diagnostics are unavailable. |
| #27 | Provisional side brake ratio and signed, independently observed counterthrust braking ceilings. |
| #31 | All 12 surveyed rotors, physical wrench model, predicted/observed distinction, offline session split. |
| #33 | Live stressometer and idle T1 reservation, topology/revision checks, reactive fallback and load shedding. |
| #35 | Bounded direct revision references with full checkpoints and backward-compatible reader. |
| #39 | Arrival checks corrected directional clearance instead of uncorrected row clearance. |
| #40 | Accumulate repeated downward samples against their first unchanged anchor; retain source pose/time in replay. |
| #41 | 42 individual target/health reads; four shared chamber representatives in normal cycles; periodic/recovery full checks. |
| #42 | Geometric lever times qualified relative live lift, fallback and slew. |
| #43 | Candidate/commit regulator state and aborted-batch reconciliation. |
| #44 | Measurement start/finish, publication and actuator write timestamps are distinct. |
| #45 | Exact bounded pure geometry cache; no cached permission or lease. |
| #46 | Deadline-based worker waits, parallel chamber measurements and pose-to-motor/decision-to-motor timing. |

## Verification boundary

The Lua and Python suites passed on
`2443f021f8fdac090000cfbae19c931246c86542`
([Actions run](https://github.com/Crispy-Monke-eSports/WeCruise/actions/runs/48685451713)).
Synthetic tests and historical replay do not establish actual flight
performance. No new in-game run, before/after CPU/latency/allocation
benchmark, or independently validated per-direction force/acceleration
fit has been performed. In particular #9/#31/#45/#46 still have
verification or model scope beyond the implementation described above.
Do not infer 20 Hz, a particular saved file size, or new flight
performance from green CI alone. Issue status remains the maintainer's
decision.
