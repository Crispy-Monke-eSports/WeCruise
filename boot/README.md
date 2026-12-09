# WeCruise – uppdatering vid start

Säkra skeppet innan installation/omstart. Efter merge, på varje dator:

```sh
wget https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/main/boot/wecruise_boot.lua /wecruise_boot.lua
```

Säkerhetskopiera startup.lua. Konfigurera varje dators roll en gång i CraftOS:

| Dator | Engångskommando |
|---|---|
| Core | `set wecruise.role core` |
| Bridge (alla) | `set wecruise.role bridge` |
| Passenger | `set wecruise.role passenger` |
| Audio | `set wecruise.role audio` |

På samtliga datorer används därefter samma startup.lua:

```lua
shell.execute("/wecruise_boot.lua")
```

Audio och Passenger kan vid behov spara ett perifernamn med `set wecruise.peripheral <namn>`. Core behöver inget kapten-ID. Bridge, Audio och Passenger hittar Core genom dess status-/närvaromeddelanden. En tidigare upptäckt Core sparas för offlineuppstart; om en ny Core upptäcks vid nästa uppstart används den. Om flera Core syns samtidigt stoppas upptäckten för att inte välja godtyckligt. Om ingen tidigare Core finns väntar klienten på upptäckt. Ingen flygorder tillåts utan aktuell Core-session.

Alla aktuella Bridge-klienter kan skicka förfrågningar. Core har ensam flygbehörighet, en global kö, avsändarspecifika sekvenser och adresserade kvittenser. En orderrevision skyddar samtidiga ändringar; HÅLL har alltid prioritet. Ingen kaptenöverlåtelse behövs. Äldre Bridge-versioner kan under övergången använda ett uttryckligt gammalt kapten-ID genom det gamla Core-startkommandot. Gamla numeriska startargument fungerar fortfarande som kompatibilitetsval, men kringgår automatisk upptäckt.

## Advanced Pocket Computer som Bridge

Installera den nya bootloadern på Pocket med modem och ange `set wecruise.role bridge`. Använd samma startup.lua som ovan. Core och Pocket kan ha vilka dator-ID:n som helst; det finns inget exklusivt kapten-ID i den normala konfigurationen. Flera Pocket och stationära Bridge-datorer kan användas samtidigt.

Befintliga datorer med A/B-bootloader (revision 1 eller senare) migreras automatiskt. Vid ordinarie uppstart hämtas revision 3 eller senare; nästa uppstart provar den nya slotten. Efter bekräftad appstart sparas rollen och startup.lua ersätts med `shell.execute("/.wecruise/launch.lua")`. Originalet sparas en gång som /startup.lua.wecruise.bak. Ingen manuell redigering behövs. Äldre root-loader utan A/B behöver fortfarande uppgraderas manuellt en gång. Säkra skeppet före omstart.

Ender Modem håller inte Core-chunken laddad. Förlorad klientlänk stoppar inte en redan godkänd färd. Ett okänt ordersvar skickas inte om som ny order automatiskt. Samma Core-ID kan återanslutas när det återkommer; byte av fysisk Core-dator upptäcks vid klientens nästa uppstart. Ingen annan dator startar om Core.

## Livscykel

- GitHub main kontrolleras via API; hämta bara den egna rollens Lua-filer från exakt samma commit-SHA. Samma bekräftade SHA startar direkt. Vid nätfel, timeout (12 s i CraftOS), saknad eller ogiltig fil, diskuppdateringsfel eller fel före exekvering: behåll/starta senast bekräftad fungerande SHA.
- Alla filer kontrolleras för storlek och Lua-syntax, återläses från disk och installeras i /.wecruise/versions/ROLE/<full SHA>. Tillfällig .partial-SHA är inte en startbar version. Versionskataloger isoleras med cc.require; ingen fallback till andra rollmoduler.
- Föregående commit och originalet tas inte bort förrän applikationen signalerat lyckad initiering och en verifierad .ready-markör skrivits. Core kräver fungerande motorreglering, hårdvaruhälsa och giltig checkpoint utan återhämtning/fault; Bridge och Passenger kräver lyckad första ritning; Audio kräver initialisering. Detta ersätter inte flygprov.
- Om en kandidat kraschar eller avslutas efter att den börjat exekvera men före bekräftelse gör bootloadern en automatisk omstart om en fungerande tidigare version finns. Operatörens avbrott (Terminated) startar inte om datorn automatiskt. Kandidatens .trying-markör hindrar ny provstart av samma SHA; tidigare bekräftade version används. En applikation som fortsätter köra men inte blir klar avslutas inte automatiskt (särskilt viktigt för Core). Inga två Core-instanser i samma process. Efter utredning kan .trying tas bort manuellt, eller en ny commit publiceras. Ingen automatisk rollback efter bekräftelse. Den närmast föregående bekräftade versionen behålls som lokal reserv; äldre versioner rensas. En manuell återgång av Core måste fortfarande hantera checkpointkompatibilitet och säkert driftläge.
- set wecruise.autoupdate false stänger av både nätkontroll vid start och synkroniserad klientuppdatering. true aktiverar igen. Bootloaderns A/B-uppdatering följer samma inställning.
- Vid framtida schemaändringar måste blackbox och nätprotokoll förbli kompatibla mellan på varandra följande commits. Datorerna kan tillfälligt ligga på olika commits under synkronisering.

## Synkronisering från Core

När Core har bekräftat sin egen programversion annonserar bootloadern den fullständiga commit-hashen var femte sekund på ett separat Rednet-protokoll. Bridge, Passenger och Audio accepterar bara begäran från det Core-ID som upptäckts vid start (eller ett uttryckligt kompatibilitets-ID). Klienten hämtar och validerar sin roll från exakt samma commit medan den befintliga versionen fortsätter köras. Först efter lyckad hämtning sparas en engångsbegäran och klienten startar om till den validerade versionen utan att fråga main igen. Vid fel fortsätter den befintliga versionen; nytt försök tidigast efter 60 sekunder. En kandidat som misslyckats med start provas inte automatiskt igen. Core startas aldrig om av en annan dator.

Normal manuell uppstart kontrollerar fortfarande main; en klient kan därför tillfälligt ligga före Core och därefter synkroniseras tillbaka till Cores bekräftade commit. Uppdateringsprotokollet är inte kryptografiskt autentiserat; det förlitar sig på Core-upptäckt och Rednet-ID:n i skeppets privata nätverk.

Alla steg visas i terminalen: vald commit, manifest, filhämtning, syntaxkontroll, datamigrering, aktivering, rensning och fel/återgång. Core visar dessutom ändrade synkroniseringsstatusar från klienterna. Inga loggfiler skapas. Under körning kan programmets normala terminalritning snabbt ersätta en statusrad.

**Engångsuppdatering av bootloadern:** endast datorer som saknar A/B-stöd behöver uppdatera root-bootloadern manuellt. Säkra skeppet innan uppdatering; klienterna kan vara kortvarigt otillgängliga och ett pågående ljudutrop kan avbrytas.

## Permanent data

```text
/startup.lua
/wecruise_boot.lua
/.wecruise/versions/ROLE/<commit-SHA>/
/data/
  blackbox.txt
  blackbox.txt.pending / .tmp / .bak / .invalid (om de finns)
  domination_logs/
  domination_preflight.txt
/audio/                       (ljuddator)
  music.dfpwm
  announcements/
    before_departure.dfpwm
    departure.dfpwm
    before_arrival.dfpwm
    descent.dfpwm
    arrival.dfpwm
```

Bootstrap flyttar kända äldre datafiler och hela domination_logs/ till /data/ före start. Även domination_*.log och domination_*.csv omfattas. Alla blackbox-transaktionsfiler följer med; en konflikt mellan källan och målet stoppar start tills den utretts. Andra datakonflikter bevarar båda filerna och varnar. Okända lokala filer lämnas orörda. Flytten av root-DFPWM och äldre utropsmappar sker bara på Audio-datorn. Root-utrop identifieras på de fem kända namnen; övrig root-DFPWM hamnar i /audio/. Utrop från äldre mappar hamnar i /audio/announcements/. Inga ljud skrivs över. Endast versionskataloger och kända root-program rensas. För äldre program översätts kända sökvägar i dess fs-miljö, inte globalt. Kör program genom bootloadern; vid manuell diagnostik spara rapporten i /data/.

## Krav och test

CC:Tweaked med cc.require, JSON och HTTPS till api.github.com + raw.githubusercontent.com. Publikt GitHub-repo, inga tokens. GitHub API har IP-baserad rate limit; reservversionen startar vid begränsning. HTTPS och GitHub är förtroendegräns; storlek, manifest och syntax verifieras men ingen kryptografisk Git-blob- eller signaturverifiering görs. Vid diskfel kan operatörsåtgärd krävas. Inga motor-ID:n eller PID-värden ändras. Ingen faktisk Minecraft-uppstart verifierad ännu.

## Begränsad backning på krysshöjd

Korta korrigeringar mot en destination bakom skeppet kan göras utan en helomvändning, högst 8 block, 0,35 block/s och 24 RPM per framdrivningsmotor. Krav: inom 1,5 block från effektiv krysshöjd, högst 15 graders vinkel från rakt akterut, låg vertikalhastighet, stabil kurs, minst 12 blocks nedåtfrigång och samtliga färska radargrupper med konservativa marginaler. Ingen backning nära marken eller som ordinär kryssning/undanmanöver. Vid bortfall eller hinder spärras aktiv backning i snabbregleringen; tidigare bromsskydd behålls. En ensam akterstråle verifierar inte hela svepvolymen. Gränsvärden behöver provflygas.

## Verifierad ankomst (LZ 01)

Den centrala nedåtradarns frigång och skrovets konservativa minsta radarfrigång måste båda motsvara ankomstmålet i fem sammanhängande sekunder. Över havet räknas den beställda hoverhöjden från konfigurerad vattenyta Y63; havsbotten används för hinderkontroll. Om en annan stråle begränsar nedstigning medan mitten ligger för högt visas `CENTER_TOO_HIGH`; skeppet får inte sjunka genom den begränsande terrängen för att uppfylla centrummålet. Efter en bekräftad ankomst korrigeras små avvikelser utan ny inflygning. Vid större positionsavvikelse (>1 block) kan Core stiga och korrigera under samma behörighet om säkerhetsvillkoren är uppfyllda; samma flightId och inspelning fortsätter. Core visar `Center`, `Down0`, `Limit` och `Down raw 0-5` även efter ankomst. Ingen fast höjdoffset har ändrats utan en verifierad råmätning.

## Återstart under WeCruise 2.0-migrationen

Core återställer en redan godkänd rutt och behåller den sparade flygbehörigheten. Rörelse återupptas automatiskt först efter färsk pose, radar, fysik och fungerande hårdvara. Ingen ny kaptenbekräftelse enbart på grund av omstart eller sensoråterhämtning. HÅLL återkallar rutten och sökbehörigheten. En ny, ännu inte godkänd plan kräver fortfarande avgångsklartecken. Recorderdata ligger separat under `/data/flight_recorder/latest`.

## Paketdiagnostik och lokal reserv

`python3 tools/packaging/check_roles.py --syntax` verifierar rollpaketens faktiska filantal, storlek, Lua-syntax och alla bokstavliga lokala require-beroenden mot den platta installationsstrukturen. CI kör kontrollen diagnostiskt på main. Verktyget hittar inte dynamiskt konstruerade modulnamn och ändrar inte installationsformatet. Den nya bootloadern behåller en föregående bekräftad installation per roll. Den kan återanvändas av klienterna vid synkronisering till Core utan ny hämtning av Lua-filer. Ingen automatisk återgång efter lyckad start och ingen ny automatisk omstart av Core. A/B-bootloadern uppdateras automatiskt.

Bootloadern kontrollerar numera även bokstavliga lokala modulberoenden i själva paketet före start och före aktivering. En klient kan använda en exakt tidigare bekräftad Core-commit offline; ingen ny .ready-markör skrivs för en redan bekräftad version. Detta är inte en generell, checkpointmedveten rollbackfunktion för Core. Manuellt vald äldre Core-kod kräver separat verifiering av checkpoint och säkert driftläge.

### Checkpoint schema 2

Core läser schema 1 och 2 och skriver schema 2. Äldre giltiga checkpoints migreras vid första ordinarie beständiga skrivning; ingen ny flygbehörighet skapas. Checkpointens recorder-ID måste matcha den godkända flygningen och får inte finnas för en ännu ej påbörjad inspelning. Okänt schema eller avbruten transaktion spärrar aktiv flygning. Tidigare Core-versioner som endast läser schema 1 kan inte användas med schema 2 utan särskild kompatibilitetshantering. Permanent recorder- och ljuddata ändras inte vid migreringen.

### Explicit lokal Core-rollback

På Core: använd HÅLL och verifiera att skeppet faktiskt befinner sig i ett säkert driftläge innan du stoppar programmet. Ange sedan `set wecruise.rollback_commit <fullständig 40-teckens commit-hash>` i CC:Tweaked-skalet och starta om Core. Endast en lokalt bekräftad installation som uttryckligen deklarerar stöd för aktuellt checkpointschema kan väljas. En aktiv eller väntande plan, oläslig checkpoint eller avbruten transaktion blockerar rollback. Valet är beständigt och går före automatisk uppdatering; `settings.unset("wecruise.rollback_commit"); settings.save()` i Lua-skalet tar bort inställningen. Kontrollera säkert driftläge även innan du återgår till main. Starta därefter om Core för vanlig main-uppdatering. Klienterna följer Cores faktiskt körda commit via befintlig synkronisering. Ingen automatisk omstart av Core från klienter. Bootloadern ändrar aldrig checkpointschema, konverterar inte nedåt och skriver inte över recorder eller ljud. Vid schemaövergång kan tidigare schema-1-program inte längre väljas; om en ny kandidat misslyckas efter schemaändring blockeras även inkompatibel automatisk fallback. Då krävs en kompatibel Core-installation. En kompatibel checkpointversion garanterar inte fysisk säkerhet eller fullständig bakåtkompatibilitet med godtyckliga framtida policyändringar.

HOLD-kravet gäller när en rollback väljs eller byts. Vid senare omstart med samma redan valda pin kan en ny, godkänd flygning återställas enligt vanlig Core-policy. Boot sparar därför en separat verifierad pin-markör utanför versionskatalogerna, som rensas när pin tas bort. Ett gammalt pinval får inte ge behörighet vid en ny rollback.

## Automatisk A/B-uppdatering av bootloadern

Installera denna root-version av `/wecruise_boot.lua` manuellt en sista gång på varje dator (via den tidigare dokumenterade temporärfilen och syntaxkontrollen). Befintlig startup.lua migreras automatiskt efter bekräftad start med revision 3. Root är nu en permanent lokal återställningsväg och väljare för `/.wecruise/bootstrap/A.lua` och `B.lua`. När en exakt programcommit valts hämtas dess `boot/wecruise_boot.lua` separat, inom en extra begränsad femsekunders kontroll. Endast kompatibel bootstrap-API 1 och högre uttrycklig bootloaderrevision accepteras; vid ändringar i bootloadern ska revisionen i filhuvudet och `bootRevision` ökas tillsammans. Hämtningen storleksbegränsas, syntaxkontrolleras och återläses från disk. Den inaktiva slotten får en pending-markör efter verifierad skrivning. Nästa ordinarie omstart provar den, med en beständig trying-markör före exekvering; appens befintliga readiness bekräftar slotten. Avbruten provstart återgår till föregående bekräftade slot vid nästa start; fel före appstart kan återgå direkt. Ingen andra flygapp startas i samma process efter att appstart har passerats. Ingen extra Core-omstart initieras av bootloaderuppdateringen. Klienter kan förbereda bootloadern tillsammans med en Core-begärd programuppdatering; vanlig klientomstart kan då prova den. Originalets root-loader bevaras; startup ersätts automatiskt efter bekräftad appstart. Vid nätfel eller full disk behålls den aktiva bootloadern; en misslyckad revision provas inte på nytt förrän en högre revision finns. Vid `wecruise.autoupdate=false` hämtas inga bootloaderuppdateringar. Redan staged loader kan fortfarande provas vid start. Ingen kryptografisk signatur införs; källan är samma commit-pinnade GitHub-repo som tidigare. En redan bekräftad loader kan behöva manuell återställning om den senare har ett fel.
