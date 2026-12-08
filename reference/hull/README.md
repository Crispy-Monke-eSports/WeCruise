# LZ01 Domination — original hull exterior profile

The supplied original Create schematic `aerob_v02_charlie(1).nbt` contains 32,930 occupied block positions in a 67 × 41 × 102 volume. Source SHA-256: `4b0a4719bddc5b557426c9a3eca7b0aa570722800e5d9f6ec086f85e5e75e611`.

The complete vertical exterior column envelope is stored in [core/domination_hull_profile.lua](../../core/domination_hull_profile.lua): 3,850 occupied X/Z columns, each with its lowest and highest occupied block face. Empty columns are retained, and the original exact mirror symmetry is used for compact storage. All 12 propeller bearing mounts match the current surveyed positions after subtracting (33,0,49) from original schematic coordinates. At each of the six down radar positions, the original lower face equals the present mount Y (0,11,3,11,11,11).

The profile is the original hull's **vertical exterior envelope**, not a full voxel mesh, collision-shape extraction, block palette, NBT copy or proof that all current blocks and rotors are identical. Treat partial blocks conservatively as full blocks. Internal gaps between the top and bottom are not represented. Moving rotor geometry requires its own sweep model. The actual original NBT remains with the operator; the GitHub connector cannot directly access the local binary attachment, so the derived profile is stored instead. Python regression checks compare both decoded maps against SHA-256 hashes of the independently extracted full rows.

Coordinates are local block coordinates with down_0 as origin, bow +Z. This source is intentionally separate from the current radar survey in reference/sublevels.

## Runtime use

The arrival assessment projects fresh terrain hits into the intended final level hull and present pose. Exact occupied columns supply static collision evidence. A one-block neighborhood and separate measured cylindrical rotor sweep constrain minimum safe altitude; tilt displacement and unmapped-column fallback remain conservative. The global box remains the travel/rotation and sea-floor envelope. A rotor sweep or uncertainty bound can raise the approved altitude but cannot by itself prove a collision requiring a captain decision. Six downward rays do not certify every intervening terrain point. The operator confirmed on 2026-12-08 that the underside and the propellers are unchanged; only the drive arrangement changed to WeCruise-controlled speed controllers. Other areas of the original schematic need not match today's build. The measured source geometry below is now active; see Active model. Recorder hardware metadata identifies the profile source, and arrival rows log local terrain calculations. Core and Bridge expose local clearance separately from center and box clearance.

## Propeller geometry — original schematic, confirmed unchanged by operator

[rotors.json](rotors.json) records each of the 12 bearings and the measured original rotor block envelope. The outward-adjacent oak-log hub and the face-connected logs/sails in its plane were extracted from the original NBT. All 504 sail blocks are assigned exactly once, with no overlapping sail components. The radius is computed from the outermost full-block corner, not merely the distance to the block center.

| Rotor type | Count | Sails per rotor | Measured bounding sweep radius (blocks) | Previous conservative radius |
|---|---:|---:|---:|---:|
| Lift (Y axis) | 8 | 52 | 8.63134 | 16 |
| Main (Z axis) | 2 | 36 | 6.51920 | 12 |
| Side (X axis) | 2 | 8 | 6.96419 | 8 |

Each extracted rotor occupies a one-block axial slab one block out from its bearing center (signed interval -1.5 to -0.5 or +0.5 to +1.5). These are full-block geometric sweep bounds, not a live collision-shape measurement. The original column profile also includes stationary rotor positions. The runtime separation below prevents a blade's original orientation from becoming false static collision evidence. Flight controls and safety margins remain unchanged.

## Active model: separated static underside and measured rotors

The operator confirms that the underside and propellers are unchanged, but explicitly does not confirm the original interior or weight distribution. The original upper column map remains archival only. The runtime lower-face map (core/domination_static_hull.lua) removes the union of 542 rotating block positions (504 sails and 38 unique oak logs; two logs appear in two planar connected components and are counted once). Remaining original source block positions: 32,388; occupied lower-face columns: 3,706. This count is not a measurement of current ship blocks or mass. core/domination_rotor_profile.lua contains all twelve measured radii and signed axial slabs. The one-block neighborhood still bounds uncertainty; cylinders do not become static hull collision evidence. Global travel bounds include the surveyed hull, static underside footprint and measured rotor cylinders. The old rotor radius/axial config keys remain archival baseline values for compatibility, not active dimensions.

Mass, center of mass and inertia are live sublevel API observations, independent of the schematic. The latest provided flight contains 642 valid physics records with mass 13,527.625 and final COM (20481039.582686048, 118.85452703264471, 20485128.755045723); the final diagonal inertia is (7573371.8712904565, 7451125.961406537, 2391078.0562622175). These are observations, not new constants. Geometry uses the current logical pose rotation point for the coordinate transform, and braking/turn envelopes use fresh measured mass/inertia. No schematic-based mass, material or interior inference, PID retune, or change to the one-block margin. Physical flight verification is still required.
