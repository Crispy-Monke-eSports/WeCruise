# WeCruise: start och uppdatering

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

Gamla A/B-bootloaders från revision 1–3 behöver inte redigeras. Vid ordinarie uppstart hämtar den gamla versionen den nya bootloadern. På följande ordinarie omstart provas den. Efter fungerande appinitialisering ersätts `/wecruise_boot.lua` och hela `/startup.lua` automatiskt. Sparad roll och eventuellt monitornamn eller högtalarnamn behålls. En tillfällig CraftOS-startfil gör den bekräftade versionen startbar om filbytet avbryts. A/B-slotterna och den gamla startfilen under `/.wecruise/` tas bort först när den nya startpunkten är på plats. Ingen automatisk Core-omstart initieras för själva migreringen.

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

Varje nätverkshögtalare ska bara tilldelas en dator; annars kan två datorer skriva till samma buffert. `wecruise.peripheral` på Passenger fortsätter välja monitorn, inte högtalaren. På Audio används en tidigare sparad `wecruise.peripheral` som högtalarval om ingen ny lista angetts. Audio behåller även sin tidigare första-högtalare-fallback om ingen lokal högtalare finns. Passenger väljer aldrig nätverkshögtalare automatiskt. `unset wecruise.speakers` återgår till standardval.

En dator mixar ljudet en gång per chunk och skickar den till alla sina högtalare. En högtalare som inte tar emot inom två sekunder eller kopplas bort hoppas över resten av utropet. Alla datorer börjar vid samma mottagna Core-händelse; exakt sample-synk mellan olika datorer garanteras inte. Mute, avbruten färd och tyst återhämtning stoppar redan buffrat ljud. Ingen förändring av UI, flyglogik eller protokoll.

## Permanent data

- `/data/blackbox.txt` samt eventuella transaktionsfiler
- `/data/flight_recorder/latest/`, `/data/domination_logs/` och preflight-rapport
- `/audio/music.dfpwm` och `/audio/announcements/*.dfpwm`
- Lokala programpaket under `/.wecruise/versions/ROLE/<commit>/`

En engångsmigrering flyttar äldre checkpoint- och loggfiler och befintliga egna utrop från äldre ljudkataloger. Ingen data skrivs över. En konflikt bland checkpointens filer stoppar starten. Andra konflikter lämnas kvar och skrivs ut i terminalen. En bekräftad lokal reserv från en äldre version kan fortfarande använda den gamla checkpointvägen; övergången pekar endast den vägen till det gemensamma beständiga tillståndet. Den nuvarande Core-koden använder `/data/` direkt.

`python3 tools/packaging/check_roles.py --syntax` kontrollerar Lua-syntax, storlek och lokala beroenden för både aktuellt rollpaket och den gamla startövergångens obligatoriska filer. Själva offline- och migrationsflödet testas med CraftOS-mockar i `tests/boot_update.lua`, inklusive körning genom tidigare verkliga loaderimplementationer.
