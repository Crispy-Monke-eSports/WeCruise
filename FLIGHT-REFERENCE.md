# Teknisk flygreferens — LZ 01 Domination

Gällande hårdvara: [aktuell fysisk inventering](docs/hardware/lz01-domination/README.md).
Gällande styrparametrar: [domination_config.lua](core/domination_config.lua).
Använd koden som källa för exakta gränsvärden; målfart och säkerhetsgränser kan sänkas av live-fysik och sensorer.

## Funktionsmodell

- Core äger rutt, rörelsebehörighet, motorallokering, gasreglering, säkerhet och persistens. Bridge skickar explicita order. Passenger och Audio är presentation/ljud, aldrig flygauktoritet.
- Estimator publicerar atomära pose- och radarsnapshots. Nedåtradar som upprepar gamla avstånd behåller ursprunglig tidsstämpel; nya sido-/takkontakter tas emot separat. Saknade eller gamla observationer ger inte ny rörelsebehörighet.
- Navigation ger ett mål; snabb säkerhetskontroll kan begränsa/återkalla det. Giltiga sju RSC styr framåt/yaw, sidled och lyft. Motor- och gasbatchar har generations- och giltighetskontroller. Aktuatorfeedback är inte samma sak som begärt varvtal.
- Gasreglering använder fyra verifierade ballongzoner (uppmätt FORE/AFT 5147 m³ och MID_A/MID_B 1603 m³ vardera); oberoende trim. Zonstorlekarna läses live från ballongerna, så fördelning, trim och full fyllning följer med när ballongerna byggs om. Lyftmotorerna ansvarar för snabb stabilisering, gas avlastar långvarig kollektivinsats. 42 brännare är inte 42 oberoende ballonger.
- Normal framdriftsgräns 256 RPM, sidogräns 256, lyftgräns 64; neutral lyftreferens 48. Dessa är konfigurationsvärden, inte en garanti för tillgänglig effekt. Delad kinetik och faktisk stress kan begränsa dem. T1:s normalt inaktiva nätverksidentitet får inte tolkas som globalt drivfel.
- Kort lokal korrigering, samtidig verifierad stigning/framdrift och buffrad transitnedstigning används när aktuell geometri, fysik och reserver medger det. Efter avgång siktar skeppet på **Y 180**. Under kryssning håller det en terrängmarginal på 30 block och återgår mot Y 180 med högst 0,8 block/s i begärd sjunkhastighet när radarn visar fri väg. Inflygning och lokala manövrer använder egna höjdmål.
- Vid kollisionsrisk och fri höjd ovanför skeppet begär Core direkt **500 m³ per brännare** och minst **64 rpm** i lyftriktningen på S1–S4. Motorerna kan öka till 128 rpm för att balansera skeppet. Belastningsgränser, takradar och höjdgränsen Y 295 gäller fortfarande. Brännarnas börvärden ändrar inte ballongernas fysiska kapacitet.
- Slutlig ankomst kräver verifierad position, kurs, hoverfrigång, skrovfrigång, stabilitet och dwell. Ingen gammal radarobservation eller tidigare ankomstbedömning kan ensam auktorisera ny nedstigning.
- HOLD återkallar rutten och försöker stabilisera skeppet. FAULT och sensoråterhämtning har egna säkerhetsvillkor. En tidigare klarerad rutt kan återvalideras efter omstart; obekräftade planer får inte börja flyga.

## Källmoduler och detaljer

| Ämne | Källa |
|---|---|
| Konfiguration | [core/domination_config.lua](core/domination_config.lua) |
| Geometri | [core/domination_geometry.lua](core/domination_geometry.lua), [fysisk referens](SUBLEVEL_BUILD_ADAPTATION.md) |
| Rörelse och bromsning | [transport recovery](docs/architecture/transport-recovery.md), [adaptive performance](docs/architecture/adaptive-performance.md) |
| Vertikal återhämtning | [vertical recovery](docs/architecture/vertical-recovery.md) |
| Kommandon och säker auktoritet | [command v4](docs/protocol/command-v4.md) |
| Loggar, replay, export | [Flight Recorder](docs/recorder/README.md) |
| Fysisk provning | [CALIBRATION.md](CALIBRATION.md) |

Automatiska tester verifierar implementationen, inte fysisk flygprestanda. Använd hela Recorder-katalogen från en aktuell flygning för nya beslut om tuning.
