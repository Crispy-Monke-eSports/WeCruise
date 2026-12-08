return {
 -- Updated automatic names and offsets in domination_radar.lua; six down beams and one aft beam.
 fixedRadarLayout=true,
 -- Coordinates from down_0, bow +Z; block faces. Updated 2026-12-08 survey.
 radarOrigin={20481039,101,20485128},hullBounds={{-28,0,-49},{29,41,53}},
 radarLayout={
 down_0={0,0,0},down_1={16,11,30},down_2={0,3,41},down_3={-16,11,30},
 down_4={-16,11,-30},down_5={16,11,-30},aft_0={0,7,-33}, -- same block formerly facing down
 fore_0={0,7,45},fore_1={-10,13,33},fore_2={10,13,33},fore_3={0,30,45},
 port_0={10,8,0},port_1={28,13,39},port_2={28,13,-39},
 starboard_0={-28,13,-39},starboard_1={-28,13,39},starboard_2={-10,8,0},
 up_0={0,40,-11},up_1={0,40,11}},
 bearingLayout={aft_port_0={3,13,-36},aft_port_1={10,13,-32},aft_port_2={25,12,-30},aft_port_3={25,14,-30},aft_starboard_0={-25,12,-30},aft_starboard_1={-25,14,-30},aft_starboard_2={-10,13,-32},aft_starboard_3={-3,13,-36},fore_port_0={25,12,30},fore_port_1={25,14,30},fore_starboard_0={-25,12,30},fore_starboard_1={-25,14,30}},
 -- Provisional sweep envelope; mounted propeller dimensions are not measured.
 rotorLiftRadius=16,rotorMainRadius=12,rotorSideRadius=8,rotorAxialMargin=3,
}
