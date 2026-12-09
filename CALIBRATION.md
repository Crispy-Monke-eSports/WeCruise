# Driftsättning och kalibrering – LZ 01 Domination

Gör stegen med en säkerhetskopia av världen, fri flygkorridor och möjlighet att stoppa framdriften fysiskt. Avsluta tidigare Core innan enskilda periferier testas. Inga automatiska motortester skrivs från preflight-programmet.

## v1.6.1 – fast radarbygge

Verifiera de preliminära propellercylindrarna (16/12/8 blocks radie, 3 blocks axial marginal) mot samtliga verkliga blad och axlar. Verifiera den dynamiska modellen med olika last, tryck, stigningsplatå och kontrollerad bromsning. Y185 är nytt önskat kryssmål, inte en uppmätt hållbar höjd. Lägre effektiv höjd kräver verifierad lyftreserv. Låsning BRAKE_UNAVAILABLE kräver felsökning och omstart innan ny framdrift. Ingen ny världsgränsspärr.

Se [SUBLEVEL_BUILD_ADAPTATION.md](SUBLEVEL_BUILD_ADAPTATION.md). Kontrollera alla 19 automatiska radarnamn, pose.rotationPoint och scale med preflight, samt fysisk fri sikt inklusive propellrar. Inga nya namn behövs. Den gamla fasta havsnivåoffseten är endast fallback; den uppdaterade modellen använder aktuell pose. Äldre kalibreringsbeskrivningar av enkel radar avser tidigare versioner.

## 1. Kartlägg hårdvaran

Kör `domination_preflight` på Core. Kontrollera ID mot fysisk placering, att samtliga fyra S-grupper lyfter i den riktning som `liftSign` anger, och att M1/M2:s negativa varvtal driver skeppet framåt. Kontrollera T1:s sidledsriktning och differentialens yaw-riktning. Testa en grupp i taget med låg effekt medan skeppet är säkrat. Om en riktning är fel, ändra konfigurationen, inte regulatorns förstärkningar. Kontrollera särskilt S1 (ID 10, negativt tecken i paketet).

Läs `getNetworkId` för S- och M-grupperna. Delad kinetisk drivning är en möjlig orsak till överbelastning vid fullgas. Jämför stress på låg/hög effekt. Separera gyrodrivningen om huvudmotorerna kan överbelasta nätet. Mappningen `bearingGroups` är preliminärt härledd från namn och loggen session_0001: M1 aft_port_1, M2 aft_starboard_2, T1 aft_port_0 och aft_starboard_3, S1/S2 motsvarande främre port/starboard-par, S3/S4 motsvarande bakre port/starboard-par (aft_port_2/3 respektive aft_starboard_0/1). M1/M2/T1 matchar tydligt i tidsserierna; de korrelerade gyrobörvärdena gör S-paren mindre säkra. Enbart långvarigt propellerstopp ger begränsad fart, inte FAULT. Ingen ny isolerad ballongtest behövs. Vid felaktig eller ändrad fysisk mappning, rätta `bearingGroups` eller avaktivera berörd grupp genom tom lista.

## 2. Kalibrera gyro utan framdrift

Sätt `mainMax=64`, använd originalets motorgräns `liftMax=64`, och låt skeppet vara säkrat när Core startas. `liftNeutral=48` är en vald startpunkt, inte uppmätt hovringsvarv. Anpassa den utifrån lyftbehov och faktisk gas. Om skeppet behöver 64 RPM på samtliga S-motorer för att inte sjunka finns inte reserv för konstant lyft under korrigering; öka passiv lyft eller stabilisatorkapacitet i konstruktionen före vidare försök. Håll `liftLow < liftNeutral < liftHigh < liftMax`.

- Släpp försiktigt upp en låg lutning i fri luft. Kontrollera att låga hörn får mer lyft än höga. Testa båda riktningarna i pitch och roll samt en kombination. Om lutningen växer snabbt: stoppa försöket och kontrollera tecken, axlar och motorplacering.
- Testa yaw i standby. Håll kaptenens länk frånkopplad kort för att kontrollera att Core fortsätter reglera. Yaw får inte skapa okontrollerad translation; differentiell dragkraft kan ändå ge nettokrafter om motorerna inte är likvärdiga.
- Om regleringen oscillerar trots rätt riktningar: sänk P och/eller I i små steg, mät D-responsen och verifiera att vinkelhastigheternas `angularSource` överensstämmer med verklig rörelse. Reglera bara en parameter åt gången. Använd livevärden och manuella mätningar; hög D kan också ge oscillation vid propellerfördröjning.
- Kontrollera faktisk reglerfrekvens och mät `dt` vid behov. Sätt nativeAngular/nativeLinear till `pose` om direktmätningen inte är konsistent. Sätt dem till 1 eller 20 först efter mätning av en känd rotations-/translationshastighet. Auto-läget kontrollerar endast två vanligt förekommande skalor, inte alla tänkbara modversioner eller koordinatsystem.

## 3. Kalibrera höjd

Med låg huvudmotorkapacitet, testa en kort vertikal förflyttning med fri markfrigång. Kontrollera att S-kollektivet ökar vid för låg stigfart och minskar vid för hög stigfart. Kontrollera att gasen följer höjdregleringen och att faktisk fyllnadsgrad för varje ballong stiger/sjunker enligt önskemål. Bekräfta att brännare med samma ballong inte tolkas som separata volymer. Anpassa `gasKp`, `gasRise`, `gasFall`, `verticalKp`, `verticalKi` och `liftNeutral` utifrån uppmätt respons. Börja med små ändringar; alltför snabb gasreglering kan jaga den långsamma ballongresponsen.

Bromsa kontrollerat före höjdgräns. `cruiseY=226`, `guardY=295` och `ceilingBrake=5` är valda utifrån tidigare tryckmätning och en vald framförhållning, inte säkerhetsgränser baserade på skrovets storlek. Sänk `cruiseY` om trycket blir för lågt, skrovet når världens gräns eller ballongerna mättas. Full gasvolym uppnås med zonberoende börvärden; 500 på alla 42 brännare behövs inte. Höjd och attityd prioriteras. För den nya individuella trimmen behövs fysisk verifiering enligt tillägget.

## 4. Kalibrera framdrift stegvis

| Steg | mainMax i config | Kontroll |
|---|---:|---|
| A | 64 | Tecken, yaw, horisontell acceleration och bromsning |
| B | 96 | Kollektiv, trim, stress och temperatur/tryckdata om tillgängliga |
| C | 128 | Pitch-/rollmoment från huvudmotorer, faktiskt RPM på lagren |
| D | 192 | Stabilitetsreserv vid rak färd och sväng |
| E | 256 | Full kryssning med tillräcklig bromssträcka och stabil gyroreserv |

Vid kursändring: REALIGN har max 80 RPM differential (alltid begränsat av mainMax) och upp till 3°/s som börvärde. Följ yawRateGoal, yawRate, headingError, yawBudget och gyrolast; sänk alignYawMax/alignRate om svängningen destabiliserar skeppet. Mät vid varje steg: lutning, vinkelhastighet, gyrobelastning, `limit`, `learnedCap`, faktiska RPM och brännarstatus. Avbryt om gyrobelastning är nära 100 % kontinuerligt, kraften försvinner, lutning ökar eller höjd inte går att hålla. Låt systemet prova högre pådrag först efter stabilitet. Förstärkningar och framförhållning kan behöva ställas om efter varje större konstruktionsändring.

**Feedforward:** `pitchMain`, `rollMain`, `pitchSide`, `rollSide` är korrigeringar i mixerns kraftenheter vid full signerad framåt/sidobegäran, normaliserade till configens max. I v1.4.0 är `pitchMain=1.5` som försiktig skattning från föregående flyglogg, övriga pitch/roll-koefficienter är noll. Detta är inte en uppmätt kraftmodell. Sätt `pitchMain=0` om kompensationen verkar ha fel tecken eller orsakar översvängning. Mät under stabil, rak kryssning vid flera RPM-nivåer och jämför `pTrim`/`rTrim` med stillastående vid samma tryck och gas. Skillnaden i trim kan ge en första skattning av kompensationen vid mätt pådrag. Vid 128/256 RPM och en uppmätt trimskillnad på +3 motsvarar en linjär uppskattning +6 vid full fart. Använd en försiktig andel av skattningen och upprepa provet. Återstart vid säkrad parkering nollställer trim; inga otestade koefficienter skrivs automatiskt. Ställ inte in en feedforward som gör att S-motorn går i mättnad innan rörelsen ens börjat.

**Kontroll av v1.4.0:** kontrollera först att tryckvärdet visas i Core och `pressureAge` normalt är under 3 s. Vid acceleration följ `throttleStage`, `episodeRPM`, `learningEvents` och `mainFF`; en sammanhängande störning får bara registrera en ny inlärning, inte en rad minskningar medan motorerna bromsas. Observera `gasReserveCut` och de uppmätta zonvolymerna; om skeppet inte kan hålla höjden när reserven används, sätt `gasReservePerEnd=0` tills vertikalmarginalen är kalibrerad. I v1.5.1 får MID_A och MID_B samma börvärden; se tillägget för v1.5.2 nedan.

**Vertikal flygning:** `climbMax=1.4`, `descentMax=1.5` block/s, `verticalAccel=0.22`, `climbBrake=0.12`, `descentBrake=0.10`, `descentCushion=5`. Kontrollera uppmätt vy, markfrigång och bromssträcka vid högre fart. Sänk climbMax/descentMax till 0.6/0.9 om gasregleringen inte hinner med. Sänk bromsaccelerationsparametrarna för tidigare inbromsning. Särskilt viktigt vid 1 blocks frigång. Ange exempelvis `north` på Bridge och kontrollera att ALIGN väntar tills kurs och position är stabila innan DESCEND. Om kursen förloras måste ALIGN återkomma och sjunkbörvärdet bli noll eller positivt. Ingen samtidig ankomstnedstigning och inflygning över okänd terräng.

**Ballongtrim:** `gasPitchGain=4`, `gasPitchSlew=20`, `gasPitchRelease=45`, `gasPitchMainFF=250`, `gasPitchLagMax=120`. Jämför gasMainFF, gasActualTrim, gasPitchTrim och gasTrimLag med pitch och motorkommando under acceleration och bromsning. Justera feedforward mot 0 om effekten är olämplig. Ändra inte gyro-PID förrän den långsamma ballongresponsen är verifierad.

**Bromssträcka:** standard `brakeAccel=0.18` block/s² är ärvd uppskattning. Mät hur snabbt skeppet faktiskt kan bromsa stabilt vid olika farter och tryck. Sätt värdet konservativt under den sämsta uppmätta bromsaccelerationen, med marginal för propellerinerti och serverlagg. En för hög bromsacceleration leder till för sen inbromsning. Systemet har ingen framförhållande kollisionsradar.

## 5. Acceptansprov

Föreslagna mål, inte garanterad precision: rak kryssning pitch/roll inom ±0,5°, yaw inom ±1°, inga kontinuerliga oscillationer, aldrig overstress, höjd inom ±0,5 block vid höjdhållning, 42/42 brännare tillgängliga och högsta balanserade gasvolym när höjden medger det. 256 RPM är önskat för M1/M2 när yaw och attitydreserv tillåter. Testa H/HOLD, förlust av radar under ankomst, förlust av brygglänk, och kontrollerad hantering av simulerat periferi-/sensorfel medan skeppet är säkrat. Aktiv stabilisering kräver fungerande Core, sensorer och motorer; koppla inte bort kritiska gyrodelar under fri flygning.

Efter provflygning, skicka `/data/blackbox.txt`, relevanta skärmbilder och gärna `/data/domination_preflight.txt`. Blackbox ersätter tidsserieloggningen; kvantitativ trimkalibrering kräver separat mätning. Ett helt fysikbaserat kraft-/momentallokeringssystem med mätta hävarmar, kraftkurvor och tröghet kräver dessa fysiska data; det är inte möjligt att dimensionera exakt från det ursprungliga ZIP-arkivet ensamt.

## Inventering i den riktiga världen

Den märkta inventeringen visar samma motor-ID, propellergrupper och 42
brännare som i testbygget. MID_A (suffix 3–5) är främre mittzon och MID_B
(suffix 0–2) bakre mittzon. Mätningen av positiva börvärden och signerad
dragkraft är inte ett oberoende fysiskt polaritetstest. Behåll de tidigare
tecknen tills enskilda kontroller bekräftat dem. Följ steg 1–4 ovan med
skeppet säkrat. Grupperingen är inte ett bevis på identisk massa eller
flygdynamik. Radarens uppmätta kontakt vid inventeringen var terräng;
kontrollera lägsta skrovdel separat.

## Individuell ballongtrim – v1.5.2

De fyra uppmätta kamrarna ligger längs skeppets längdaxel. Både ytterparet (FORE/AFT) och mittparet (MID_A/MID_B) kan bidra med pitchmoment, men inte oberoende roll/yaw. `gasMidLever=1/3` är en uppskattad relativ hävarm. Ingen exakt mätning av volymcentroid eller fysisk momentrespons finns ännu. `gasMidShare=.30` fördelar en försiktig del av den ekvivalenta pitchtrimmen till mittparet, `gasMidTrimMax=250` begränsar mittdifferensen och `gasMidLagMax=80` fryser extra integrering vid för stor eftersläpning.

1. Börja säkrat och kontrollera att alla 42 brännare, radar och motorer är rätt anslutna och att motorpolaritet är verifierad. Kontrollera kapacitet, signal 15 och att märk-/förberedelsevärden är ersatta av lämpliga flygvärden.
2. Gör först en kort stigning och höjdhållning med god markfrigång och låg framdrift. Observera att faktisk MID_A och MID_B följer olika börvärden när pitchtrim krävs; vid neutralt pitchmoment kan de vara lika.
3. Prova kontrollerad acceleration och bromsning med fri korridor. Jämför gasEndTrim/gasMidTrim mot gasActualEndTrim/gasActualMidTrim, pitch, pitchRate, kollektiv, gyrolast och faktisk vertikalhastighet. Vid tydlig fördröjning, felriktad korrigering, ökande oscillation eller otillräcklig höjdmarginal: avbryt provet, säkra skeppet och återgå till `gasIndependentZones=false` före omstart.
4. Öka inte framdrift eller trimgränser förrän reaktionen är verifierad. Vid otillräcklig lyftreserv sätt `gasReservePerEnd=0` innan nästa prov. Höjdregleringen och snabb gyrostyrning har prioritet.
5. Observera zonvolymer och skrovets verkliga respons i live-data. Kvantitativ bedömning kräver separat mätning.


## Sensoråterhämtning – v1.5.3

Börja på ett säkrat skepp. Bryggans DATA → NÄSTA visar sensoravbrott, lyckade återhämtningar och timeout. På tredje sidan visas felorsaken. Vid ett naturligt kort avbrott kontrollera att M1/M2/T1 går till noll, att SENSOR_RECOVERY visas, att stabilitetsräknaren börjar om vid ytterligare avbrott och att den tidigare flygningen återupptas först efter en ny tresekundersperiod med giltig pose och godkänd hälsa. Testa inte genom att avsiktligt koppla bort sensorik i fri flykt.

Efter en bestående störning på tio sekunder (inklusive stabilitetsdwell) ska FAULT kvarstå tills kaptenen ger nytt klartecken. Inget automatiskt återupptagande efter verifierat hårdvarufel. Spara blackbox och skärmbilder av felorsak och sensorstatistik om timeout eller upprepade återhämtningar inträffar. `os.clock()` är datorns tidsbas; när servern eller hela skeppet är avlastat kan programmet inte agera. Fysiskt gasflöde kan fortsätta mot tidigare börvärde under avbrottet. Ändra inte gränser eller PID före analys av faktiska mätningar.

## Blackbox och återtagning – v1.6.0

Prova först en väntande plan och starta om Core med skeppet säkrat: avgångsklartecken ska fortfarande krävas. Prova därefter omstart av en godkänd färd i en fri flygkorridor. Kontrollera återhämtningsfas, radar, stigning och kursinriktning. Efter bekräftad ARRIVED: kontrollera att omstart nära samma position inte innebär en ny flygning eller ett nytt utrop. Vid större förflyttning kommer systemet automatiskt försöka återta platsen, utan ljud. Kontrollera därför att dockning, förankring och korridor är fria före återstart. HÅLL avbryter återtagningen; bevara blackbox över programuppdateringar. Läs README före eventuell manuell nollställning.


## Havsnivåspärr

`seaLevelY=63` är ytan i vanlig Overworld; `seaClearance=1` ger ett referensgolv Y 64. `seaHullOffset` är det vertikala avståndet från den lägsta fysiska skrovpunkten upp till den rapporterade posehöjden, minst 0. Kaptenens korrigerade mätning för LZ 01: pose Y 89, markyta Y 70, 1 blocks frigång, radar vid lägsta skrovpunkten. Offset = 89 - (70 + 1) = 18; configens posegolv är därför Y 82. Markyta avser blockets ovansida; om Y 70 i stället är blockets koordinat är offset 17 och valt värde 18 ger ett extra block marginal. Bekräfta med exakt radarfrigång och plan attityd. Med skeppet plant och säkrat ovanför plan, känd terräng kan den ungefärliga offseten för radarns undersida bestämmas som pose-Y minus (terrängytans absoluta Y + radarens vertikala avstånd). Kontrollera att radarn verkligen sitter vid lägsta skrovpunkten; välj en konservativ högre offset om skrov, propellrar, last eller tilt sträcker sig längre ned. Om skrovet ligger exempelvis 3 block under pose-referensen, sätt `seaHullOffset=3` så att målet blir Y 67. Anpassa värdet även för förändrad konstruktion.

Testa med säkrat skepp och fri korridor. Prova landankomst och havsankomst. Vid havsankomst ska markradarns avstånd till botten finnas kvar, men ARRIVED får nås på höjdgränsen efter normal stabilitetsdwell. Kontrollera faktisk bromssträcka före gränsen; `seaBrakeDelay=1` och `descentBrake=0.10` är modellerade värden, inte uppmätta garantier. Öka bromsmarginalen om skeppet sjunker för långt. Ingen programlogik kan garantera skrovfrigång när Core, fysik eller lyftsystem slutar fungera.


## Provning av automatisk hinderundvikning

Kör `texlua tests/avoidance.lua` och `texlua tests/integration.lua fixed` på utvecklingsdatorn. I Minecraft: kontrollera först fast radarmappning och rotoromslutning, bromsverkan, sidval och faktisk svängfrigång. Prova låga hastigheter, hinder på båda sidor, blockerad passage, bortfall av radar under sväng och kaptenens HÅLL. Kontrollera DETOUR_* i bryggans DATA. En spärrad undanmanöver kräver nytt klarerat flygplan; blackbox bevarar spärren vid omstart. `avoidEnabled=false` avaktiverar den nya lokala planeringen men behåller grundläggande radar- och höjdskydd.

**Uppdaterad radarmappning:** kontrollera sex nedåtradarer (`down_0`–`down_5`) och `ship_radar_aft_0` (norr i plotkoordinater). Prova akterkontakt och akterradarbortfall före stillastående sväng och under lågfarstester. Bekräfta att nedåtfrigången inte påverkas av akterkontakt. Ingen autonom backning aktiveras.
