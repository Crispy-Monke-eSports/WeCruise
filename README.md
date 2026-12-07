# WeCruise

WeCruise är en autopilot i Lua för **LZ 01 Domination**, ett luftskepp i Minecraft med Create Aeronautics. Ange en destination på bryggan så sköter styrdatorn avfärd, kryssning och kontrollerad ankomst. Passagerarna kan följa resan på en separat skärm.

Det här paketet är **v1.4.0**. Standardinställningarna är gjorda för Domination, inte för ett valfritt skepp. Den här versionen har testats med simulerade periferier och förenklad fysik. Den är inte verifierad i en Minecraft-värld.

## 1. Installera på rätt dator

Säkerhetskopiera världen, programmen och loggarna. Säkra skeppet och stäng av den gamla Core innan du byter filer. Kopiera **alla filer** från rätt mapp till roten på respektive CC:Tweaked-dator. Blanda inte moduler från olika versioner.

| Dator | Kopiera från | Uppgift |
| --- | --- | --- |
| **Core** | [`core/`](core/) | Styr skeppet, läser sensorer och sparar loggar. |
| **Bridge** | [`bridge/`](bridge/) | Tar emot dina flygorder och visar aktuell status. |
| **Passenger** (valfri) | [`passenger/`](passenger/) | Visar resan på en avancerad monitor. Kan inte styra skeppet. |

Varje dator som kör WeCruise behöver ett direkt anslutet modem. Core behöver också skeppets sensorer, motorstyrningar, brännare och en nedåtriktad radar. [Kalibreringsguiden](CALIBRATION.md) visar hur du kontrollerar att de matchar din installation.

## 2. Kontrollera skeppet och starta

1. Kör `domination_preflight` på Core medan skeppet fortfarande är säkrat. Programmet läser periferierna och sparar `domination_preflight.txt` utan att ändra motorer eller brännare.
2. Kontrollera motor-ID, riktningar, radarn och att alla 42 brännare för standardbygget känns igen och får redstone-signal. Om något saknas, följ [kalibreringsguiden](CALIBRATION.md) innan du startar.
3. Starta Core först, sedan Bridge och eventuellt Passenger. Kommandona nedan använder Domination-byggets exempel-ID:n. Byt dem om dina datorer har andra ID:n.

| Kör på | Exempel | ID:t i kommandot är… |
| --- | --- | --- |
| Core #2 | `domination_core 0` | Bridge-datorns ID |
| Bridge #0 | `domination_bridge 2` | Core-datorns ID |
| Passenger #1 | `domination_display 2` | Core-datorns ID |

På Passenger kan du ange monitorns namn som ett andra argument om du vill välja en viss skärm.

## 3. Gör första flygningen

Välj en kort rutt med fri väg både framåt och uppåt. Radarn mäter marken **under** skeppet; WeCruise kan inte se hinder framför dig eller kontrollera att hela skrovet har frigång.

1. Tryck **T** på Bridge för att kontrollera länken till Core.
2. Tryck **G**. Ange destinationens **X** och **Z**, hur många block över marken skeppet ska hålla vid ankomst och ett namn om du vill. Du väljer inte krysshöjd i bryggan.
3. Ange `north`, `south`, `west` eller `east` för önskad riktning vid ankomst. Lämna tomt för inflygningskursen.
4. Skriv `FLY` för att bekräfta. En ny flygorder ersätter den pågående rutten.

Under resan klättrar skeppet först och riktar sedan in sig för kryssning. Vid destinationen väntar det i `ALIGN` tills position, fart, kurs och radar tillåter nedstigning. När du ser `ARRIVED` fortsätter Core att hålla höjd och kurs.

**H** avbryter rutten och försöker bromsa och hålla position och höjd. Stabiliseringen fortsätter; det är ingen nödbrytare. **Q** stänger bara bryggkonsolen. En förlorad brygglänk stoppar inte Core eller den pågående flygningen.

## Om något inte fungerar

| Det du ser | Börja här |
| --- | --- |
| `NO LIVE LINK` | Kontrollera att Core kör, att båda modemen är anslutna och att Bridge pekar på rätt Core-ID. |
| `Wrong captain ID` | Core måste startas med Bridge-datorns ID, inte sitt eget. |
| `Motor health not ready` eller `Burner health not ready` | Läs aktuell status på Core och kontrollera periferierna med `domination_preflight` när skeppet är säkrat. |
| Skeppet väntar i `ALIGN` | Kontrollera markradarn och ankomstriktningen. Core väntar på stabil kurs och position innan det sänker skeppet. |
| `FAULT` | Läs felorsaken på Core. En avbruten rutt startar inte om automatiskt. |

### Hitta flygloggen

Core sparar loggar under `domination_logs/session_NNNN/`, internt eller på en skrivbar diskett. Exportera **hela sessionsmappen**, inklusive alla numrerade CSV-filer. Om lagringen byttes under samma körning kan loggarna ligga på båda enheterna. Använd `bootId` i metadata för att hitta delarna som hör ihop.

## Fördjupning och tester

- [Kalibrering och provflygning](CALIBRATION.md): kontrollera installationen och prova funktionerna steg för steg i Minecraft.
- [Teknisk flygreferens](FLIGHT-REFERENCE.md): ballongzoner, stabilisering, ankomstvillkor och loggformat.
- [Testresultat](TEST_RESULTS.txt): vad de simulerade testerna täcker och vad som behöver provas i spelet.

Kör testsviten från repots rot med `texlua`:

```sh
texlua tests/flight.lua
texlua tests/integration.lua
texlua tests/integration.lua yield
texlua tests/zones_logging.lua
texlua tests/v140.lua
```
