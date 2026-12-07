# WeCruise – LZ 01 Domination, v1.5.1 Computer UI – nya skeppet (lokal testversion)

Baserad på slutpaketet v1.5.0 (PR #2, commit `07ee54c3f8cfd18ae6b74af5beeb2ccabd856cba`). Ingen ny PR eller ändring på GitHub. Separat avgångsklartecken och passagerarutrop behålls. Nytt: vertikal stigning före kursändring, fasberoende bildspel, manuella touchvyer och grafisk brygga.

## Nytt i v1.5.1

- Under DEPART håller Core avgångspositionen och den ursprungliga kursen. Skeppet stiger till `cruiseY` (226 i befintlig konfiguration); om det redan är högre används avgångshöjden, begränsad av höjdvakten. Radar-/gasvillkor kvarstår. Kursändring tillåts först inom 1 block från målhöjden, med |vy| högst 0,25 block/s, horisontell fart högst 0,3 block/s, tilt under 2 grader, yaw rate högst 0,5 grader/s och kurshållning inom 5 grader i minst 2 sekunder. Avbrott i villkoren nollställer väntetiden. Små stabiliserings- och positionskorrigeringar får fortfarande göras under stigningen. Om radarn försvinner hålls höjden och kursändringen spärras.
- Passagerarskärmen visar varumärket `En del av WeAB Group` och anpassar bildspelet efter flygfas. Procent visas bara under kursinriktning/kryssning; vid ankomst visas istället FRAMME, färdtid, markfrigång och kurs. Färdtid fryses vid första bekräftade ankomst.
- Tryck på WE-logotypen för att öppna statistikmenyn. Välj X, Z, höjd, markfrigång, fart, kurs, avstånd, ETA, färdtid, ballongstatistik eller motorvarv. Vyerna uppdateras kontinuerligt utan att rotera. Ballongvyn visar fyllnadsgrad per zon; motorvarv är kommenderad RPM, inte separat uppmätt propellerhastighet. På mindre monitorer delas menyn upp i sidor. Tryck på WE igen för att återgå till bildspelet. På mycket små monitorer kan detaljer behöva visas förenklat; använd helst en större avancerad monitor.
- Bridge körs enbart på den avancerade datorns inbyggda skärm (51x19 teckenceller). Ingen extern monitor behövs eller används. Gränssnittet har WE-logotyp, samma färgpalett och klickbara knappar. Alla menyval, bekräftelser och avbrott sker med vänster musklick. Tangentbordet används enbart för att skriva flygdata, redigera formulärfält och slutföra dem med Enter. Formuläret visas i samma grafiska gränssnitt. Klicka SPARA eller AVBRYT efter inmatning. Avgångsklartecken ges separat (AVGÅ eller AVBRYT). HÅLL är fortfarande omedelbart. DATA visar kompletterande flygtelemetri. Bekräftelseytor spärras vid länkförlust och avgångsorder binds till exakt plan-ID.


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

Planer ligger i Core-minnet och sparas inte över omstart. Om Core startas om behöver kaptenen planera och godkänna igen. Vanlig omstart av Bridge/Passenger påverkar inte Core. Radarn mäter marken under skeppet och upptäcker inte hinder framför skeppet. Testa först en kort fri rutt.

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

Händelser följer med de vanliga statuspaketen i en ordnad lista per plan-ID. Varje händelse spelas högst en gång per plan medan ljudprogrammet kör; tillfällig förlust av radar under DESCEND ger inte ett nytt utrop när nedstigningen återupptas. Missade statuspaket kan återhämtas från nästa snapshot av samma plan. Vid avbruten eller ersatt plan stoppas pågående utrop och kön rensas (förutsatt att ny status når ljuddatorn). Start mitt i en aktiv flygning spelar inte historiska utrop, men start med en väntande plan kan spela dess förhandsutrop igen. Ingen uppspelningshistorik sparas på disk.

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
texlua tests/zones_logging.lua
texlua tests/v140.lua
texlua tests/v150.lua
texlua tests/v151.lua
```

Se `TEST_RESULTS.txt` för utförda simuleringar. Den ursprungliga [tekniska flygreferensen](https://github.com/Crispy-Monke-eSports/WeCruise/blob/main/FLIGHT-REFERENCE.md) finns kvar på GitHub. Flygloggen är oförändrad bortsett från versionsmetadata, nya faser och loggade plan-/klarteckenorder. Exportera hela `domination_logs/session_NNNN/` efter test.

Kaptenen har bekräftat att v1.5.0 fungerade i Minecraft före justeringen av ankomstutropets avståndsgränser. v1.5.1 har testats med simulerade periferier, musklick och touchhändelser, inte i Minecraft. Kontrollera särskilt fysisk stigning, att kursändring väntar på höjd/dwell, bryggdatorns layout och musklick, passagerarmonitorns touch och tangentbordsinmatning.

## Inventering av skeppet i den riktiga världen

Inventering v1.3: 7/7 markerade motorer, 4/4 zoner, 0 varningar. Motor-ID,
12 propellerlager, radar och samtliga 42 brännarnamn matchar grundkonfigurationen.
MID_A är den främre mittballongen (suffix 3–5); MID_B är den bakre (0–2).
Zonkartans etiketter har därför bytt plats. Båda mittzonerna får fortfarande
identiska börvärden. Ingen ändring av PID, polariteter, gasreglering eller
motorgränser. Massa vid inventeringen: 13323,75; ballongkapacitet: 13500 m³.

Rapporten är inte en flygkalibrering: kontrollera fysisk motorpolaritet, yaw,
markfrigång och lyftreserv enligt CALIBRATION.md innan första flygningen.
De tillfälliga märk- och förberedelsevärdena är inte flygvärden.
Återställningsfilen innehåller 500 m³ på 38 brännare och ska inte användas
med aktiva brännarsignaler. Återställ inte alla till 500 med skeppet fritt.
Spara återställningsfilen separat; om återställning behövs ska de 38
icke-märkta signalerna vara avstängda före `domination_ship_survey restore`.
Kör preflight medan skeppet fortfarande är säkrat. Börja med låg fart
och verifiera att marken och flygkorridoren är fria.
