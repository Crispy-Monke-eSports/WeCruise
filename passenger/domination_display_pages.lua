-- Presentation policy only; never sends flight commands.
local P={}
P.labels={distance='AVSTÅND',speed='FART',altitude='HÖJD Y',clearance='MARKFRIGÅNG',eta='TID TILL MÅL',elapsed='FÄRDTID',coordinates='KOORDINATER',heading='KURS',balloon='BALLONGER',motors='MOTORER',climb='STIGNING KVAR',arrival='ANKOMST',overview='FLYGSTATUS'}
P.manual={'coordinates','altitude','clearance','speed','heading','distance','eta','elapsed','balloon','motors'}
local phases={
 OFFLINE={'overview'},STANDBY={'altitude','clearance','coordinates'},
 WAIT_CLEARANCE={'distance','heading'},
 DEPART={'altitude','climb','clearance','balloon'},ASCEND={'altitude','climb','clearance','balloon'},
 REALIGN={'heading','altitude','distance'},CRUISE={'distance','speed','eta','altitude'},ALT_HOLD={'distance','speed','eta','altitude'},
 SEARCH_SITE={'distance','heading','clearance'},WAIT_CAPTAIN_DECISION={'clearance','heading'},ALIGN={'distance','heading','clearance'},DESCEND={'clearance','altitude','heading'},
 ARRIVED={'elapsed','clearance','heading'},HOLD={'speed','altitude','clearance'},SENSOR_RECOVERY={'overview'},FAULT={'overview'},ESTOP={'overview'}
}
function P.auto(s)
 if s.departurePending and s.phase~='FAULT' and s.phase~='ESTOP' and not s.recovering then return phases.WAIT_CLEARANCE end
 return phases[s.phase] or phases.OFFLINE
end
function P.progress(s)
 return s.destination and not s.departurePending and not s.returning and (s.phase=='CRUISE' or s.phase=='ALT_HOLD')
end
return P
