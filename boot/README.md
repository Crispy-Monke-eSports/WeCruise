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

Revision 1–3 hämtar den nya bootloadern **efter** att ha kunnat installera den aktuella rollkatalogen. Därför ligger deras obligatoriska rollfiler, inklusive de fyra äldre kopiorna av bus-modulen och Bridge-aliaset, kvar under övergången. Den nya installern hämtar bus-modulen från `src/shared/`, från samma commit som resten. Ta inte bort gamla obligatoriska rollfiler förrän de berörda datorerna har migrerats. Datorer som aldrig installerat den gamla A/B-bootloadern behöver engångsinstallationen ovan; deras äldre program saknar en väg att hämta en uppdaterad loader. `set wecruise.autoupdate false` stoppar hämtning och automatisk ersättning av startup; ändra till `true` när datorn får uppdateras.

## Normal drift

- Vid uppstart läses GitHub main och hela rollpaketet hämtas från dess exakta commit, aldrig från en main som kan flytta sig mitt i hämtningen. Filerna kontrolleras för storlek och Lua-syntax och återläses före installation. Paketen hålls lokalt åtskilda.
- Core annonserar sin bekräftade commit över Rednet. En klient kan förbereda samma version medan den kör, starta om till den validerade versionen och fortfarande starta offline. Core uppdateras bara vid egen uppstart; publicering eller klienter startar aldrig om den.
- Nätavbrott och en misslyckad hämtning lämnar föregående version kvar. När appen har initierats bekräftas kandidaten och högst en tidigare bekräftad reserv behålls. Ett haveri före bekräftelse kan starta om till reserven; den trasiga committen provas inte upprepat. Ett manuellt avbrott startar inte om datorn.
- Core använder samma beständiga checkpoint efter varje uppdatering, även vid reservstart. Bootloadern ändrar inte flygbehörighet. En reserv som inte läser aktuellt checkpointschema startas inte. Ingen godtycklig rollback till äldre commit stöds.
- GitHub HTTPS till `api.github.com` och `raw.githubusercontent.com` behövs för hämtning. Inga nycklar eller konton behövs. En begränsad begäran faller tillbaka till en fungerande lokal installation. Säker fysisk återstart och modemräckvidd måste fortfarande verifieras i Minecraft.

## Permanent data

- `/data/blackbox.txt` samt eventuella transaktionsfiler
- `/data/flight_recorder/latest/`, `/data/domination_logs/` och preflight-rapport
- `/audio/music.dfpwm` och `/audio/announcements/*.dfpwm`
- Lokala programpaket under `/.wecruise/versions/ROLE/<commit>/`

En engångsmigrering flyttar äldre checkpoint- och loggfiler och befintliga egna utrop från äldre ljudkataloger. Ingen data skrivs över. En konflikt bland checkpointens filer stoppar starten. Andra konflikter lämnas kvar och skrivs ut i terminalen. En bekräftad lokal reserv från en äldre version kan fortfarande använda den gamla checkpointvägen; övergången pekar endast den vägen till det gemensamma beständiga tillståndet. Den nuvarande Core-koden använder `/data/` direkt.

`python3 tools/packaging/check_roles.py --syntax` kontrollerar Lua-syntax, storlek och lokala beroenden för både aktuellt rollpaket och den gamla startövergångens obligatoriska filer. Själva offline- och migrationsflödet testas med CraftOS-mockar i `tests/boot_update.lua`, inklusive körning genom tidigare verkliga loaderimplementationer.
