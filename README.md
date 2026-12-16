# WeCruise för LZ 01 Domination

WeCruise styr ett enda luftskepp i Minecraft med CC:Tweaked och Create Aeronautics. Core styr motorer och brännare. En eller flera Bridge-datorer kan begära en flygåtgärd; bara Core kan godkänna och utföra den. Passenger visar resan och kan spela utrop. En eller flera Audio-datorer spelar samma utrop. De kan inte styra skeppet.

## Installation och uppdatering

[Säkra skeppet och följ installationsguiden](boot/README.md). Ställ in rollen en gång: `core`, `bridge`, `passenger` eller `audio`. Alla använder samma argumentfria startup. Klienterna hittar Core själva; du anger inget dator-ID. Bridge kör på Advanced Pocket Computer med modem, även i `back`-platsen. Core kan använda både trådlöst och trådbundet modem.

Kör [preflight och följ kalibreringsguiden](CALIBRATION.md) innan ny eller ändrad fysisk utrustning används. Första provflygningen bör vara kort, låg risk och ha en fri flygkorridor. Låt alla klienter synka till Core innan du skickar flygorder. Ender Modem håller inte Core-chunken laddad.

## Flyg från Bridge

1. Kontrollera färsk Core-status på **Hem**. Kontrollera hårdvara och sensorstatus under **Mer → Diagnostik** vid avvikelse.
2. Öppna **Plan**, ange destinationens X/Z, önskad frigång vid ankomst och eventuell slutkurs. Granska planen innan du väljer.
3. **Vänta på klartecken** sparar en plan utan att starta flygningen. Ge sedan klartecken för just den planen från valfri Bridge. **Godkänn direkt** begär plan och avgångsklartecken tillsammans, utan föravgångsutrop. Core kan avvisa båda vägarna.
4. Följ flygningen under **Nav**. Om platsen inte kan nås säkert kan Core be om en ny ankomsthöjd eller behörighet att söka en alternativ plats. Godkänd sökning innebär att Core även får landa där när säkerhetsvillkoren är uppfyllda.
5. **HÅLL** finns under **Plan** och **Mer** och återkallar färden och eventuell sökbehörighet. Det är inte ett strömavbrott; Core försöker stabilisera skeppet när det är säkert. Ett uteblivet svar betyder okänt resultat, inte att ordern gick igenom eller nekades.

**Manual override:** öppna **Mer → Full gas framåt** eller **Full gas bakåt** och bekräfta. Autopiloten pausar rutten och begär maximalt fram-/backpådrag oavsett horisontella radarhinder. Motor-, lyft- och hårdvarubegränsningar gäller fortfarande. Välj **Stäng override** (eller **Återgå till rutt** på Hem) för att återvalidera samma godkända destination från aktuell position. HÅLL avbryter även rutten. Läget är inte beständigt och avslutas vid Core-omstart, sensoråterhämtning eller nödstopp; förlorad Bridge-länk avslutar inte läget.

Förlorad Bridge-länk avbryter inte en godkänd färd. Efter omstart eller sensoravbrott får bara en tidigare godkänd, inte återkallad färd fortsätta automatiskt, efter säker återvalidering. En obekräftad plan får inte börja flyga vid omstart.

## Passenger, Audio och felsökning

- **Passenger:** fasstyrt bildspel och pekskärmsvyer. Tryck på WE-logotypen för att navigera. Kontrollera skärmen i den monitorstorlek som används ombord.
- **Passenger och Audio:** anslut högtalare och lägg samma musik i `/audio/music.dfpwm` och utrop i `/audio/announcements/` på varje uppspelande dator. Lokala högtalare hittas automatiskt. Flera Audio-datorer kan användas. Ljudfel påverkar inte flygningen eller passagerardisplayen. Se [installationsguiden](boot/README.md) för trådbundna högtalare.
- **Core:** beständig checkpoint i `/data/blackbox.txt`, preflightrapport i `/data/domination_preflight.txt` och [Flight Recorder](docs/recorder/README.md) för senaste flygningen i `/data/flight_recorder/latest/`. Starta och stoppa inspelningen manuellt från Bridge under **Mer → Färdregistrering**. En aktiv inspelning fortsätter efter Core-omstart med samma ID och ny sessions- och commitinformation; ett sparat stopp återkallas aldrig automatiskt. Invänta Sparad innan hela inspelningskatalogen kopieras. Starta nästa inspelning först efter export om loggen ska behållas. Återställ inte gamla checkpoints över en aktiv installation.

## Teknisk referens

- [Aktuell fullständig hårdvaruinventering av Domination](docs/hardware/lz01-domination/README.md)

- [Radarer, skrov och fysisk konfiguration](SUBLEVEL_BUILD_ADAPTATION.md)
- [Gränssnittsprinciper](docs/architecture/ui-guidelines.md)
- [Core-källanteckningar och bootloaderns storleksgräns](docs/architecture/core-source-annotations.md)
- [Protokoll och orderarbitrering](docs/protocol/command-v4.md)
- [Begränsad testflygning](docs/architecture/test-flight.md)
- [Recorder, export och replay](docs/recorder/README.md)
- [GitHub Actions på main](https://github.com/Crispy-Monke-eSports/WeCruise/actions/workflows/main-diagnostics.yml)

Automatiska tester använder simulerad hårdvara och tidigare inspelade flygdata. De ersätter inte kontroll av verkliga modem, chunkgränser, sensorplacering eller provflygning i Minecraft.
