return {
-- Single hardware truth. Source: engine in supplied archive (comment says physically verified v0.6.4).
-- CHECK these IDs and polarities on the parked ship before arming.
 motorPrefix='ship_Create_RotationSpeedController_',
 motors={M1=6,M2=3,T1=5,S1=10,S2=2,S3=7,S4=4},
 liftSign={S1=-1,S2=-1,S3=-1,S4=-1},
 forwardSign=-1, sideSign=-1, yawSign=1,
 burnerPrefix='^ship_hot_air_burner_',burnerCount=42,
 burnerZoneOrder={'FORE','MID_A','MID_B','AFT'},burnerCapacity=13500,
 burnerZones={
  FORE={capacity=5147,suffixes={'6','7','fore_0','fore_1','fore_port_0','fore_port_1','fore_starboard_0','fore_starboard_1','port_6','port_7','starboard_6','starboard_7'}},
  MID_A={capacity=1603,suffixes={'3','port_3','starboard_3','4','port_4','starboard_4','5','port_5','starboard_5'}},
  MID_B={capacity=1603,suffixes={'0','port_0','starboard_0','1','port_1','starboard_1','2','port_2','starboard_2'}},
  AFT={capacity=5147,suffixes={'aft_0','aft_1','aft_2','aft_3','aft_port_0','aft_port_1','aft_port_2','aft_port_3','aft_starboard_0','aft_starboard_1','aft_starboard_2','aft_starboard_3'}},
 },
 -- Candidate bearing groups reconstructed from names and command/rotation time series of session_0001.
 -- A persistent near-stop limits cruise; it does not latch FAULT based on an unverified mapping.
 -- Rotation is degrees/tick. No tracking of tiny RPM discrepancies.
 bearings={}, -- optional legacy single-bearing map, not used for safety decisions
 bearingGroups={M1={'aft_port_1'},M2={'aft_starboard_2'},T1={'aft_port_0','aft_starboard_3'},
  S1={'fore_port_0','fore_port_1'},S2={'fore_starboard_0','fore_starboard_1'},
  S3={'aft_port_2','aft_port_3'},S4={'aft_starboard_0','aft_starboard_1'}},
}
