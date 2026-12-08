# LZ 01 – fast geometri, dynamisk fysik (2026-12-08)

Källa: uppdaterad sublevels(1).zip, r.0.0.0.slvls, aktiv post 1 (sektor 33), Avionics-kontrollerns PeripheralNames, block entities och block states. Bow/NamedFor = south (+Z). 19 radarblock och 12 propellerlager. Inga manuella namn; Avionics sparar namn per blockposition.

| Riktning | Namn (prefix ship_radar_) | Antal |
|---|---|---:|
| Ned | down_0–5 | 6 |
| För | fore_0–3 | 4 |
| Babord | port_0–2 | 3 |
| Styrbord | starboard_0–2 | 3 |
| Upp | up_0–1 | 2 |
| Akter | aft_0 | 1 |

Akterradarn har plotkoordinater (20481039,108,20485095), offset (0,7,-33) från down_0 och block state `facing=north` (-Z). Den tidigare ZIP-filen hade `down_6` och `facing=down` på exakt samma position. Det är en omriktad befintlig radar, inte en tjugonde enhet. Övriga 18 radarnamn, positioner och riktningar samt 12 propellerlagerpositioner är oförändrade.

## Permanent geometri

Referensblock: down_0, plotkoordinater (20481039,101,20485128). Alla individuella koordinater och propellerlagrens referenspunkter finns i domination_radar.lua. Statisk blockomslutning 57 × 41 × 102; kaptenen har bekräftat att nya hytter, balkonger och last inte överskrider den. Motor-ID, polaritet och PID bevaras. Aktuell rotationPoint och quaternion korrigerar för masscentrum och lutning och omvandlar enskilda radarträffar till världspunkter. Navigationskoordinaterna är fortsatt posepositionen. Rotation bedöms med en konservativ omslutningsradie kring den aktuella rotationspunkten.

De monterade propellerbladens exakta geometri finns inte i den tillgängliga sublevelns block-NBT. Därför används preliminära och justerbara omslutande cylindrar per lager: radie 16 (lyft), 12 (huvud), 8 (sida), axial marginal 3 block från lagercentrum. Sammanlagd konservativ box blir 82 × 41 × 102. Dessa är valda säkerhetsantaganden, inte uppmätta bladmått. Bekräfta att samtliga roterande delar ryms inom dessa cylindrar i spelet före fri flygning; öka radie/marginal om det behövs. Ingen ändring av skrovet krävs. Återmontering som flyttar plotkoordinater eller tilldelar nya namn kräver ny verifiering.

## Dynamisk flygprestanda

Massan, masscentrum och hela tröghetstensorn läses i en långsammare worker via tidigare verifierade Sable-metoder. Referensmassa 13323,75 och yaw-tröghet 7409856,573736254 från skeppsinventeringen. Modellen får endast sänka de tidigare uppskattade bromsgränserna, proportionellt mot massförhållande och lufttryck; yaw-raten reduceras vid ökad yaw-tröghet. En tresekunders observation under motbromsning kan sänka bromsmodellen ytterligare. Utebliven bromsverkan låser ny framdrift till Core startas om efter felsökning. Inlärd bromsfaktor är endast i RAM. Detta är inte en uppmätt kraftmodell eller en fullständig reglerallokering utifrån tröghetstensorn.

Önskad krysshöjd ändrad från Y226 till **Y185**, baserat på kaptenens uppskattade maximala lyfthöjd omkring Y200. Om fulla ballonger och hög kollektivinsats ger en stabil platå i 30 sekunder väljs en lägre målhöjd 15 block under observerad platå, endast om radar och havsnivåspärr medger den. Ny horisontell färd kräver ny stabil höjd, lyftreserv och ordinarie avgångsdwell. En lägre effektiv höjd sparas i befintlig blackbox-schema 1 som valfritt fält; tidigare sparfiler går att läsa. Ingen automatisk höjning av den anpassade krysshöjden under samma flygning. Om tillräcklig lyftreserv inte finns bevaras rutten och framdriften spärras. Gamla navigationsmål kan inte kringgå radarspärrarna i den snabba regleringen.

## Hinder

Höjd- och monteringskompenserad minsta nedåtradarfrigång, samtliga förväntade enheter per grupp, stopp vid saknad grupp eller hinder, kontroll i snabb motorreglering och vertikal/gasreglering. Fartgräns från bromssträckan, rörelse sedan radarmätningen samt extra marginal för den cachade radarträffen. Radaravläsningar parallelliseras. Träffpunkter är uppskattade, inte tidsstämplade i Avionics. Ingen automatisk backning; negativt framåtpådrag tillåts endast för bromsning av framåtfart. Ingen blind undanmanöver eller stigning runt hinder. Uppåtradar kan blockera stigning. Rutten bevaras vid radarhåll. Ingen ny världsgränsspärr; tidigare destinationsvalidering är oförändrad enligt kaptenens instruktion.

## Provning och begränsningar

Separata smala strålar kan missa hinder mellan dem. Avionics ger ingen mättidsstämpel eller säker indikator för oladdade chunks; NO RETURN är inte en garanterat fri volym. En akterstråle täcker inte hela aktern. Skyddet kan inte garantera fri svept volym eller bromsning med verklig massa; ingen garanterad autonom passage. Bromsparametrarna, lyftreserven och propelleromslutningen måste verifieras i spelet. Börja med säkrat skepp och lågfarstester. Kontrollera alla 19 radarnamn, pose och massdata via preflight. Bevara blackbox vid uppdatering.


## Automatisk lokal hinderundvikning

Aktiverad som standard för det fasta LZ01-bygget. Detekterad terräng framför skeppet utlöser tidigare bromsning: vid normal kryssning reserveras bromssträckan plus aktuell konservativ rotationsradie och 25 block. Målhastigheten begränsas även av den uppmätta radarräckvidden. Efter två sekunders stabilitet och kontroll av samtliga sex radargrupper väljs babord eller styrbord efter det största uppmätta avståndet. Skeppet vrider sig cirka 90 grader från kursen mot slutdestinationen och flyger framåt i en begränsad undanmanöver på upp till 120 block, maximalt 2 block/s. Därefter bromsar det och undersöker åter kursen mot slutdestinationen genom rotation och ett nytt kort framåtsegment. Vid förnyat hinder kan den valda sidan följas igen. Inga mellanliggande delmål ändrar destinationskoordinater, behörighet eller utlöser passagerarutrop.

Tillstånd: DETOUR_BRAKE, DETOUR_TURN_OUT, DETOUR_BYPASS, DETOUR_SETTLE, DETOUR_TURN_BACK, DETOUR_REJOIN, DETOUR_BLOCKED. Hinderkontrollen i motorloopen har fortfarande sista ordet. Saknad eller föråldrad radarsnapshot, otillräcklig frigång/lyftreserv, bristande bromsförmåga eller närliggande skepp pausar undanmanövern. Ingen automatisk backning. Ingen blind stigning över berg. Inga nya världskantsspärrar. Max fyra försök per sammanhängande undanmanöver, 20 minuter, 600 blocks avstånd från startpunkten, fyra minuter per sväng; återgång till normal rutt kräver minst 40 blocks framsteg mot målet (eller närhet till slutmålet). Om vändutrymmet inte räcker eller försöksbudgeten tar slut spärras vidare undanmanövrer och rutten behålls. Kaptenens HÅLL och ett nytt klarerat flygplan återställer spärren.

Blackbox schema 1 har två valfria fält: avoidAttempts och avoidBlocked. Gamla filer kan läsas. Vid omstart eller sensoråterhämtning kasseras tillfälliga delmål; gamla radarmätningar används aldrig som ny klarering. Försöksräknare och slutlig spärr bevaras vid omstart. Inga fortlöpande kartfiler.

Detta är en lokal heuristik med begränsad framkomlighet, inte en komplett ruttplanerare eller bevisad kollisionsfri passage. Radarerna är enskilda strålar, inklusive en akterradar; inga mättidsstämplar och ingen säker detektering av oladdade chunks. Säkerhetsomslutningen och fysisk bromsmodell är fortfarande preliminära. Testa verkliga svängar, bromsning och sidopassage på låg fart i en separat testvärld innan lång expedition.

### Gemensam radarklarering och återhämtning

Den snabba motorregleringen och undanmanöverplaneraren använder samma konservativa frigångsberäkning (`R.clearances`). En saknad uppåtradar, otillräcklig korrigerad frigång uppåt eller ogiltig aktuell geometri spärrar även horisontell färd och rotation. Separat vertikal skyddsfunktion kan använda en komplett relevant radargrupp. Förflyttning och rotation sedan snapshoten, inklusive vertikal rörelse, minskar den tillgängliga marginalen. Under en avbruten undanmanöver krävs en ny sammanhängande stabiliseringsperiod med giltiga mätningar och stillastående skepp innan samma etapp återupptas; etappens tidsgräns nollställs inte. Ingen automatisk rotation under kvarvarande horisontell fart över 0,2 block/s i en undanmanöver. Dessa är konservativa mjukvaruspärrar, inte bevis för fri svept volym.

### Akterskydd (uppdaterad sublevel)

Alla sex radargrupper krävs för horisontell färd och rotation. `aft_0` korrigeras från radarfronten till den bakre skrov-/rotoromslutningen (15,99 block vid nuvarande box). Hinder bakom skeppet ingår i svängmarginalen och en separat bromssträcka för uppmätt bakåtfart. Avbrott på akterradarn spärrar framdrift och rotation men påverkar inte definitionen av komplett nedåtgrupp. Ingen avsiktlig autonom backning tillåts fortfarande; den enda akterstrålen kan inte klarera en hel korridor. Befintliga flygplan, PID och blackbox-schema är oförändrade.
