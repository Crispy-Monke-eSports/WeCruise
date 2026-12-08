# LZ 01 Domination – Flight Data Recorder (FDR)

Detta är en separat analys-blackbox. `/data/blackbox.txt` (äldre installationer `/blackbox.txt`) är fortfarande den säkerhetskritiska återstartskontrollpunkten. FDR får inte styra motorer, godkänna flygplan, eller ändra den kontrollpunkten.

## Livscykel

- Startar efter att kaptenens plan har accepterats och kontrollpunkten sparats. Även väntetiden före avgång registreras.
- Samma flyg-ID återupptas efter omstart, med ny session och tydlig restart-händelse; om tidigare logg saknas markeras den som partiell. En färdig ankomstlogg bevaras vid senare omstart.
- Vid ankomst spelas ytterligare 30 sekunder in för att upptäcka höjdpendling. Återkallad ankomst nollställer avslutstimern och registreringen fortsätter tills en ny stabil ankomst eller ett avbrott. Vid avbrott eller fel avslutas loggen med orsak. Ny accepterad flygplan ersätter föregående logg (exportera först om den ska sparas).
- Inga extra radaranrop eller motoranrop görs för FDR; loggarna hämtas från befintlig telemetri. Snabbloopen kopierar begränsade data till RAM, en egen coroutine serialiserar och skriver. Diskfel stänger av registrering utan att avsiktligt påverka flygningen. Kontinuerlig loggning kan ändå kosta server-CPU; verifiera loopfrekvens i Minecraft.

## Filer och datainnehåll

```text
/data/flight_recorder/
  flight.json      # ID, plan, commit, konfiguration, geometri och utrymmesbudget
  events.jsonl    # kaptenskommandon, svar, beslut, fel, återhämtning, fasbyten
  timeline.jsonl  # 1 Hz sammanhängande tidslinje: status, mål, mission
  control.jsonl   # upp till 10 Hz: pose, quaternion, råa och valda hastigheter,
                  # motororder, vertikala mål, PID/trim, radarskydd, skrivfel
  radar.jsonl     # upp till 2 Hz: alla 19 strålars råvärde/typ, träffpunkter,
                  # gruppfrigång, central frigång, begränsande sensor, scan pose
  systems.jsonl   # upp till 1 Hz: 42 brännare, ballongzoner, gasplan,
                  # motorfeedback, bearings, thrust, fysik, tröghet, bromsmodell
  final.jsonl     # terminalt resultat, slutstatus, bortfall och utrymme
```

Varje JSONL-rad är ett objekt med schema, flightId, session, seq, t (os.clock i sekunder inom datorns uppstart), utc (epoch ms om tillgänglig), kind och data. Sortera per session/seq, eller utc där tillgängligt; streamarnas fysiska ordning är inte gemensam. Sensorernas egna tidsstämplar är kvar. Core visar FDR-status, MB och droppar i terminalen. `wecruise_commit` sätts av den nya bootloadern; äldre bootloaders identifieras i första hand via rollens lokala module path. Vid manuell rootinstallation kan commit-fältet saknas. Inga ändringar av startup krävs.

## Hård gräns och begränsningar

100 MB betyder **100 000 000 bytes totalt** för recorder-filerna, inte per fil. En separat budget per stream reserverar utrymme för händelser och slutresultat. I praktiken begränsas budgeten även av CraftOS lediga utrymme: 256 KiB lämnas för andra program/kontrollpunkter, 64 KiB för metadata. Vanlig CC:Tweaked-kvot kan vara avsevärt mindre än 100 MB; öka serverns datorlagringskvot om behövligt. Befintliga ljudfiler och återstartskontrollpunkter räknas inte in i recorder-budgeten och tas aldrig bort.

När en stream fyller sin budget minskar den periodiska samplingsfrekvensen exponentiellt. Ingen tidig data raderas under flygningen. Vid extremt långa resor kan en stream slutligen bli full: ytterligare data utelämnas och räknas, inte överskrida gränsen. Händelser och slutrapport har egna budgetar, men inte obegränsade. RAM-köer är begränsade; överskridanden räknas. Avbruten skrivning eller hård avstängning kan lämna en ofullständig rad eller förlora väntande RAM-data. Läsaren ska inte behandla saknade värden som noll. `PARTIAL` och `LIMIT` betyder att allt inte kunnat sparas.

## Export och analys

Kopiera hela `/data/flight_recorder/` från Core-datorns lagring innan nästa flygplan. Filerna är vanliga textfiler; använd serverns filesystem, en monterad disk med tillräcklig kvot eller annan filöverföring. Inga data skickas till GitHub automatiskt.

```sh
python3 tools/analyze_flight.py path/to/flight_recorder
python3 tools/analyze_flight.py path/to/flight_recorder --csv timeline.csv
```

Verktyget läser JSONL stegvis, rapporterar fasbyten, beslut, fel, extrema värden, saknade/trasiga rader och exporterar den kompakta tidslinjen till CSV. Det kör inte loggfilernas innehåll som kod.

## Tester

`texlua tests/flight_recorder.lua` testar bytegräns, reservutrymme, kopierade snapshots, planering, omstart, avslut, ny flygplan och isolerad diskfailure med mock-FS. `texlua tests/integration.lua fixed` kör Core med mockade periferier. Provflygning krävs för verklig sampling, CPU-belastning och radarvärden.
