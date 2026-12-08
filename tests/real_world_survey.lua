-- Real-world survey mapping regression.
package.path='core/?.lua;'..package.path
local Z=require('domination_balloons')
local C=require('domination_config');C.fixedRadarLayout=false;C.cruiseY=226
local expected={
  FORE={'ship_hot_air_burner_6','ship_hot_air_burner_7','ship_hot_air_burner_fore_0','ship_hot_air_burner_fore_1','ship_hot_air_burner_fore_port_0','ship_hot_air_burner_fore_port_1','ship_hot_air_burner_fore_starboard_0','ship_hot_air_burner_fore_starboard_1','ship_hot_air_burner_port_6','ship_hot_air_burner_port_7','ship_hot_air_burner_starboard_6','ship_hot_air_burner_starboard_7'},
  MID_A={'ship_hot_air_burner_3','ship_hot_air_burner_4','ship_hot_air_burner_5','ship_hot_air_burner_port_3','ship_hot_air_burner_port_4','ship_hot_air_burner_port_5','ship_hot_air_burner_starboard_3','ship_hot_air_burner_starboard_4','ship_hot_air_burner_starboard_5'},
  MID_B={'ship_hot_air_burner_0','ship_hot_air_burner_1','ship_hot_air_burner_2','ship_hot_air_burner_port_0','ship_hot_air_burner_port_1','ship_hot_air_burner_port_2','ship_hot_air_burner_starboard_0','ship_hot_air_burner_starboard_1','ship_hot_air_burner_starboard_2'},
  AFT={'ship_hot_air_burner_aft_0','ship_hot_air_burner_aft_1','ship_hot_air_burner_aft_2','ship_hot_air_burner_aft_3','ship_hot_air_burner_aft_port_0','ship_hot_air_burner_aft_port_1','ship_hot_air_burner_aft_port_2','ship_hot_air_burner_aft_port_3','ship_hot_air_burner_aft_starboard_0','ship_hot_air_burner_aft_starboard_1','ship_hot_air_burner_aft_starboard_2','ship_hot_air_burner_aft_starboard_3'},
}
local count=0
for k,names in pairs(expected) do
 assert(#Z.zones[k].names==#names,k..' count')
 for _,n in ipairs(names) do
  assert(Z.lookup[n]==k,n..' zone mismatch')
  count=count+1
 end
end
assert(count==42 and Z.capacity==13500)
for k,id in pairs({M1=6,M2=3,T1=5,S1=10,S2=2,S3=7,S4=4}) do
 assert(C.motors[k]==id,k..' motor mismatch')
end
print('PASS: 42 burner assignments and 7 motor IDs match real-world survey')
