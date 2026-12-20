# WeCruise: start och uppdatering

Aktuell installation: Core CC-ID 2, Passenger CC-ID 1 (inklusive utrop), Audio CC-ID 3, Bridge Advanced Pocket Computer CC-ID 5. ID 0 finns inte längre; ID 4 saknar verifierad roll. Se [hårdvaruregistret](../docs/hardware/lz01-domination/README.md). Roller väljs via inställning, inte hårdkodade ID.

Säkra LZ 01 Domination före installation eller omstart. På en ny dator, hämta bootloadern en gång:

```sh
wget https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/main/boot/wecruise_boot.lua /wecruise_boot.lua
set wecruise.role bridge
```

Byt `bridge` mot `core`, `passenger` eller `audio` där det behövs. Samtliga datorer har samma `/startup.lua`:

```lua
shell.execute("/wecruise_boot.lua")
```

På Passenger eller Audio kan du vid behov spara skärmens eller högtalarens namn: `set wecruise.peripheral <namn>`. Core- och Bridge-ID anges aldrig. Avancerade fickdatorer använder sina anslutna modem som andra klienter. En tidigare upptäckt Core sparas för offlineuppstart; en ny klient väntar på upptäckt. Ingen Bridge får styra med gammal eller inkompatibel status.

## Befintlig installation

### Uppdatering som stannar på föregående SHA

Revision 7 höjer tidsgränsen för hämtning till 120 sekunder (enskilda HTTP-anrop till 8 sekunder) och visar den permanenta uppdateringsstatusen i `/.wecruise/update-status.txt`. Filen anger vald commit, faktisk körande commit och eventuell felorsak, även om flygprogrammet sedan rensar terminalen. Vid fel på disken behålls det bekräftade paketet och checkpointen.

En installerad revision 6 med för kort hämtningstid kan behöva uppdateras manuellt en gång: följ proceduren nedan för att ladda ned den nya rotbootloadern och validera den innan filbytet. Slå på automatisk uppdatering med `set wecruise.autoupdate true` och kör bootloadern när skeppet är säkrat. Kontrollera statusfilen via CraftOS Lua om den ändå återgår till en tidigare commit.


### Uppgradering när rollpaketet överskrider den installerade gränsen

Revision 8 tillåter **1 MiB per rollpaket** vid hämtning och vid kontroll av sparade versioner. Gränserna på 128 KiB per fil och 48 filer gäller fortfarande. Kontroll av ledigt diskutrymme sker före installationen. Revision 6 och 7 tillåter 640 KiB och tidigare versioner högst 512 KiB. Om paketet överskrider den installerade gränsen behöver du uppdatera rotbootloadern manuellt en gång.

Säkra och parkera skeppet före uppdatering. Avsluta Core, hämta den nya bootloadern till en separat fil, kontrollera Lua-syntax, behåll en kopia av den gamla och ersätt sedan rotfilen:

```lua
wget https://raw.githubusercontent.com/Crispy-Monke-eSports/WeCruise/main/boot/wecruise_boot.lua /wecruise_boot.next.lua
lua
assert(loadfile('/wecruise_boot.next.lua'))
fs.copy('/wecruise_boot.lua','/wecruise_boot.previous.lua')
fs.delete('/wecruise_boot.lua')
fs.move('/wecruise_boot.next.lua','/wecruise_boot.lua')
exit()
wecruise_boot
```

Om rotfilen saknas efter ett avbrott kan den sparade `.previous.lua`-filen kopieras tillbaka. Behåll versioner och Recorder-data. Normal versionstrial och återställning gäller även det större paketet. En gammal loader får inte kringgå sin tidigare storlekskontroll.

Gamla A/B-bootloaders från revision 1–3 behöver inte redigeras för paket inom deras storleksgränser. Vid ordinarie uppstart hämtar den gamla versionen den nya bootloadern. På följande ordinarie omstart provas den. Efter fungerande appinitialisering ersätts `/wecruise_boot.lua` och hela `/startup.lua` automatiskt. Sparad roll och eventuellt monitornamn eller högtalarnamn behålls. En tillfällig CraftOS-startfil gör den bekräftade versionen startbar om filbytet avbryts. A/B-slotterna och den gamla startfilen under `/.wecruise/` tas bort först när den nya startpunkten är på plats. Ingen automatisk Core-omstart initieras för själva migreringen.

Revision 1–3 hämtar den nya bootloadern **efter** att ha kunnat installera den aktuella rollkatalogen. Därför ligger deras obligatoriska rollfiler, inklusive de fyra äldre kopiorna av bus-modulen och Bridge-aliaset, kvar under övergången. Den nya installern hämtar bus-modulen och (för Passenger/Audio) ljudmodulerna från `src/shared/`, från samma commit som resten. Tillfälliga identiska rollkopior finns för äldre installerare; paketkontrollen säkerställer att de matchar källan. Ta inte bort gamla obligatoriska rollfiler förrän de berörda datorerna har migrerats. Datorer som aldrig installerat den gamla A/B-bootloadern behöver engångsinstallationen ovan; deras äldre program saknar en väg att hämta en uppdaterad loader. `set wecruise.autoupdate false` stoppar hämtning och automatisk ersättning av startup; ändra till `true` när datorn får uppdateras.

## Normal drift

- Vid uppstart läses GitHub main och hela rollpaketet hämtas från dess exakta commit, aldrig från en main som kan flytta sig mitt i hämtningen. Filerna kontrolleras för storlek och Lua-syntax och återläses före installation. Paketen hålls lokalt åtskilda.
- Core annonserar sin bekräftade commit över Rednet. En klient kan förbereda samma version medan den kör, starta om till den validerade versionen och fortfarande starta offline. Core uppdateras bara vid egen uppstart; publicering eller klienter startar aldrig om den.
- Nätavbrott och en misslyckad hämtning lämnar föregående version kvar. När appen har initierats bekräftas kandidaten och högst en tidigare bekräftad reserv behålls. Ett haveri före bekräftelse kan starta om till reserven; den trasiga committen provas inte upprepat. Ett manuellt avbrott startar inte om datorn.
- Core använder samma beständiga checkpoint efter varje uppdatering, även vid reservstart. Bootloadern ändrar inte flygbehörighet. En reserv som inte läser aktuellt checkpointschema startas inte. Ingen godtycklig rollback till äldre commit stöds.
- GitHub HTTPS till `api.github.com` och `raw.githubusercontent.com` behövs för hämtning. Inga nycklar eller konton behövs. En begränsad begäran faller tillbaka till en fungerande lokal installation. Säker fysisk återstart och modemräckvidd måste fortfarande verifieras i Minecraft.

## Flera högtalare ombord

Passenger kan spela utrop parallellt med sin oförändrade display. Extra datorer med rollen `audio` ansluter på samma sätt som den första. Core är enda källan till utrop och mute; samma ordnade händelser används av alla uppspelare. Ingen extra nätverksserver, registrering eller dator-ID behövs.

På varje uppspelande dator: anslut en eller flera lokala högtalare och kopiera samma `/audio/music.dfpwm` och `/audio/announcements/*.dfpwm` från den befintliga Audio-datorn. Dessa lokala ljudfiler bevaras vid uppdatering; GitHub-programuppdateringen distribuerar inte ljudfiler. Nya säkra ljudnycklar i Core-ledgern används direkt som filnamn. Saknade filer hoppas över.

Alla direktanslutna högtalare används automatiskt. För trådbundna eller utvalda högtalare, ange en kommaseparerad lista med perifernamn:

```sh
set wecruise.speakers speaker_0,speaker_1
```

Varje nätverkshögtalare ska bara tilldelas en dator; annars kan två datorer skriva till samma buffert. `wecruise.peripheral` på Passenger fortsätter välja monitorn, inte högtalaren. På Audio används en tidigare sparad `wecruise.peripheral` som högtalarval om ingen ny lista angetts. Audio behåller även sin tidigare första-högtalare-fallback om ingen lokal högtalare finns. Passenger väljer aldrig nätverkshögtalare automatiskt. Återgå till standardval via Lua: `settings.unset('wecruise.speakers'); settings.save()`.

En dator mixar ljudet en gång per chunk (upp till en sekund) och skickar den parallellt till alla högtalare. En högtalare som ligger minst 750 ms efter första accepterande högtalare för ett block, inte accepterar något inom 4 s eller kopplas bort hoppas över resten av utropet. Core publicerar en oföränderlig UTC-starttid per utrop med minst fem sekunders framförhållning. Klienterna förbereder första ljudblocket och väntar på tiden. En start upp till en sekund sen accepteras; senare starter hoppas över. När ett utrop väl startat får varierande servertiming inte ensam koppla bort en fungerande högtalare. Exakt sample-synk garanteras inte. Mute, avbruten färd och tyst återhämtning stoppar schemalagt och buffrat ljud. Ingen förändring av UI eller flygbehörighet; status har ett nytt frivilligt fält.

### Synkronisering, ljudmanifest och zoner

Utrop schemaläggs i ordning. De fem ordinarie utropen har inbyggda filstorlekar och kontrollsummor för de avsedda lokala ljudfilerna; Core räknar ut deras längder automatiskt (inklusive 25,5 s musik). Inga ljudfiler ligger i GitHub. För okända utrop reserverar Core 60 sekunder; längre ljud hoppas över med ett diagnostikmeddelande. Ändra reservtiden på Core vid behov med `set wecruise.audio_slot_ms 90000` (30 000–300 000 ms) och säker omstart.

Om du byter musik eller röstfiler, eller lägger till egna utrop: avsluta Audio-programmet på en säkrad installation och kör `/.wecruise/versions/audio/<commit>/wecruise_announcement.lua --manifest` (byt `<commit>` mot installerad commit) på en Audio-dator med alla ljudfiler. På äldre rotinstallationer kör `wecruise_announcement --manifest`. Kopiera den skapade `/audio/manifest.txt` till Core och starta om Core när skeppet är säkrat. Upprepa efter ljudändringar. Core läser det lokala manifestet vid start som ersättning för de inbyggda värdena; klienterna verifierar de annonserade filerna lokalt före uppspelning. Saknade manifestposter använder reservtiden. Kontrollsumman upptäcker oavsiktliga skillnader, inte avsiktlig manipulation.

På respektive Audio/Passenger-dator kan `set wecruise.audio_volume 1.5` (0–3) och `set wecruise.audio_offset_ms -50` (-250–250 ms; negativt = tidigare) användas för zonkalibrering. Kontrollera startavvikelsen och eventuella bortkopplingar i terminalen. Använd samma commit på alla datorer; gamla klienter spelar enligt tidigare omedelbara modell. Prova först med två högtalare på samma dator, sedan två datorer, missad status, mute före start och under tal, olika filer och en frånkopplad högtalare. Mät hörbart eko i överlappande zoner, även under flygning. Lua-tidsstämplar är inte mätningar av OpenAL:s faktiska uppspelningsstart.

## Permanent data

- `/data/blackbox.txt` samt eventuella transaktionsfiler
- `/data/flight_recorder/latest/`, `/data/domination_logs/` och preflight-rapport
- `/audio/music.dfpwm` och `/audio/announcements/*.dfpwm`
- Lokala programpaket under `/.wecruise/versions/ROLE/<commit>/`

En engångsmigrering flyttar äldre checkpoint- och loggfiler och befintliga egna utrop från äldre ljudkataloger. Ingen data skrivs över. En konflikt bland checkpointens filer stoppar starten. Andra konflikter lämnas kvar och skrivs ut i terminalen. En bekräftad lokal reserv från en äldre version kan fortfarande använda den gamla checkpointvägen; övergången pekar endast den vägen till det gemensamma beständiga tillståndet. Den nuvarande Core-koden använder `/data/` direkt.

`python3 tools/packaging/check_roles.py --syntax` kontrollerar Lua-syntax, storlek och lokala beroenden för både aktuellt rollpaket och den gamla startövergångens obligatoriska filer. Själva offline- och migrationsflödet testas med CraftOS-mockar i `tests/boot_update.lua`, inklusive körning genom tidigare verkliga loaderimplementationer.

## Uppdatering under testflygning

När skeppet befinner sig stabilt i ett vanligt testmoment (exempelvis en höjdplatå i `UP`), avbryt Core-programmet med Ctrl+T och kör `wecruise_boot` igen. Bootloadern hämtar senaste main. Ingen ny testorder eller HÅLL behövs; samma flyg-ID och Recorder behålls och testfasen återvalideras. Uppdateringen är inte en avbrottsfri hot swap: nivåregleringen är pausad medan programmet inte kör. Starta inte om mitt i en manöver. Byte från ett äldre testprogram avbryter de gamla försöken i stället för att tolka dem som körbara i den nya kampanjen. Ett explicit HÅLL avbryter testet. Vid misslyckad återvalidering återgår testet till normal avbrottshantering.

### Blackbox: Cannot serialize table with repeated entries

Fixed by storing completed test measurements in one owner and serializing independent checkpoint values (cycles remain invalid). If an older Core has already failed, do not remove only the transaction marker: the previous checkpoint may contain stale flight authority. With Core stopped and the ship stationary, archive `/data/blackbox.txt` and any `.pending`, `.tmp`, `.bak`, `.invalid` variants together, outside the active names, then run `wecruise_boot`. This starts without the old flight authorization. Do not remove Recorder directories. The archived checkpoint is diagnostic evidence; no automatic recovery of the interrupted mission is assumed.

## Aktiv återhämtning efter Core-omstart

När två färska positionsmätningar finns och den sparade färden fortfarande är godkänd använder Core samma ordinarie regulator som under flygning: aktiv motbromsning, girdämpning, nivåreglering och ballongreglering. Radarn läses redan under återhämtningen. Det första giltiga höjdvärdet hålls som referens; inga gamla destinations- eller landningskommandon används under återvalideringen. När sensorer och hårdvara är validerade fortsätter samma flyg-ID från det aktuella läget utan att nollställa regulatorn igen. HÅLL och FAULT återkallar återhämtningskommandon; vid ogiltiga positionsdata stoppas framdrivningen och gasregleringen inväntar giltiga mätningar. Testprogrammets REVALIDATE använder samma återhämtningsmål, utan destruktiv motorbehörighet. Ingen separat svag återstartsregulator.
