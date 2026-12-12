# Flight V2 physical model

Main contains a single active V2 controller. The previous flight code is archived on `legacy/flight-v1`; the last transitional version is on `legacy/flight-v1-v2-transition`. No alternative legacy allocator, shadow allocation path or old lift/stress estimator remains in the current runtime.

## Evidence and rotor response

Private mod archives and decompiled implementations are excluded. The code implements independently derived engineering relationships. The installed Aeronautics version uses a first-order tick-based rotor response. Domination's surveyed lift/main/side sail counts are 84/56/8. The raw API force is linear in actual rotor angle rate; the gain and lift-bearing signs are supported by all 2,024 retained lift-bearing observations from the private recording. Raw thrust is not applied aerodynamic force or acceleration.

The sole signed six-axis allocation uses surveyed moment arms and a conservative joint kinetic budget. Its lift preview is the same projection used for the final command. Priorities distinguish stabilization, emergency braking, ordinary yaw and qualified curve-forward reserve. With a fresh coherent bearing observation and COM, the active solver may adjust a feasible command against a 20-tick raw-force prediction. This provisional correction is bounded to 2 lift RPM / 4 drive RPM per allocation, cannot create a new command direction, and is only enabled in qualified level curve tracking far from the live speed cap. When evidence is incomplete, the same V2 model uses its steady projection. It does not call another flight controller.

## Independent state estimate

CFC 0.8.5 supplies independent physics-handle velocity through `createfc.getBodyState()`. Linear and angular channels qualify separately using current finite data, mass, time skew, verified point/frame conversion and three consecutive moving agreements with the pose history. COM velocity is transformed to the pose reference point when that position is verified. Incompatible, stale or absent CFC observations do not replace the independently qualified pose/native channels. No CFC impulse methods are used.

## Kinetic capability and safety

The observed meter, immutable command intervals and signed lift bearings qualify ordinary resource authority. The model charges possible increases and does not credit pending decreases. The command journal and its completion edges invalidate the interval cache. A surveyed idle T1 start is accounted for without assuming the rotor is producing thrust. Actual source loss, overload, invalid topology, expiry or unknown write outcomes cannot renew previous authority. The only retention is a previously qualified interval inside its original deadline on bounded journal gaps.

Offline reconstruction of 507 private health observations found 473 qualified by the initial interval rules, 31 with missing retained historical journal entries, and three idle-source transitions. These results are not a new game flight. A separate 326-record coherent stress check found a measured residual of 960–1408 SU over the configured target-magnitude contributions.

Ordinary translation/rotation/descent loses authority when the capability interval is unavailable. The same safety supervisor retains independent stabilization, braking, recovery and emergency response, and the gas worker shares the restricted altitude reference. The existing actuator gateway remains the only writer.

## Remaining verification

Automated tests cover signed force, constraints, timing/point qualification, source loss, resource expiry, route and safety transitions. Applied-force/airflow/drag calibration, full gas dynamics, real CFC coordinate/time validation, and closed-loop flight in Minecraft remain outstanding. Model agreement is not a guarantee of physical flight performance.

### Time-qualified rotor prediction

Each bearing's rotation and thrust reads now carry independent acquisition timestamps. Active prediction propagates the signed raw-force interval to the current allocation time using the acknowledged command journal; uncertain write timing and tick quantization enlarge the interval. Unknown history, overlapping acquisition/write, excessive time skew or interval width disable prediction, leaving the same steady V2 projection. The provisional uncertainty gate is 4 RPM-equivalent; this is a model qualification threshold, not a measured flight tolerance. Synthetic tests cover delayed observations, command changes, missing/pending writes and skew. Physical force calibration remains outstanding.

Predicted corrections are accepted only when the weighted squared wrench error improves for every point in a conservative enclosing six-axis uncertainty box, not merely the midpoint estimate. The recorder saves the compact projected observation as a control input so offline replay can reproduce the prediction without reconstructing missing journal entries. Tests check all 64 box corners and exact same-input allocation replay. This is a guarantee about the model objective, not real-world flight stability.

Lift reserve and live observed wrench now share the independently timestamped rotor-pair validation. Actual rotor speed can remain high after a reduction in commanded RPM; the reserve calculation subtracts the greater of the possible charged target and the fastest measured rotor in each paired lift group. Retained evidence cannot exceed the remaining measured force headroom. Unknown timing, opposite lift force or inconsistent force/rate withdraws reserve instead of granting motion. This uses API-force units, not an asserted measured lift acceleration.

### CFC component agreement after initial V2 test

CFC velocity is admitted only after consecutive per-axis agreement with the pose window AND the independently selected native/pose estimate. Linear tolerance is max(0.025 b/s, 5% of the component), capped at 0.08 b/s; angular tolerance is max(0.10 deg/s, 5%), capped at 0.25 deg/s. A contradiction immediately removes that channel's qualification. Residuals are recorded independently. This is a conservative provisional gate, not a calibration of the CFC API. Synthetic regression includes a 0.13 b/s constant vertical bias, high horizontal speed, immediate revocation, and reacquisition; no raw private flight log is committed. The initial flight archive did not cover the complete descent, so actual descent acceptance remains outstanding.
