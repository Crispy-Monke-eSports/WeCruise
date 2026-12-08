# LZ01 Domination — original hull exterior profile

The supplied original Create schematic `aerob_v02_charlie(1).nbt` contains 32,930 occupied block positions in a 67 × 41 × 102 volume. Source SHA-256: `4b0a4719bddc5b557426c9a3eca7b0aa570722800e5d9f6ec086f85e5e75e611`.

The complete vertical exterior column envelope is stored in [core/domination_hull_profile.lua](../../core/domination_hull_profile.lua): 3,850 occupied X/Z columns, each with its lowest and highest occupied block face. Empty columns are retained, and the original exact mirror symmetry is used for compact storage. All 12 propeller bearing mounts match the current surveyed positions after subtracting (33,0,49) from original schematic coordinates. At each of the six down radar positions, the original lower face equals the present mount Y (0,11,3,11,11,11).

The profile is the original hull's **vertical exterior envelope**, not a full voxel mesh, collision-shape extraction, block palette, NBT copy or proof that all current blocks and rotors are identical. Treat partial blocks conservatively as full blocks. Internal gaps between the top and bottom are not represented. Moving rotor geometry requires its own sweep model. The actual original NBT remains with the operator; the GitHub connector cannot directly access the local binary attachment, so the derived profile is stored instead. Python regression checks compare both decoded maps against SHA-256 hashes of the independently extracted full rows.

Coordinates are local block coordinates with down_0 as origin, bow +Z. This source is intentionally separate from the current radar survey in reference/sublevels.

## Runtime use

The arrival assessment projects fresh terrain hits into the intended final level hull and present pose. Exact occupied columns supply static collision evidence. A one-block neighborhood and separate provisional cylindrical rotor sweep constrain minimum safe altitude; tilt displacement and unmapped-column fallback remain conservative. The global box remains the travel/rotation and sea-floor envelope. A provisional rotor or uncertainty bound can raise the approved altitude but cannot by itself prove a collision requiring a captain decision. Six downward rays do not certify every intervening terrain point. Original geometry can differ from today's ship, and rotor dimensions remain unverified. Recorder hardware metadata identifies the profile source, and arrival rows log local terrain calculations. Core and Bridge expose local clearance separately from center and box clearance.
