# Bridge på Advanced Pocket Computer — aktuell drift

[Hårdvaruregistret](../hardware/lz01-domination/README.md) är auktoritet för fysisk utrustning och operatörsbekräftade roller. Core kör på CC-ID 2. Bridge kör på Advanced Pocket Computer ID 5, Passenger på ID 1 (skärm + utrop) och Audio på ID 3. Stationär Bridge med ID 0 finns inte längre. ID 4 saknar verifierad roll.

Installera med den gemensamma argumentfria bootloadern, se [boot/README.md](../../boot/README.md). Ställ in `wecruise.role bridge` på Pocket. Ingen fast Core-/Bridge-ID-konfiguration behövs; klienten upptäcker Core. Modem i back-platsen eller annan ansluten modemväg stöds. Kontrollera aktuell version, färsk status och kommandokvittens före flygorder.

Pocket har flikarna Hem, Plan, Nav och Mer. HÅLL återkallar rörelsebehörighet; direktavgång är en explicit atomisk order, väntande avgång kräver separat klartecken. Core äger all auktoritet. Inget automatiskt kommando vid UI-byte eller återanslutning. Osäker ACK innebär okänt resultat. Läs aktuell Core-status; skicka inte om en gammal order automatiskt.

Se [README](../../README.md), [command v4](../protocol/command-v4.md) och [ui-guidelines](ui-guidelines.md). Verifiera verkligt modem, chunkbeteende, klientuppdatering och länkförlust i säkert driftläge. Stationär reservinstallation är inte en del av nuvarande skeppsutrustning.
