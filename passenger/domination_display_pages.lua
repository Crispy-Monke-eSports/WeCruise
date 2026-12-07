-- Presentation policy only; never sends flight commands.
local P={}
P.labels={distance='AVSTÅND',speed='FART',altitude='HÖJD Y',clearance='MARKFRIGÅNG',eta='TID TILL MÅL',elapsed='FÄRDTID',x='KOORDINAT X',z='KOORDINAT Z',heading='KURS',balloon='BALLONGER',motors='MOTORER',climb='STIGNING KVAR',arrival='ANKOMST',overview='FLYGSTATUS'}
P.manual={'x','z','altitude','clearance','speed','heading','distance','eta','elapsed','balloon','motors'}
local phases={
 OFFLINE={'overview'},STANDBY={'overview','altitude','clearance','x','z'},
 WAIT_CLEARANCE={'distance','overview','heading'},
 DEPART={'altitude','climb','clearance','balloon'},ASCEND={'altitude','climb','clearance','balloon'},
 REALIGN={'heading','altitude','distance'},CRUISE={'distance','speed','eta','altitude'},ALT_HOLD={'distance','speed','eta','altitude'},
 ALIGN={'distance','heading','clearance'},DESCEND={'clearance','altitude','heading'},
 ARRIVED={'arrival','elapsed','clearance','heading'},HOLD={'overview','speed','altitude','clearance'},FAULT={'overview','altitude','clearance'},ESTOP={'overview'}
}
function P.auto(s)
 if s.departurePending and s.phase~='FAULT' then return phases.WAIT_CLEARANCE end
 return phases[s.phase] or phases.OFFLINE
end
function P.progress(s)
 return s.destination and not s.departurePending and (s.phase=='CRUISE' or s.phase=='ALT_HOLD' or s.phase=='REALIGN')
end
return P
