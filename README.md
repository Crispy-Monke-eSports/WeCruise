# WeCruise FCS v1.4.0 – LZ 01 Domination

Komplett uppdatering baserad på v1.3.0 Floppy Edition och flygloggen mot X500 Z500 (256 RPM, ARRIVED). Fokus: snabbare vertikal flygning, mindre pitchoscillation och obligatorisk ankomstriktning. Samma 42 brännare, motor-ID, pitch/roll-PID och diskettstöd.

## Installation

1. Säkerhetskopiera världen och befintliga program/loggar. Stäng av gamla Core medan skeppet är säkrat.
2. Kopiera innehållet i `core`, `bridge`, `passenger` till roten på respektive dator. Ersätt samtliga programmoduler, inte bara Core-filen. Äldre loggar kan ligga kvar.
3. Kör `domination_preflight` på Core (endast läsning). Kontrollera mappning, redstone 15 och 42 anslutna brännare. Ingen automatisk tömning eller isolerad ballongprovning ingår.
4. Starta Core, sedan Bridge och Passenger. Använd fri flygkorridor. Se CALIBRATION.md för varsam stegvis verifiering.

| Dator | Kommando |
|---|---|
| Core #2 | `domination_core 0` |
| Bridge #0 | `domination_bridge 2` |
| Passenger #1 | `domination_display 2` |

Bridge: G = destination (ankomstriktning `north`, `south`, `west`, `east`, skiftlägesokänsligt; tomt = inflygningskurs, äldre numeriska grader stöds), H = HOLD, T = länktest, Q = stäng bryggkonsol. Core är autonom; modemförlust stoppar inte gyrot. HOLD är aktiv bromsning/höjdhållning, inte en fysisk nödbrytare.

## Ballongreglering

| Grupp | Kapacitet | Brännare |
|---|---:|---:|
| FORE | 5147 | 12 |
| MID_A (kandidat) | 1603 | 9 |
| MID_B (kandidat) | 1603 | 9 |
| AFT | 5147 | 12 |
| Summa | 13500 | 42 |

`domination_balloons.lua` innehåller namnlistor från senaste rapporten. FORE och AFT skiljs av olika fyllnadsdynamik och namn; mittgrupperna har preliminär mappning från den äldre rapporten. MID_A och MID_B får samma målfyllnad, ingen separat pitchkompensation. Rapporterad summa av de fyra representativa volymerna är uppskattad tills fysiska gruppidentiteter bekräftats. Rålyftvärden är före atmosfärskompensation, inte nettokraft. Samtliga 42 brännares avläsningar loggas så att skillnader kan upptäckas i normal flygning.

Önskad total gasvolym beräknas från höjd/stigfart, med framförhållning och långsam trim som överför volym mellan FORE och AFT. Snabb attitydreglering äger S1–S4. Vid full gasvolym kan högst 200 m³ extra reserv per ytterballong skapas när det finns tillräcklig vertikal reserv, högst 400 m³ sammanlagd volymminskning. Detta är inte permanent: volymen minskas endast när begärd pitchtrim behöver det, höjdfelet är högst 0,5 block, tryckdata är giltiga och gyrots kollektiv har marginal. Reserven ges upp vid sjunkning, höjdbehov eller hög gyrolast; fyllning återhämtas med ordinarie hastighetsgränser. Hysteres i kollektivgränsen förhindrar direkt återinträde. `gasReserveCut` visar planerad minskning, inte omedelbart uppmätt gasförlust. Målvolymer fördelas i heltal per brännare, högst 500; full ballong kräver inte 500 på alla brännare. Förändringar begränsas gradvis. Efter skrivning verifieras brännarens börvärde vid efterföljande gasavläsningar; tre avvikelser i följd utlöser fel med begärt/faktiskt värde. Ingen särskild tömningssekvens. I initial standby lämnas gasinställningarna oförändrade. v1.4.0 sänker gasPitchGain till 4 och gasPitchSlew till 20 m³/s, använder uppmätt differens som laggspärr för integratorn och feedforward upp till 250 m³ vid full framdrift. Vid minskat pådrag minskar feedforward och trim får återgå med upp till 45 m³/s. Koefficienterna är startvärden baserade på föregående flyglogg, inte uppmätta momentkonstanter.

## Stabilitet och framdrift

- Quaternionbaserad pitch/roll/yaw, posehärledd hastighet som reserv om native-data saknas eller avviker. Faktiskt tidsintervall används när giltigt; längre avbrott behandlas som sensorfel. Roll har försiktigare initiala värden (0.85/2.2/0.12), pitch 1.6/3/0.25. Inte färdigkalibrerade värden.
- Motorloop skriver bara förändrade börvärden; varje skrivning versionsmärks. Hälsokontrollen förkastar avläsningar som överlappar en skrivning, väntar minst 0,6 s efter senaste skrivning, ignorerar ±2 RPM och kräver minst tre konsekutiva avläsningar med större avvikelse över minst 1,5 s innan ett verkligt styrfel registreras. Ingen separat loggning av normala RPM-avvikelser eller controller-readback. Överbelastning, saknade periferier, skrivfel och bestående förlust av kinetisk drivning skyddas fortfarande.
- Pose, native linjär och native vinkelhastighet läses parallellt. Tryckavläsningen använder Sables ursprungliga pose.position i en separat worker ungefär varje sekund. Vid fel provas en ny pose en gång. Tryckvärden äldre än 3 s används inte. Fel och återhämtning loggas vid statusändring; utan färskt tryck begränsas kryssningen till degradedMax=96 RPM, men gyrots arbete fortsätter med referensförstärkning. Hälsodata och propellerdata läses parallellt. Nominellt 20 Hz, faktisk frekvens och tidsåtgång loggas; ingen garanti vid serverlagg.
- REALIGN är en separat fas för avfärd och större kursavvikelser i kryssning, före framåtacceleration. Normal yaw-gräns 40 RPM, REALIGN upp till 80 RPM differential och önskad yaw-hastighet upp till 3°/s, med successiv bromsning nära målkurs och reducerad yaw vid fart, lutning eller hög gyrolast. Inträde vid större än 35° under lång färd, återgång till kryssning efter kurs inom 5°, yaw-hastighet inom 0,5°/s och normalt en sekund stabilitet. ALIGN är fortfarande ankomstfasen. Rotation runt egen axel kan ge viss translation; T1/M1/M2 bromsar drift medan skeppet svänger. 3°/s är ett börvärde, inte en uppmätt eller garanterad svänghastighet.
- `bearingGroups` är en preliminär mappning av 12 propellerlager från namn och tidsserier i session_0001. Om ett rapporterat lager nästan står still trots ett pådrag på minst 20 RPM i samma riktning, väntar övervakningen minst 3 s för propellertrögheten och därefter minst 3 s observerat stopp innan den begränsar kryssningen till degradedMax=96. Ingen FAULT enbart utifrån denna preliminära mappning; ordinarie motor- och gyroskydd gäller fortfarande. Saknade lageravläsningar räknas i telemetrin; de tolkas inte som noll rotation.
- Maximal framdrift 256 RPM. Vid mjuk attitydvarning (t.ex. tilt över 1,5°) stoppas ökningen av gemensamt pådrag vid störningens ingångsvärde. Om varningen kvarstår 1,5 s sänks gränsen kontrollerat (28 RPM/s efter första inlärda sänkningen). Vid större störningar (4° tilt, 5°/s tiltrotation eller 85 % gyrolast) behöver systemet inte vänta. Högst en inlärning per sammanhängande episod: 15 % eller minst 16 RPM från pådraget vid episodstart. Ingen inlärning under ren vertikal störning, degraderad hårdvara, finpositionering eller kursinriktning. Hårda fel stoppar framdriften omedelbart. Efter 3 s stabilitet återhämtas aktuell gräns med 8 RPM/s; efter 20 s stabilitet kan inlärd gräns gradvis öka med 2 RPM/s. Acceleration begränsas proportionellt nära tilt-/rotationsgränsen. `throttleStage`, `episodeRPM`, `learningEvents`, `accelScale` visar förloppet. Maxvarv kan sänkas i config vid provflygning.
- `cruiseY=226`, `guardY=295`. Ny gemensam vertikalprofil: 0,6–1,4 block/s stigning och upp till 1,5 block/s sjunkning, beroende på uppmätt markfrigång (6–45 block), avstånd till målhöjd och attityd. Utan tillförlitlig frigång används lägre gränser; NO RETURN används bara som konservativt nedre avstånd om radarns räckvidd är känd. Börvärdet rampas med 0,22 block/s²; säkerhetsbromsning begränsas inte av rampen. Vid ankomst används bromskurva 0,10 block/s² med 5 blocks marginal, 0,18 block/s vid 2–5 blocks återstående höjd och 0,08 vid högst 2. Ingen samtidig inflygning och ankomstnedstigning över okänd terräng. Nedåtradar kan inte garantera skrovets frigång.
- Före DESCEND: position inom 1 block, horisontell fart högst 0,25 block/s, vertikalfart högst 0,15 block/s, kurs inom 1,5°, yawhastighet högst 0,25°/s, tilt högst 2°, giltig terrängradar; sammanhängande i tre sekunder. Förlorad kurs, position eller radar ger ALIGN och blockerar fortsatt sjunkkommando; ny stabilitetsperiod krävs. ARRIVED har fortsatt höjd- och kurshållning, med mindre vertikal hastighetsgräns. Faktisk sjunkning kan kvarstå tillfälligt på grund av tröghet. Vid 1 blocks markfrigång kan andra delar av skrovet fortfarande kollidera.
- Pitchvarning i kryssning får öka från 1,5° till högst 2,6° med god gyroreserv och låg vinkelhastighet; rollgränsen är oförändrad. Vid måttlig störning bibehålls tillfälligt en lägre effektgräns upp till 12 s medan gyrot återhämtar sig; hård tilt, mättnad eller hårdvarufel har företräde. En inlärning per episod kvarstår.

- Vid kritiskt fel avbryts rutten, ingen automatisk återstart. Fungerande gyro fortsätter efter bästa förmåga; vid förlorad pose behålls senaste gyro/gasinställning och framdrift nollas så långt åtkomliga motorer tillåter.

Motor-ID behålls: M1=6 M2=3 T1=5 S1=10 S2=2 S3=7 S4=4. S1–S4 negativ lyftriktning. Neutral gyro 48 RPM, max 64. Delad kinetisk drivning kvarstår som möjlig begränsning. Försiktig pitch-feedforward `pitchMain=1.5` är en första skattning från loggens negativa pitch vid acceleration. Den använder faktiskt allokerat gemensamt framåtpådrag och tryckförstärkning i samma regleruppdatering. Övrig pitch/roll-feedforward är noll. Koefficienten är inte fysiskt kalibrerad; sätt den till 0 om tecken eller storlek visar sig olämpliga. Hårdvaru- och aerodynamiska begränsningar kan inte lösas enbart med mjukvara.

## Loggning

### Extern lagring (diskett)

Loggmodulen kan automatiskt upptäcka skrivbara disketter via anslutna disk drives och välja mellan intern lagring och externa monteringspunkter. Den behåller aktuell lagringsenhet så länge den har samma loggningsnivå som bästa alternativet. Vid byte skapas en separat sessionsmapp på den andra enheten; matcha `bootId` i metadata, inte sessionsnumret, för att sammanföra loggar. Exportera både `domination_logs/` och exempelvis `disk/domination_logs/`. Kontrollera ledigt utrymme med `fs.getFreeSpace("/")` respektive `fs.getFreeSpace("disk")`. Diskettens verkliga kapacitet beror på serverkonfigurationen. Ingen fysisk flyg- eller diskettverifiering i Minecraft har utförts.


Ny telemetri finns i `domination_logs/session_0001/` på vald lagringsenhet, med nytt lokalt sessionsnummer vid varje Core-omstart eller första användning av en lagringsenhet. Varje ström har numrerade CSV-segment som växer till cirka 2 MB. Inga äldre filer raderas automatiskt, inte heller gamla v1.0.0-loggar. En session kan innehålla flera flygningar; eventloggen markerar order och faser.

| Filprefix | Frekvens (mål) | Data |
|---|---|---|
| flight | 5 Hz | Pose/quaternion, native/pose-hastighet, PID, motorpådrag, gränser, styrsignaler, radardata, mål, gasplan/zonvolymer, mättnad, tryck, tidsåtgång, lagringsutrymme |
| compact | 1 Hz eller 0,2 Hz vid lågt utrymme | Position, höjd, lutning, hastigheter, tryck, radar, motorbörvärden, gaszoner, lärgränser och viktiga fel; extra rad vid fas-/reglerändring |
| burners | upp till 1 Hz | Samtliga 42 brännare: avläst/begärt börvärde, mismatch, signal, aktiv/ansluten, gasoutput, kapacitet, faktisk/målvolym, rålyft, volymförändring och fel |
| motors | upp till 1 Hz | 7 controllers: kommando vid pollstart, nätverks-RPM, drivkälla, overstress, nätverk/ankare och verkliga fel |
| bearings | upp till 1 Hz | Alla upptäckta propellerlagers rotation, råkraft och ankare |
| events | vid händelse | Flygorder, destination, fasbyten, fel och återhämtning |
| metadata | vid start | Version, UTC om stödd, dator-ID, config, zonmappning, massa, masscentrum, tröghetsmatris och pose |

Tomma fält betyder att avläsningen saknas. Varje rad har tidsstämpel från samma Core-klocka. Flight-raden innehåller även ålder på hårdvarusnapshots och loggningstid. Hårdvaruloggarna sparar endast nya snapshots; den faktiska takten kan vara lägre än målfrekvensen. RSC-nätverks-RPM är inte propellerns faktiska RPM; bearing-rotation anges i råa grader/tick. Mätningarna är inte helt samtidiga. Sedan v1.2.0 finns inte längre controller-readback eller mismatch-kolumn för motorer; rå propellerrotation, kraft och nätverks-RPM sparas fortfarande. Utöver yaw- och propellerdata loggas nu tryckålder, fartregleringens episod, antal inlärningar, accelerationsfaktor, pitch-feedforward, begärd gasreserv och nedstigningsgräns. Händelseloggen registrerar även ändrade loggningslägen och inlärningsepisoder. Brännarnas egna verifieringsfält är oförändrade. Nya fält i v1.4.0: climbLimit, descentLimit, verticalTarget, pitchSoft, gasMainFF, gasActualTrim, gasTrimLag, arrivalHeading och arrivalAligned (kompaktlogg har ett urval).

`telemetryInterval=0.2`, `telemetryHardwareInterval=1`, `telemetryMaxBytes=2000000`. Lagringsskydd (byte, ungefärliga trösklar): över 3 MB full loggning; under 3 MB pausas hårdvarufiler; under 2 MB övergår flight till en separat `compact`-ström varje sekund; under 256 kB var femte sekund, med extra rader vid fas-/reglerändring. Under 64000 byte plus 8192 byte marginal sparas bara händelser tills separat händelsereserv (32000 byte plus skrivmarginal) nås. Då stoppas all loggning men flygkontrollern fortsätter. Ingen automatisk radering. Efter export kan äldre sessioner raderas manuellt. Sikta på minst 20 MB faktiskt ledigt, gärna 40–100 MB. Tidigare full loggning kostade cirka 0,8 MB/min; nya kolumner kan öka detta något. Kompakt loggning är avsedd att bevara nedstigning och ankomst när full detaljnivå inte får plats. Loggningsfrekvens är inte samma sak som gyroloopens frekvens.

Efter provflygning: exportera **hela sessionens mapp** med alla numrerade filer, inte bara sista flight-segmentet. Inkludera tidigare session om flygningen spänner över omstarter. `domination_preflight.txt` kan bifogas men behöver inte tas fram igen för varje flygning.

## Tester och begränsningar

Kör från projektroten `texlua tests/flight.lua`, `texlua tests/integration.lua`, `texlua tests/integration.lua yield` `texlua tests/zones_logging.lua` och `texlua tests/v140.lua` (eller kompatibel Lua). Se TEST_RESULTS.txt. Testerna använder mockar och förenklad fysik. Inte verifierat i verklig Minecraft-miljö. Försiktig driftsättning krävs; optimering av faktisk rolloscillation, reglerfrekvens och fullgasrespons kräver nya flygloggar.
