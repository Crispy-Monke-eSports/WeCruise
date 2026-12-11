# LZ 01 Domination — aktuell fysisk referens

Denna inventering är den enda gällande fysiska referensen i WeCruise. Den bygger på den aktiva Sable-posten i världssaven som operatören tillhandahöll 2026-12-10 samt de tolv monterade propellerkonstruktionerna. Datorrollerna är uttryckligen bekräftade av operatören. Vid fysisk ombyggnad ska inventeringen och de härledda runtime-profilerna ersättas tillsammans, inte kompletteras med motstridiga aktuella värden.

## Underlag och datafiler

| Fil | Innehåll |
|---|---|
| [survey.json](2026-12-10/survey.json) | Koordinatsystem, sparad pose, skrovets nedre och övre blockytor, 7 flygstyrda RSC, 19 radarer, 12 propellrar med blockkoordinater, 4 ballonger, nätverk och stressmodell. |
| [block-state-grid.xz.b64](2026-12-10/block-state-grid.xz.b64) | Förlustfri statisk 3D-blockmodell med 32 715 icke-luftblock och 278 block states. |
| [block-entities.xz.b64](2026-12-10/block-entities.xz.b64) | 1 129 blockentiteter med utvalda tekniska NBT-fält och lokala positioner. |
| [rotor-block-states.json](2026-12-10/rotor-block-states.json) | Block states i samma ordning som propellrarnas lokala blockkoordinater i survey.json, sparade vinklar och entity-proveniens. |
| [peripheral-registry.csv](2026-12-10/peripheral-registry.csv) | Alla 521 registrerade periferinamn och lokala monteringspunkter. |
| [inventory.json](2026-12-10/inventory.json) | Antal per blocktyp och block entity-typ. |
| [avionics.json](2026-12-10/avionics.json) | Datorer, roller, modem, kablar, övriga RSC och stressometrar. |
| [provenance.json](2026-12-10/provenance.json) | Kontrollsummor, aktiv regionpost och koordinatdata. |

Världsarkivet och modpacket är inte kopierade till GitHub. Spelaruppgifter, privata inventarier, textinnehåll i block och råa datorfilsystem ingår inte. Modpackets 65 modfilnamn och exakta Minecraft/NeoForge-versioner finns i survey.json.

## Koordinater och geometri

Origin: blocket `ship_radar_down_0` på plotposition (20481039,101,20485128). Alla lokala monteringspunkter är XYZ-offset från detta block. För är +Z (south), babord +X, styrbord -X, upp +Y. Plotkoordinater är inte navigationskoordinater. Använd live pose/rotationPoint/quaternion för projektion i världen.

Statiska icke-luftblock: 32 715; 3 502 upptagna X/Z-kolumner; blockgränser inklusive min/max: X -28..28, Y 0..40, Z -49..52. Statiskt skrov 57 × 41 × 102 block (bredd × höjd × längd). Detta räknar även fulla blockceller för partiella block och inkluderar inte de roterande kontraptionerna. Statisk höjdprofil och separat rotorsvep är nu de aktiva profilerna i Core.

| Propellertyp | Antal | Segel per rotor | Svepradie (fullblockshörn) |
|---|---:|---:|---:|
| Lyft, Y-axel | 8 | 84 | 8,631338 |
| Huvud, Z-axel | 2 | 56 | 5,700877 |
| Sida, X-axel | 2 | 8 | 2,549510 |

Totalt 800 segelblock och 12 navblock i separat sparade rotorentiteter. Radierna beräknas som maxavstånd till yttersta fullblockshörn vinkelrätt mot rotationsaxeln; signerad axial utsträckning ligger en blockcell ut från lagret. Detta är inte en exakt fysikmotor-kollisionsshape. Radarerna är enskilda strålar och bevisar inte fri volym mellan strålarna.

## Avionik och datorroller

| CC:Tweaked-ID | Gällande roll | Fast monteringspunkt |
|---:|---|---|
| 1 | Passenger (skärm och ljudutrop) | (0,9,33) |
| 2 | Core (enda flygauktoritet) | (0,8,-3) |
| 3 | Audio (endast ljudutrop) | (-2,7,-3) |
| 4 | Okänd roll; normalt datorblock observerat | (-4,4,-5) |
| 5 | Bridge, Advanced Pocket Computer | Ingen fast position |

ID 0 finns inte längre som aktiv dator. ID 5 är den nuvarande bärbara bryggan. Dessa ID är inte RSC-ID. Avionics-kontrollern sitter på (0,7,-1); all registrering av namn/positioner finns i CSV. Programrollen ställs in via bootloader; Core och Bridge hittar varandra med aktuell protokollmodell. Inget fast dator-ID ska användas som ett generellt hårdvaruantagande vid en framtida ombyggnad.

19 radarer: 6 ned, 4 för, 3 babord, 3 styrbord, 2 upp, 1 akter. Alla mount/facing i survey.json matchar config. 20 avancerade monitorblock, 2 högtalare, 2 avancerade trådlösa modem, 4 kabelblock, en gimbal sensor och 3 laser pointers är observerade i huvudskrovet.

## Drivsystem

Samtliga RSC-ID nedan avser prefix `ship_Create_RotationSpeedController_`. De sju reglerade grupperna är:
| Grupp | RSC-ID | Mount XYZ | Propellerlager (prefix ship_propeller_bearing_) |
|---|---:|---|---|
| M1 | 6 | 3, 12, -30 | aft_port_1 |
| M2 | 3 | -3, 12, -30 | aft_starboard_2 |
| T1 | 5 | 0, 14, -36 | aft_port_0, aft_starboard_3 |
| S1 | 10 | 6, 15, 30 | fore_port_0, fore_port_1 |
| S2 | 2 | -6, 15, 30 | fore_starboard_0, fore_starboard_1 |
| S3 | 7 | 3, 14, -30 | aft_port_2, aft_port_3 |
| S4 | 4 | -3, 14, -30 | aft_starboard_0, aft_starboard_1 |

De fyra övriga RSC-enheterna (0, 1, 8, 9) ingår inte i flygallokeringen. T1 är en RSC som tar emot rotation från kugghjul och fördelar den ut mot sidopropellrarna. Den är inte en fristående kraftkälla. 0 RPM med saknad Source/Network är normalt för en inaktiv controller; begärt pådrag utan rotation är en annan situation. Samtliga nätverks-ID i saven är exakta 64-bitars identifierare lagrade som hexsträngar för att undvika avrundning i JSON.

| Nätverks-ID i sparpost | Storlek | Sparad stress SU | Sparad kapacitet SU |
|---|---:|---:|---:|
| 4e21019389419076 | 308 | 59872 | 196608 |
| 4e21019389400076 | 48 | 1408 | 147456 |
| 4e21061389401076 | 48 | 1408 | 147456 |

30 ångmotorer och 30 powered shafts; huvudnätverkets 12 drivaxlar har sammanlagd sparad kapacitet 196 608 SU. De två andra nätverken har vardera 9 drivaxlar och 147 456 SU. Huvudstressometer `ship_Create_Stressometer_1` på (0,14,15) rapporterade 30,4525 % i saven. Stressometer 0 och 2 var stilla utan nätverk. Huvudnätverkets sparade belastning 59 872 SU lämnar 136 736 SU ledigt i just den sparposten, inte en garanti vid fullgas.

Preliminär stressmodell: 336 SU/RPM per S-grupp, 32 SU/RPM för T1, 112 SU/RPM uppskattat för varje M-grupp; uppskattad övrig grundlast 1 408 SU. Kombinationen 64 RPM på fyra lyftgrupper och 256 RPM på båda huvudgrupperna samt T1 ger uppskattat 152 960 SU (77,8 % av den sparade kapaciteten). Verifiera M- och T-växling samt icke-flyglast vid aktiva belastningsprov. Prediktiv budget används endast med koherent live-mätning; sparad kapacitet är aldrig auktoritet. Preliminär kostnad för M och T är dubblerad i config som restriktiv modell, inte som en verifierad övre fysisk gräns. Den sparade kinetiska kalibreringsfilen i survey.json är en observation av Core vid sparningen, inte en fysisk effektgräns.

## Ballonger

| Zon | Luftceller/m³ | Brännare | Volymcentrum XYZ (lokala block) |
|---|---:|---:|---|
| FORE | 5147 | 12 | 0.50000, 27.07995, 31.01933 |
| AFT | 5147 | 12 | 0.50000, 27.07995, -30.01933 |
| MID_B | 1603 | 9 | 0.50000, 30.91672, -6.11697 |
| MID_A | 1603 | 9 | 0.50000, 30.91672, 7.11697 |
| Totalt | 13 500 | 42 | |

Alla zoner verifierades med sammanhängande luftceller och brännarens cell direkt ovanför. Yttre volymcentrums Z-avstånd är 61,03866 block; mittzonernas 13,23394 block. Geometrisk hävarmskvot: 0.21681236. Detta är en geometrisk kvot, inte en uppmätt kraftkoefficient; gasMidLever är konfigurerad fallback; vid komplett färsk kammardata kombinerar Core geometrisk hävarm med uppmätt relativt lyft per volym och begränsar ändringstakten. Sparad gasmängd och target per zon i survey.json är snapshots. Kapacitet och brännarmappning är verifierade fysiska fakta.

## Fysik och drift

Masscentrum, tröghetstensor, massa, tryck och faktisk pose läses live; de ska inte härledas enbart från fullblocksinventeringen. Position/quaternion/rotationPoint i survey.json är sparad pose, inte en operativ destination. Den statiska modellen gör inga antaganden om dynamisk last, nätverkstillstånd, faktisk propellerkraft, serverlagg eller att radarstrålar certifierar en komplett flygkorridor.

Verifiera före flygning: fysisk montering, riktningar/tecken, alla radarer och aktuatorer, färskt fysikunderlag, belastning vid samtidiga pådrag, gasrespons och bromsprov. Se [kalibrering](../../../CALIBRATION.md) och [flygreferens](../../../FLIGHT-REFERENCE.md). Aktiva parametrar finns i `core/domination_config.lua`. Hårdvarufakta ska aldrig ersättas med en reglerparameter.

## Reproducerbar kontroll och export

Från repo-roten:
```sh
python3 tools/hardware/inspect_domination.py --verify
python3 tools/hardware/inspect_domination.py --export ./domination-export
python3 tools/hardware/inspect_domination.py --extract-sublevel "World Border Go BRRRR.zip" --output ./domination.nbt
```
Den sista operationen kräver originalarkivet och verifierar dess hash och den aktiva regionposten. Utfilen är gzip-komprimerad Sable-NBT, inte en Create-importschematic. Lägg inte till rå NBT eller hela världen i ett publikt repo.

Grid-format: base64-text → XZ/LZMA → en UTF-8 JSON-palett på första raden följd av en LF-byte och täta unsigned 16-bit little-endian palettindex. Index 0 är luft (null). Ordningen är X ytterst, Y i mitten, Z snabbast, offset från (-28,0,-49). Indexformel `((x+28)*41+y)*102+(z+49)`. Block entity-filen använder base64 → XZ → UTF-8 JSON-lista. Se verktyget för verifiering av koordinater och kontrollsummor. Allt detta är dokumentation och källdata; det krävs inte för att starta Core.
