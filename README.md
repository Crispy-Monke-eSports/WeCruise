# WeCruise – LZ 01 Domination, v1.6.1 – Fixed Sublevel Radar (testversion)

Baserad på v1.5.2 Independent Balloons Test, som i sin tur bygger på Real World Test v1.5.1 (PR #3, commit `94af58c5865ce60720eaa16b1b45b43ee46eeac1`). v1.5.2 och v1.5.3 ingår inte i PR #3 och är lokala testversioner. Separat avgångsklartecken och passagerarutrop behålls. Nytt: vertikal stigning före kursändring, fasberoende bildspel, manuella touchvyer och grafisk brygga.

## Bridge på Advanced Pocket Computer

Bridge har nu mobilanpassat gränssnitt med fasta flikar **Hem / Plan / Nav / Mer**, även på den tidigare stationära datorn. HÅLL finns under Plan (aktiv/väntande färd) och Mer, inte som en röd huvudknapp. På Plan granskas destination, X/Z, markfrigång och slutkurs innan kaptenen väljer **Vänta på klartecken** (standard, föravgångsutrop) eller **Godkänn direkt** (ett uttryckligt klartecken, inget föravgångsutrop). Core genomför samma säkerhetskontroller och startar färdregistrering vid första tillåtna manöver, inte vid enbart planering eller klartecken. Befintliga godkända färder återvalideras efter Core-omstart.

Se [UI-riktlinjer](docs/architecture/ui-guidelines.md) och [Pocket-installation](boot/README.md#advanced-pocket-computer-som-bridge) för sparad roll, gemensam startup och automatisk Core-upptäckt. Flera Bridge-datorer kan ge förfrågningar; Core avgör. Core #2, Passenger och Audio behålls. Testning sker på `main`. Äldre avsnitt nedan beskriver tidigare Bridge-versioner och tvåstegsavgång.

## Nytt i v1.6.1

Automatisk lokal hinderundvikning med begränsade, lågfarstbaserade delmål. Hinder framför skeppet medför tidig bromsning, sidval, sväng och försök till återgång mot originaldestinationen. Misslyckad undanmanöver spärras, rutten bevaras. Se SUBLEVEL_BUILD_ADAPTATION.md för detaljer och begränsningar.

Fast statisk box 57 × 41 × 102 med separat preliminär propelleromslutning; dynamisk massa, masscentrum, tröghet, radar- och bromsgränser. Önskad krysshöjd Y185, lägre verifierad effektiv krysshöjd vid lyftbegränsning, sparad i blackbox. Inget nytt världsgränsskydd. Se byggdokumentationen och verifiera propelleromslutningen och flygprestandan i spelet innan expedition.

Se [SUBLEVEL_BUILD_ADAPTATION.md](SUBLEVEL_BUILD_ADAPTATION.md) för de 19 fasta radarenheterna, sparade automatiska periferinamn, geometrikorrigering och begränsningar. Ingen manuell namngivning krävs. Äldre beskrivningar av enradarsystemet nedan avser v1.6.0. Provflygning krävs innan expedition.

## Nytt i v1.6.0: blackbox och återupptagning

- Core skapar `/blackbox.txt` automatiskt. Filen är ett läsbart serialiserat Lua-dataobjekt (schema 1), inte en programfil. Den ersätts när fas, plan, klartecken, utropshistorik, ljudinställning, hållposition eller felstatus ändras. Ingen periodisk CSV-, motor-, brännar- eller händelseloggning. Tidigare `domination_logs/` raderas inte; exportera eller radera dem själv när de inte behövs. Live-telemetri till bryggan, Passenger och Audio fortsätter som tidigare.
- Sparar aktuell och underliggande flygfas, flygplan, uttrycklig avgångsbehörighet, plan-ID, X/Z, begärd markfrigång, slutkurs, senaste beräknade ankomsthöjd, senaste pose vid skrivning, färdtid vid checkpoint, felorsak, utropshistorik och ljudpreferens. PID-integratorer, motorbörvärden och tidigare nedstigningsbehörighet återställs **inte**.
- Vid omstart av en godkänd färd väntar Core på minst 3 sekunder stabil pose, fungerande motor-/brännarhälsa och en giltig nedåtradar. Färden återupptas via ny stabil stigning/kursinriktning eller ny ankomstprövning. Inget gammalt klartecken utfärdas för en väntande plan; WAIT_CLEARANCE bevaras, HÅLL och FAULT får inte återuppta färden. Oklara eller avbrutna planer håller aktuell pose vid uppstart i stället för att söka en gammal hållposition. Kaptenen kan avbryta återhämtningen med HÅLL.
- ARRIVED sparar fortsatt den beordrade destinationen. Om skeppet är kvar inom 0,35 block horisontellt och slutkursen är korrekt, prövas ankomstläge och höjd på nytt utan en onödig full stigning. Vid större förflyttning eller fel slutkurs återtar det positionen via normal DEPART, stabil krysshöjd, kursinriktning och kontrollerad nedstigning. Markfrigången valideras mot aktuell terräng; om terrängen ändrats kan ankomsthöjden därför ändras. Display/brygga visar ÅTERTAR POSITION; blackbox behåller den underliggande faktiska fasen och återvändningsflaggan. Ursprunglig ankomsttid fryses, och återvändning lägger inte till någon utropshändelse.
- Återhämtning är tyst. `audioSilent` stoppar pågående musik/tal och tömmer ljudkö vid nästa mottagna status. Tidigare utrop från en återläst plan hoppas över. När en tidigare godkänd men ännu inte avslutad resa fortsätter i normal flygfas får nya ordinarie händelser fortfarande spelas; vid återtagning efter ARRIVED spelas inga utrop under hela återfärden, även över en ytterligare omstart. Kaptenens UTROP PÅ/AV sparas över omstart.
- Blackbox skrivs med temporär fil, validering och transaktionsmarkör. En korrupt, ogiltig eller avbruten checkpoint spärrar avgång och automatisk återstart. Vid skrivfel försöker Core isolera gammal checkpoint så den inte kan råka återställa ett gammalt klartecken. Vid fullständigt filsystemfel där även isolering misslyckas måste operatören säkra skeppet och reparera lagringen innan omstart. Om en transaktion behöver återställas manuellt: säkra skeppet, avsluta Core, kopiera bort blackbox.txt och eventuella `.pending`, `.tmp`, `.bak`, `.invalid` från roten för granskning, och starta om till STANDBY. Registrera och godkänn därefter ny plan.
- Första installationen från en äldre version saknar tidigare checkpoint: Core börjar i STANDBY. Den kan inte gissa en tidigare destination eller ankomst. En ny flygplan och ett klartecken krävs första gången. Vid framtida uppdateringar måste `/blackbox.txt` behållas.
- Färdtid återställs från senaste checkpoint (inte varje sekund); tiden i oförändrad fas före omstart kan saknas. Sensorstatistik i RAM nollställs vid omstart. Blackbox är avsedd för tillståndsåterställning, inte fullständig haveriutredning.
- Blandad modemkorrigering ingår: Core öppnar Rednet på både trådlösa och direkt anslutna trådbundna modem. Kapten och passagerare kan använda endermodem samtidigt som ljuddatorn använder kabel.

Uppdatera samtliga fyra datorer enligt installationsavsnittet. Inga ändringar på hårdvarumappning, PID, ballongtrim, ljudfiler eller startup.lua behövs. Testa omstart och återtagning med fri flygkorridor. Ingen docknings- eller framåtriktad hinderidentifiering har lagts till.

## Havsnivåspärr (v1.6.0)

- Standard för vanlig Overworld: `seaLevelY=63`, `seaClearance=1`, `seaHullOffset=18` för LZ 01 (pose Y 89, markyta Y 70, frigång 1). Minsta beordrade posehöjd är Y 82, motsvarande skrovets lägsta punkt Y 64 vid plant skepp. Det effektiva ankomstmålet är det högsta av radarens terrängreferens plus begärd markfrigång och havsnivåspärren. Exempel: vid pose Y 82 med 30 block till havsbotten och 1 blocks beställd markfrigång blir skeppet FRAMME efter ordinarie positions-, kurs- och stabilitetskontroller. Radarens faktiska markfrigång visas fortfarande.
- Samma spärr gäller även HÅLL, väntande plan, återstart och den snabba gyrolopen. Under gränsen försöker skeppet stiga utan navigationsrotation eller framdrift; en väntande plan får inte avgångsklartecken. Brännarregleringen klampar gamla låga mål och undviker att minska gas vid sjunkning innanför bromssträckan. Nedstigningen bromsas före gränsen med `descentBrake` och `seaBrakeDelay=1` s. En ny ankomst kräver fortfarande giltig terrängradar; okända radarsvar ger inte behörighet att sjunka.
- Blackbox sparar den effektiva ankomsthöjden. Äldre sparade ankomster under gränsen prövas på nytt och återtas tyst utan nya passagerarutrop. Inga schemaändringar krävs.
- Y är `sublevel.getLogicalPose().position.y`, inte en garanterad mätning av hela skrovets lägsta punkt. LZ 01:s offset 18 utgår från kaptenens mätning med radarn på lägsta punkten. Kontrollera `seaHullOffset` enligt CALIBRATION.md om konstruktionen ändras; värdet 0 gäller endast en pose-referens vid skrovets lägsta punkt. Högre vattenytor, specialvärldar, serverstopp, otillräcklig lyftkraft och faktisk bromssträcka kan inte garanteras av programmet. Inställningen är inte en vatten- eller kollisionssensor. Testa säkrat innan fri provflygning.

## Passagerarutrop PÅ/AV

- På bryggans huvudmeny klickar kaptenen på **UTROP PÅ** eller **UTROP AV** för att växla. Knappen visar det läge som Core rapporterat; den bekräftar inte att ljuddatorn är ansluten. Knappen är spärrad utan aktuell Core-status eller om Core är av äldre version.
- När ljudet stängs av stoppas det pågående utropet inklusive musik och buffrat ljud när ljuddatorn tar emot nästa status. Kön töms och nya händelser under avstängningen hoppas över. När ljudet aktiveras igen spelas endast nya händelser; tidigare utrop startas inte om. Core inkluderar en revisionsräknare och en historikgräns så att missade statuspaket inte köar gamla utrop igen.
- Inställningen gäller även nya flygplan, HÅLL och sensoråterhämtning. I v1.6.0 bevaras inställningen vid omstart av **Core** i blackbox. Om enbart bryggan eller ljuddatorn startas om hämtas läget från Core. Utropen påverkar inte flygkontrollen. Manuell uppspelning med `wecruise_announcement` är ett separat testkommando och styrs inte av knappen.
- Uppdatera Core, Bridge och Audio från detta paket samtidigt. Passenger är oförändrad från Display Fix. Inga ändringar på ljudfiler eller startup.lua behövs. Stäng av programmen och säkra skeppet före byte av filer.

## Passagerarskärm 0.3.6 (displayfix till v1.5.3)

- Svenska Å, Ä och Ö hanteras både som UTF-8 (inklusive sammansatta accenter) och som CraftOS enbyteskodning. Redan förlorade tecken (`?`) i flygplanen kan inte återskapas; ange i så fall destinationsnamnet igen.
- KOORDINATER visar X och Z i samma vy, bredvid varandra på breda monitorer och staplade på smalare. Värdena visas med gemensamt vald teckenstorlek.
- BALLONGER visar en schematisk längsgående skeppsvy med de fyra zonerna i fysisk ordning (FÖR, MITT A, MITT B, AKTER). Fyllnad beräknas från uppmätt volym och zonkapacitet; okänd volym visas som `--`. På smalare monitorer förenklas diagrammet till rader. Literala värden i m3 visas när utrymmet räcker.
- Menyalternativen har en gemensam teckenstorlek och ett gemensamt typsnitt; vid otillräckligt utrymme används det inbyggda teckensnittet för hela knappgruppen.
- Färdprogression i procent visas endast under kryssning/ALT_HOLD, inte under kursinriktning.
- Displayfixen är inkluderad i v1.6.0.

## Nytt i v1.5.3

- `SENSOR_RECOVERY`: ogiltigt pose-anrop, för gammal pose eller ett intervall utanför 20–600 ms spärrar navigation, nollställer M1/M2/T1 och upphäver tidigare nedstigningsbehörighet. Flygplanens ID, planerade destination och utropshistorik bevaras. Första nya posen etablerar en ny derivatreferens; därefter krävs minst 3 sammanhängande sekunder med giltiga poseintervall och tillräckligt aktuell, felfri motor-/brännarhälsa för en aktiv färd. Nya fel nollställer den stabila väntetiden. Inga nya flygorder eller klartecken accepteras under återhämtningen, men HÅLL kan avbryta flygningen.
- Vid fortsatt sensorfel eller utebliven återhämtning inom 10 sekunder från avbrottets början (inklusive stabilitetsintervallet) låses FAULT. Verifierade hårdvarufel förblir omedelbara enligt befintliga hälsokontroller. Ett föråldrat hälsovärde under återhämtning räknas inte i sig som ett bekräftat hårdvarufel; aktuell hälsa krävs innan återgång. Efter timeout krävs nytt klartecken för ny färd, även om sensorvärdena återkommer. HÅLL kan återställa felstatus när återhämtningen är avslutad.
- Återgång till flygning: DEPART behåller sin ursprungliga kurs och kräver en ny sammanhängande stigningsdwell; CRUISE/ALT_HOLD går via REALIGN; DESCEND går via ALIGN och ny ankomstprövning; ARRIVED prövas via återtagningslogiken i v1.6.0. Inget dubbelutrop, och en väntande flygplan får aldrig automatiskt avgångsklartecken. Återhämtning innebär inte att skeppet kan förflyttas säkert utan giltiga sensorer.
- Under sensoravbrott hålls senaste gasbörvärden och S-propellrarnas senaste styrvärden tills giltig pose finns. Med ny giltig pose försöker S-propellrarna stabilisera pitch/roll och höjd utan beordrad nedstigning; yaw och framdrift är spärrade tills återhämtningen är klar. Gas kan fortfarande fysiskt fyllas/tömmas mot de gamla börvärdena. Vid total server-/chunkpaus kan ingen kod verkställas och inga motorvärden skrivas förrän exekveringen och periferierna svarar igen. Tiderna mäts i CraftOS `os.clock()`, inte en oberoende väggklocka.
- Sammanlagd avbrottstid, antal, lyckade återhämtningar och timeouts sänds som live-status; fasbyten sparas i blackbox, inte CSV.
- Bryggan: anpassad för 51×19 teckenceller; fast WE-logotyp, samma inbyggda teckensnitt på alla knappar, jämnhöga klickytor, tvåkolumners telemetrikort och tre DATA-sidor (flygdata, systemdata, feldiagnostik). Felorsaken har prioritet framför kvittenser. För långa hårdvarufel visar DATA → NÄSTA → NÄSTA mer text; senaste felorsaken finns även i blackbox. Anslutningskvittens ersätter den gamla Awaiting core-texten. Senast kända värden markeras vid ogiltig pose. Datorns egen skärm och mus används; endast formulärfält redigeras med tangentbord. Passenger visar STABILISERAR vid SENSOR_RECOVERY.
- Uppdatera Core, Bridge och Passenger från respektive mapp. Befintliga startup.lua och DFPWM-filer behålls. De individuella ballongparametrarna är oförändrade. Provflyg först i fri korridor med möjlighet att säkra skeppet; provocera inte avsiktligt bort sensorer i fri flykt.

## Nytt i v1.5.2 (bibehållet)

- Fyra individuella automatiska börvärden: FORE, MID_A, MID_B och AFT. Båda mittzonerna bidrar nu till långsam pitchtrim. De tidigare sammanslagna mittkommandona har tagits bort i det nya läget.
- Fördelaren använder en gemensam totalvolym från höjdregleringen och två separata längsgående differenser. Den modellerade pitchtrimmen är `endTrim + gasMidLever * midTrim`. I standardkonfigurationen är hävarmsförhållandet `1/3` en försiktig uppskattning, inte en uppmätt skrovgeometri. Mittparet får önskat bidrag på 30 % av den ekvivalenta trimvolymen, upp till 250 m³ per zon. Total ekvivalent pitchtrim begränsas som tidigare till 850 m³.
- När ordinarie volymutrymme räcker bevaras totalvolymen. Nära full fyllning används endast den tidigare villkorade reservbudgeten, sammanlagt högst 400 m³, fördelad över båda paren. Den får inte förbrukas vid sjunkning, stigning utanför höjdmarginalen, otillräcklig vertikal reserv, fel eller ofullständig återkoppling. Regulatorn försöker återställa volymen när reserven återkallas. Både zon- och per-brännarslew finns kvar; en gemensam heltalsavrundning bevarar totalen för de planerade zonbörvärdena. Faktisk volym kan fortfarande avvika under asynkron fyllning och brännarskrivningar.
- Integratorn fryser när någon av pitchkanalerna släpar för mycket, när återkoppling saknas eller när den snabba mixern mättas. Propellrarna står fortfarande för snabb stabilisering, roll och yaw. Fyra längsgående zoner kan inte ge oberoende rollmoment.
- Intern reglerdiagnostik innehåller gasEndTrim, gasMidTrim, gasActualEndTrim, gasActualMidTrim och separat reservåtgång. I v1.6.0 sparas dessa inte som tidsserier på disk.
- För jämförelse/återgång: sätt `gasIndependentZones=false` i domination_config.lua med Core avstängd och skeppet säkrat. Starta sedan om. Den gamla fördelaren och lika mittbörvärden återställs.
- Provflyg med fri korridor, verifierad polaritet och tillräcklig lyftreserv. Det finns ingen uppmätt mitt-hävarm eller verifierad förbättring av den verkliga flygdynamiken ännu.

## Nytt i v1.5.1 (bibehållet)

- Under DEPART håller Core avgångspositionen och den ursprungliga kursen. Skeppet stiger till `cruiseY` (226 i befintlig konfiguration); om det redan är högre används avgångshöjden, begränsad av höjdvakten. Radar-/gasvillkor kvarstår. Kursändring tillåts först inom 1 block från målhöjden, med |vy| högst 0,25 block/s, horisontell fart högst 0,3 block/s, tilt under 2 grader, yaw rate högst 0,5 grader/s och kurshållning inom 5 grader i minst 2 sekunder. Avbrott i villkoren nollställer väntetiden. Små stabiliserings- och positionskorrigeringar får fortfarande göras under stigningen. Om radarn försvinner hålls höjden och kursändringen spärras.
- Passagerarskärmen har den roterande varumärkesrubriken WeCruise, En del av WeAB Group och LZ 01 Domination. Destination och flygfas visas separat. Bildspelet anpassas efter flygfas. Procent visas bara under kryssning; vid ankomst visas istället FRAMME, färdtid, markfrigång och kurs. Färdtid fryses vid första bekräftade ankomst.
- Tryck på WE-logotypen för att öppna statistikmenyn. Välj koordinater (X och Z), höjd, markfrigång, fart, kurs, avstånd, ETA, färdtid, ballongstatistik eller motorvarv. Vyerna uppdateras kontinuerligt utan att rotera. Ballongvyn visar fyllnadsgrad per zon i fysisk ordning; motorvarv är kommenderad RPM, inte separat uppmätt propellerhastighet. På mindre monitorer delas menyn upp i sidor. Tryck på WE igen för att återgå till bildspelet. På mycket små monitorer kan detaljer behöva visas förenklat; använd helst en större avancerad monitor.
- Bridge körs enbart på den avancerade datorns inbyggda skärm (51x19 teckenceller). Ingen extern monitor behövs eller används. Gränssnittet har WE-logotyp, samma färgpalett och klickbara knappar. Alla menyval, bekräftelser och avbrott sker med vänster musklick. Tangentbordet används enbart för att skriva flygdata, redigera formulärfält och slutföra dem med Enter. Formuläret visas i samma grafiska gränssnitt. Klicka SPARA eller AVBRYT efter inmatning. Avgångsklartecken ges separat (AVGÅ eller AVBRYT). HÅLL är fortfarande omedelbart. DATA visar kompletterande flygtelemetri. Bekräftelseytor spärras vid länkförlust och avgångsorder binds till exakt plan-ID.


## Avgångsstabilisering – korrigering efter provflygning

När Core är nära Y=185 men visar `LIFT_LIMITED` kan reservtimern ha nollställts av parallellt uppdaterad ballong-/fysiktelemetri. Färskhet bedöms nu mot avläsningens faktiska utvärderingstid. Core visar `Target Y`, `VY`, kollektiv RPM, reservorsak/tid och `Depart gate`. Krysshöjdens stabiliseringstolerans är 1,5 block; lyftreserv (under 52 RPM i fem sekunder), vertikalhastighet, radar och övriga avgångsvillkor är oförändrade. Nära målhöjden använder den långsamma gasregleringen filtrerat kollektivbehov för att avlasta lyftpropellrarna istället för att följa små vertikala svängningar; vid större avvikelse eller radarbegränsning används ordinarie reglering. Ändringen är inte fysiskt provflugen. Regressionstester finns i `tests/expedition.lua`.

## Automatisk uppdatering vid start

Se [boot/README.md](boot/README.md) för commitbaserad installation, reservversion, datamigrering och startkommandon. Efter första bekräftade GitHub-starten ligger programmen enbart i versionskataloger och permanent data i `/data/` samt `/audio/` på ljuddatorn. Nedanstående manuella instruktioner beskriver den tidigare rootinstallationen och engångsövergången.

## Installation

Säkerhetskopiera världen, program och loggar. Säkra skeppet och avsluta gamla Core före filbytet. Kopiera alla programfiler från respektive mapp till respektive dators rot. Varje dator behöver ett direkt anslutet modem; ljuddatorn behöver också en högtalare. Kör `domination_preflight` på Core före flygning och följ [kalibreringsguiden](CALIBRATION.md).

| Dator | Mapp | Startkommando (exempel-ID) |
|---|---|---|
| Core #2 | `core/` | `domination_core 0` |
| Bridge #0 | `bridge/` | `domination_bridge 2` |
| Passenger #1 | `passenger/` | `domination_display 2` |
| Audio (valfritt ID) | `audio/` | `domination_audio 2` |

Starta Core, Bridge, Passenger och Audio innan du planerar flygningen. Audio-ID behöver inte konfigureras i Core. Ett andra argument till ljudprogrammet kan välja en specifik högtalare. Ljuddatorn är endast mottagare och inga ljudfel kan spärra flygning. Startprogram kan vid behov läggas i `startup.lua` på respektive dator, exempelvis `shell.run('domination_audio','2')`.

## Bryggans tvåstegsavgång

1. Klicka LÄNK på datorns skärm för att kontrollera länken.
2. Klicka PLANERA på datorns skärm. Ange destinationens X, Z, markfrigång, namn och ankomstriktning (`north`, `south`, `west`, `east`, eller blankt för inflygningskursen). Bekräfta varje formulärfält med Enter på tangentbordet. Klicka därefter SPARA på datorns skärm.
3. Core håller sin aktuella position/höjd. Passenger visar `NÄSTA: <namn>` och `INVÄNTAR KLARTECKEN`. En sparad plan startar aldrig resan i sig. Första ljudutropet kan nu spelas.
4. Klicka AVGÅNG på datorns skärm. Kontrollera destination och fri flygkorridor. Klicka på AVGÅ för att godkänna just den plan som visas. Core kontrollerar att plan-ID fortfarande stämmer samt att pose, motor- och brännarhälsa är aktuella. Därefter sker vertikal stigning till stabil krysshöjd innan kursändring och framdrift.
5. HÅLL avbryter plan eller aktiv flygning och försöker bromsa/hålla position. STÄNG stänger bara bryggkonsolen. En ny plan kan ersätta en väntande plan; under aktiv flygning måste man först trycka HÅLL. En äldre `go`-order från en gammal brygga tolkas endast som planering, aldrig som klartecken.

Planer sparas i blackbox över omstart. En väntande plan kräver fortfarande kaptenens godkännande; tidigare godkänd flygning kan återupptas automatiskt. Vanlig omstart av Bridge/Passenger påverkar inte Core. Radarn mäter marken under skeppet och upptäcker inte hinder framför skeppet. Testa först en kort fri rutt.

## Passagerarutrop

Kopiera Lua-filerna i `audio/` till roten på ljuddatorn. Lägg till dina egna DFPWM-ljudfiler (48 kHz mono); ljudfiler ingår inte i testpaketet. Mappnamnet är avsiktligt `announcments` enligt installationen.

```
/
  domination_audio.lua
  domination_audio_events.lua
  domination_audio_player.lua
  domination_bus.lua
  wecruise_announcement.lua
  music.dfpwm
  announcments/
    before_departure.dfpwm
    departure.dfpwm
    before_arrival.dfpwm
    descent.dfpwm
    arrival.dfpwm
```

| Ljudfil | Utlösare i Core |
|---|---|
| before_departure.dfpwm | En ny giltig plan har registrerats. |
| departure.dfpwm | Kaptenens klartecken har godkänts och avgångsproceduren kan börja (väntar på radar om avgången är radarspärrad). |
| before_arrival.dfpwm | Ruttens horisontella längd vid klartecken var strikt över 2000 block, och återstående horisontell sträcka har nått högst 1000 block under färden. |
| descent.dfpwm | Faktisk övergång till DESCEND efter ankomstspärren. |
| arrival.dfpwm | ARRIVED efter befintlig stabilitetskontroll. |

Händelser följer med de vanliga statuspaketen i en ordnad lista per plan-ID. Varje händelse spelas högst en gång per plan medan ljudprogrammet kör; tillfällig förlust av radar under DESCEND ger inte ett nytt utrop när nedstigningen återupptas. Missade statuspaket kan återhämtas från nästa snapshot av samma plan. Vid avbruten eller ersatt plan stoppas pågående utrop och kön rensas (förutsatt att ny status når ljuddatorn). Start mitt i en aktiv flygning spelar inte historiska utrop, men start med en väntande plan kan spela dess förhandsutrop igen. Core sparar händelsehistoriken i blackbox, inte en kvittens på exakt uppspelning. Vid omstart av Core hoppas tidigare händelser över.

Ljudsekvens per utrop: 1,5 s fade in, 10 s musik på full inställd nivå (70 % PCM), 1 s ducking, rösten på 85 % med musik på 10 %, 1 s återställning, 10 s musik, 2 s fade out. Högtalarens volymparameter är 3. Total tid: röstens längd + 25,5 s. Musiken loopas vid behov. Ett utrop startar sin musiksekvens vid händelsen, själva rösten börjar 12,5 s senare om kön är tom. Utrop köas i händelseordning utan överlapp; om kaptenen ger klartecken innan föregående utrop är klart kan nästa utrop spelas fördröjt. Flygningen inväntar inte ljuddatorn. Vänta gärna tills förhandsutropet är klart innan avgångsklartecken ges.

Manuellt ljudtest, utan flygorder:

```
wecruise_announcement /music.dfpwm /announcments/before_departure.dfpwm
```

Kör inte det manuella programmet samtidigt med det automatiska programmet på samma högtalare. Ljudfiler saknas/är tomma: musik är obligatorisk vid start, enskilda saknade utrop loggas och hoppas över. DFPWM kräver ca 6000 byte per sekund (360 kB/minut). Kontrollera ledigt utrymme för alla ljudfiler; om de inte ryms behöver datorn större lagringskvot eller en anpassad filplacering. Maximal högtalarvolym garanterar inte täckning i hela skeppet.

## Testa och verifiera

- Planera en kort resa. Kontrollera att skeppet ligger kvar och displayen visar nästa mål.
- Kontrollera att before_departure spelas, men att skeppet inte lyfter förrän AVGÅNG följt av AVGÅ på bryggdatorns skärm.
- Prova att ändra en väntande destination och att avbryta med HÅLL. Kontrollera att ingen gammal avgångsbehörighet finns kvar.
- Flyg en kort rutt och kontrollera departure, descent och arrival. Ingen before_arrival vid högst 2000 block.
- Flyg därefter en rutt över 2000 block och kontrollera att before_arrival börjar sin musiksekvens runt 1000 block från målet.
- Kontrollera att gamla tangentbordsgenvägar, Escape och skrivna bekräftelseord inte styr bryggan. Endast formulärinmatning med tangentbord ska fungera.
- Kontrollera att ljudvolymen räcker, att ljudfilerna spelar upp rent och att displaytexten får plats.

Kör testsviten från paketets rot med `texlua`:

```sh
texlua tests/flight.lua
texlua tests/integration.lua
texlua tests/integration.lua yield
texlua tests/zones.lua
texlua tests/blackbox.lua
texlua tests/v140.lua
texlua tests/v150.lua
texlua tests/v151.lua
texlua tests/real_world_survey.lua
texlua tests/v152.lua
texlua tests/v153_display.lua
texlua tests/audio_switch.lua
texlua tests/sea_floor.lua
```

Se `TEST_RESULTS.txt` för utförda simuleringar. Den ursprungliga [tekniska flygreferensen](https://github.com/Crispy-Monke-eSports/WeCruise/blob/main/FLIGHT-REFERENCE.md) finns kvar på GitHub. Den äldre flygloggsdokumentationen gäller inte längre; vid felsökning skicka `blackbox.txt` och skärmbilder från Core/bryggans DATA.

Kaptenen har bekräftat att v1.5.0 fungerade i Minecraft före justeringen av ankomstutropets avståndsgränser. v1.5.3 har testats med simulerade periferier, tidsavbrott, musklick och touchhändelser, inte i Minecraft. Kontrollera särskilt fysisk stigning, att kursändring väntar på höjd/dwell, bryggdatorns layout och musklick, passagerarmonitorns touch och tangentbordsinmatning.

## Inventering av skeppet i den riktiga världen

Inventering v1.3: 7/7 markerade motorer, 4/4 zoner, 0 varningar. Motor-ID,
12 propellerlager, radar och samtliga 42 brännarnamn matchar grundkonfigurationen.
MID_A är den främre mittballongen (suffix 3–5); MID_B är den bakre (0–2).
Zonkartans etiketter har därför bytt plats. I v1.5.2 är mittbörvärdena separata. Ingen ändring av PID, polariteter eller motorgränser. Massa vid inventeringen: 13323,75; ballongkapacitet: 13500 m³.

Rapporten är inte en flygkalibrering: kontrollera fysisk motorpolaritet, yaw,
markfrigång och lyftreserv enligt CALIBRATION.md innan första flygningen.
De tillfälliga märk- och förberedelsevärdena är inte flygvärden.
Återställningsfilen innehåller 500 m³ på 38 brännare och ska inte användas
med aktiva brännarsignaler. Återställ inte alla till 500 med skeppet fritt.
Spara återställningsfilen separat; om återställning behövs ska de 38
icke-märkta signalerna vara avstängda före `domination_ship_survey restore`.
Kör preflight medan skeppet fortfarande är säkrat. Börja med låg fart
och verifiera att marken och flygkorridoren är fria.

## WeCruise 2.0 – pågående migration på main

Se [migrationsstatus](docs/architecture/migration-status.md), [Flight Recorder](docs/recorder/README.md) och [kommandoprotokoll v3](docs/protocol/command-v3.md). Ändringarna är under utveckling; aktuell CI är diagnostik, inte bevis på fysisk flygprestanda. Core och Bridge behöver köra kompatibel kommandoversion; låt bootloadern synkronisera klienterna från Core innan nya flygorder ges.
