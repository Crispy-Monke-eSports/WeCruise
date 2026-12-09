# WeCruise – Bridge Pocket Migration

> Historisk migrationsrapport. Kaptenbyte, fasta ID:n och installationssteg nedan gäller inte aktuell drift. Se [README](../../README.md) och [installationsguiden](../../boot/README.md).

Status: implementation tillagd i Pocket Bridge-PR; fysisk installation, main-diagnostik och Minecraft-verifiering återstår. Implementationsbas: f822f05a3650651137cd1e3168495d017df57c58. Planen nedan är historisk designreferens; avvikelser och faktisk kod anges sist.
Mål: ersätt stationär Advanced Computer som kaptensterminal med Advanced Pocket Computer. Pocket-first mobilappskänsla, permanent bottennavigation. Core #2, Passenger, Audio och A/B-distribution kvarstår. Planen omfattar även explicit direkt godkänd avgång, enligt operatörens senaste instruktion.

## 1. Inventering och avgränsning

I basen äger domination_bridge.lua start, UI/dialoger och parallella send/receive-loopar. domination_bridge_commands.lua äger session, 3 s freshness, sekvensnummer, en ordinarie köplats, urgent HOLD, 2 s omsändning och 20 s timeout. domination_bridge_view.lua är stationär 51×19 med enkel kompakt fallback; domination_bridge_graphics.lua har färgpalett och teckengrafik. src/shared/domination_bus.lua söker direktanslutna modem inklusive back, har Rednet och råmodem för Bridge/Core-kommandon. Core status broadcast via Rednet. Core accepterar ett enda konfigurerat kapten-ID, idag 0; Bridge använder Core-ID 2. Pocket får ett nytt faktiskt ID. Bootloadern distribuerar samma platta rollpaket från exakt commit, med A/B-bootstrap och bekräftad programreserv.

Icke-mål: ingen ändring av PID, bromskoefficient, motor- eller radarkalibrering, terrängbedömning, ankomst- eller återstartspolicy, recorder-livscykel, fysik eller aktuatorbehörighet. Ingen direkt motorstyrning från Pocket, ingen relädator, ingen ny roll, ingen fjärrändring av kapten-ID. Direktavgång är en uttrycklig kaptenauktorisering, inte automatiskt godkännande av en rutt.

## 2. Hårdvara och mobil länk

Advanced Pocket Computer med Wireless Modem, helst Ender Modem vid längre avstånd (båda ändar måste stödja nödvändig trådlös väg). Behåll Cores eventuella kabelmodem för Audio och andra klienter. Ender Modem innebär inte chunk loading; testa spelare, inventory/hand, stängd GUI, förflyttning och chunkgränser på faktisk server. Ingen garanti att uppdatering/länk fortsätter i avlastad chunk. Kontrollera CC:Tweaked-version, os.getComputerID(), term.getSize(), term.isColor(), pocket API, peripheral.getNames(), peripheral.find("modem"), isWireless(). Standardmål 26×20 tecken; faktisk term.getSize() är auktoritet. Källreferenser: https://tweaked.cc/module/pocket.html, https://tweaked.cc/event/mouse_click.html, https://tweaked.cc/peripheral/modem.html .

Behåll rollen bridge, befintlig bus och protokoll v3 där möjligt. Om modem saknas visa offlinevy utan krasch. Återöppna kanaler på attach/reconnect med begränsad backoff, inga flygorder som följd. Link-ready är inte boot-ready. Färsk status, rätt protokoll, rätt kapten-ID och mottagen terminal ACK är separata tillstånd. Vid länkförlust fortsätter redan godkänd flygning i Core; ingen automatisk HOLD eller ny bekräftelse. Visa statusålder och markera gamla värden. Inaktivera ordinarie order och invalidatera bekräftelsedialoger om session, revision, behörighet eller freshness ändras. Vid osäker tidigare order: visa okänt resultat, läs om Core-status; skicka inte automatiskt en ny order. En redan mottagen order kan ha verkställts. HOLD kan försöka levereras med känd tidigare session och rätt kapten-ID även vid stale status enligt befintlig policy, med tydligt okänt leveransresultat. Ingen lokal kvittens utan matchande Core-ACK.

Befintlig Rednet-ID-baserad trust-modell är inte kryptografiskt autentiserad; Ender Modem utökar exponeringsytan. Ingen säkerhetsgaranti i otillförlitlig multiplayer. Autentisering kan bli separat framtida projekt.

## 3. Pocket-first layout och navigation

WeCruise marinblå, turkos accent, färg + text för status. Native terminalfont, kompakta etiketter, små text-/semigrafikikoner, ingen stor logotyp. Fyra fasta flikar i nederkant: Hem | Plan | Nav | Mer. Ingen permanent röd HOLD-knapp. HÅLL finns som tydlig, direkt åtgärd under Mer samt under aktiv flygplan; ska vara möjlig via högst två klick från normal vy, utan extra bekräftelse och utan att överlappa andra touchytor. Bottom tabs är kvar även i formulär; lämnar man en redigerad draft bevaras den lokalt inom sessionen, men gransknings-/godkännandetillstånd måste återvalideras. Inga flygorder enbart av sidbyte, tangentfokus eller återställd draft.

26×20 referensbudget:
1–2: WeCruise / aktiv vy, Core-länk, observer/kapten eller statusålder
3–4: primär fas, viktig varning eller orderstatus
5–14: vyinnehåll, rullning/paginering vid behov
15–17: kontextuell åtgärd, eller gransknings-/bekräftelsekontroller
18: aktuell kvittens eller kort blocker
19–20: fast bottennavigation, fyra tydliga hitboxar
Ingen avsiktlig överlappning; långa felmeddelanden kan öppnas i fullständig rullningsvy. Vid otillräcklig storlek visa kompakt diagnostik istället för felplacerade bekräftelser. Testa 26×20, 25×18, 51×19, resize, långa etiketter, stora negativa koordinater. Touch/klick och tangentbord/paste ska fungera. Ingen genväg som råkar skicka order vid textinmatning.

Hem: fas, destination, progress, ETA när giltig, fart, Y, hoverfrigång, återstående sträcka, beordrad huvudmotor-RPM och driveLimit (inte förväxla med uppmätt rotationsfart), aktiv radar/säkerhetsstatus/recorder. ARRIVED/REVALIDATING, SEARCH_SITE, returning, recovery, HOLD, FAULT och WAIT_CAPTAIN_DECISION måste synas. Saknad mätning = --, inte noll. Klick på varning öppnar diagnostik.

Plan: redigerbar draft med X, Z, hover 1–255, namn max 48, slutkurs N/S/V/Ö/gradtal/automatisk inflygningskurs. Ändliga tal, kontrollera Core-validitet och tillåt negativa koordinater. Tangentbord, paste, klickbara fält, valfri numerisk keypad. Review visar alla värden utan klippning, avgångsval och explicit submit. Plan har även aktuell accepterad rutt, separat avgångsklartecken när väntande, aktiv flyghantering/HÅLL och ankomstbeslut. Visa ursprunglig/effektiv/kandidatdestination vid sökning. Ingen ny kaptenfråga enbart vid restart/sensoråterhämtning eller havs-hover.

Nav: X/Z/Y, kurs/slutkurs och kompass, horisontell/vertikal fart, ETA och distans, höjdbörvärde, central hover (havsyta Y63 enligt Core), lokal skrovfrigång och boxfrigång med tydligt skilda etiketter. Ingen påhittad radarkarta eller lokal säkerhetsbedömning.

Mer: System (sju motorer, faktiska order och readback där tillgänglig, gaszoner FORE/MID_A/MID_B/AFT, burner count, lyftreserv, gyro, mass/inertia, radargrupper och full säkerhetsorsak), Recorder (status, storlek, drops, flightId), Ljudutrop, Länk/versionsstatus (aktuell Core/Bridge SHA, bootstatus, kapten-ID), HÅLL, stäng. Paginering; endast Core-fält som faktiskt finns, additiv telemetri om nödvändigt utan nya periferianrop i UI. Stäng/lås presentation ska inte ändra flygning. Ingen fjärr-Core-reboot eller loggradering.

Ankomst: kontextuell vy i Plan, endast aktivt kaptenbeslut när Core WAIT_CAPTAIN_DECISION och aktuell arrivalDecisionId. Visa begärd höjd, minsta säkra höjd, blocker och relevanta radarer. Ändra hover eller godkänn sökning med de faktiska Core-gränserna (radie, antal, tid). En sökbehörighet omfattar fortsatt automatisk ankomst; ingen andra dialog. Annars passiv ankomststatus. Stale dialog kan inte bekräftas.

## 4. Två avgångsval

Standard: Invänta klartecken. Befintliga plan/depart, WAIT_CLEARANCE, pre-departure enligt ljudpolicy. Plan accepterad betyder inte att skeppet får röra sig. Efter Core-ACK granska faktisk accepterad destination före separat depart med planId/planRevision.

Nytt alternativ: Godkänn direkt. Review visar full destination och vald direktavgång, med explicit "GODKÄNN FLYGNING". Inga automatiska omorder vid reconnect, öppnad sida eller omstart. Ingen tidsfördröjning införd; Core får påbörja ordinarie avgång när säkerhetsvillkor medger det. Pre-departure utelämnas; departure spelas enligt befintlig händelsepolicy när avgångsproceduren kan börja. Övriga ljud och global mute oförändrade.

Föreslagen implementation: nytt explicit atomiskt kommando plan_and_depart, inte UI-kedjan plan -> depart. Äldre Core avvisar okänt kommando; additiv capability i status så Pocket inte visar aktiv direktknapp på äldre Core. Befintligt go är i dag synonym för plan, ändra inte dess betydelse. Använd samma commandVersion 3, request-id, sequence, coreSession, issuedAt, avsändar-ID, trimData och receipt/ACK. I Core ska kommandot gå genom samma validering som plan och depart: giltig destination, ingen aktiv icke-ARRIVED-rutt, ingen recovery/bootResume/holdPending eller oläsbar checkpoint, färsk pose och motor-/brännarhälsa, samma fault-policy (ingen tyst felkvittering utöver befintlig behörig avgång). Radar/lyft- och övriga avgångsspärrar kvar i ordinarie DEPART och Safety. Kontrollera att ny order inte tränger undan en aktiv rutt utan HOLD. Ingen implicit fallback till väntande plan vid avvisning.

Föreslagen F:planAndDepart: arbeta på en privat mission draft, normal M.plan-validering och M.clearance/M.start på samma draft med samma ID, planRevision=1, authorized, recordingStarted=false, normal generation fence. Publicera inte ett mellanliggande WAIT_CLEARANCE eller en ljudhändelse som får Audio att spela pre-departure. Separera semantisk planloggning från det hörbara legacy-ledgret: explicit skip av before_departure redan innan ny draft blir synlig, alternativt separat plan-audio-parameter; inte global mute och inte en ny ljudhändelse som äldre Audio tolkar som pre-departure. Ljudhistoriken ska inte återinföra utelämnat ljud efter reboot. Registrera explicit avgångsval i checkpoint (additivt validerat fält med legacy default wait, schemaändring bara om nödvändigt) och recorderns flight plan/metadata, även om aktuell recorder ännu avser tidigare resa. Ny recorder kan endast ersätta föregående vid faktisk påbörjad ny resa under godkänd behörighet. Samma ID genom approval, start, recorder och restart. En ny accepterad plan kan inte radera gammal logg.

Persistens: durable checkpoint före framgångsrik terminal ACK och före att ny rörelsebehörighet kan användas av navigation/aktuatorer; verifiera befintliga Core:persist och generation guards. Vid checkpointfel fail closed utan ny rörelse. HOLD får preempta normal order även under långsam I/O. Hantera rätt fence om HOLD kommer under persist; aldrig återpublicera en upphävd draft eller svara framgång om den inte committed. Validera gammal checkpoint med saknat avgångsval; godkänd rutt återupptas automatiskt efter fresh guards, oavsett avgångsval. Pågående eller felaktig order får inte ge ny approval. Duplicate request returnerar samma terminala resultat, inte två flyg-ID eller dubbla ljud. Inget UI-styrt ljudkommando för att försöka tajma skip.

## 5. Koduppdelning

Behåll ett Bridge-paket och samma startargument. Föreslagen:
- domination_bridge.lua: start, val av renderer, UI/send/receive/reconnect-koordinering.
- domination_bridge_model.lua: presentation, capability, färskhet, kommando-/behörighetsstatus, blocker. Ingen flygauktoritet.
- domination_bridge_input.lua: sidnavigation, draft/editor, fokus, bekräftelseguard, gemensam kommandoväg.
- domination_bridge_pocket_view.lua: 26×20 renderer, hitboxar och scroll. Reuse grafikpalett.
- domination_bridge_commands.lua: behåll sekvenser, retry, receipt/ACK, urgent HOLD; explicit read-only och stale lifecycle. Ingen ny command state per vy.
- domination_bridge_view.lua: behåll stationär fallback under migrationen (obehörig observer efter övergång).
- domination_bridge_graphics.lua: befintliga primitiv/formattering.
- Core Flight Manager/Mission/Communication/flight events/checkpoint/telemetry och recorder: endast förändringar nödvändiga för atomisk direktavgång och dess provenance. Ingen separat motorlogik i Pocket.
- Audio: behåll kompatibel event-konsumtion; inga nya ljudfiler.

Pocket identifieras genom pocket-API och terminalstorlek; term.getSize() auktoritativ. Ingen GPS eller remote peripherals behövs i Pocket. Befintlig paketverifiering, sync_bus.py och Lua-syntax i CI. Inga nya nät-/periferianrop från renderern.

## 6. Etappordning

P0 Inventering: verkligt Pocket-ID, modem, skärm, serverns CC-version, storage, trådlös Core-väg, test utan rörelse. Dokumentera utfallet.
P1 Modell/input: flytta UI-/dialoglogik från coordinator, återanvänd kommandokö, desktop feature parity. Ingen förändrad flygpolicy.
P2 Pocket UI: fyra fasta bottenflikar, alla vyer, editor, review, kvittens, fault/arrival, HÅLL under aktiv flygning och Mer. Mock terminal med cellmatris, bounds, resize, clickmap och snapshot-fixturer.
P3 Atomisk direktavgång: ny capability och kommando, Core validering/persistens/fence, checkpoint metadata, recorderstart och ljudskip. Testa både legacy och nytt val med hela Core-kommandoflödet. Default wait.
P4 Mobil länk: attach/detach, stale data, read-only, osäker ACK, Core-sessionbyte, Pocket omstart, queued order/HOLD, ingen dubbel submit. Kommandoregister i Core oförändrat utöver explicit ny operation. Regressioner för Rednet/raw, dubletter, reordered status/ACK. Skjut om möjligt upp klientens auto-reboot under pågående kritisk order/confirm med begränsad budget och bevarad HOLD; annars tydlig okänd outcome utan replay. Ingen Core-reboot.
P5 Distribution: behåll bridge-roll och A/B-bootloader, klient sync till Core, kall/varm start, offline cached boot, uppdatering under länkförlust. CI package limits, synkroniserad bus, mock Pocket boot. Dokumentation.
P6 Fysisk övergång: installera Pocket som observer, verifiera status, modem, vyer, Core SHA och uppdatering, testa att obehörigt ID avvisas. När skeppet är säkert parkerat, inga pending/active order, verkställ avsiktligt kapten-ID-byte enligt nedan. Prov med kort resa, väntande klartecken, direktgodkännande, ljud, HOLD, länkförlust, Pocket-restart, Core-restart under godkänd rutt. Behåll gamla Bridge som observer/reserv; efter prov kan den avvecklas.
P7 Avslut: verifiera regressionssviter och praktiska loggar; uppdatera boot/startup-dokumentation och migration-status. Inga claims om fysisk validering före prov.

## 7. Kontrollerad installation och kaptenbyte

1. På Pocket: kontrollera ID i lua med os.getComputerID(), modem och terminalstorlek. Notera ID som POCKET_ID; hitta inte på ID.
2. Installera bootloadern på Pocket från verifierad main/commit, temporärfil och syntaxkontroll. Skapa startup.lua med shell.execute("/wecruise_boot.lua", "bridge", "2"). En ny tom enhet behöver nätåtkomst första gången. A/B gäller sedan automatiskt. Om äldre stationär Core kör en commit utan Pocket-vy kan klienten synkas dit; planera test när Core kör kompatibel commit.
3. Starta Pocket först som läsande observer; Core #2 har ännu kapten 0. Bekräfta online och fel kapten-ID, inga kommandon. Testa länk utan att ändra behörighet.
4. Säkra skeppet. Använd befintlig stationär Bridge för HOLD när det är lämpligt; verifiera faktisk säker position, avslutad/ingen aktiv eller väntande plan och durable checkpoint. HÅLL är stabilisering, inte strömavstängning. Välj lämplig tid för manuell Core-omstart.
5. Säkerhetskopiera Cores startup.lua, ändra endast Core-startargument till shell.execute("/wecruise_boot.lua", "core", "<POCKET_ID>"). Bevara övrig lokal konfiguration. Manuell Core-omstart. Ändra inte Core-ID, blackbox, recorder eller ljud. Kontrollera färsk Core-status med nytt captainId, rätt gitCommit och fungerande gyro/hälsa.
6. Verifiera att Pocket får ping/receipt/ACK och stationär Bridge inte får orderbehörighet. Ingen parallell kaptenlista. Provflygning efter säkert driftläge. Vid rollback: samma säkra process, återställ startargument 0 och starta om Core manuellt. Fysisk stationär reserv är inte samtidigt behörig. Ingen omstart av Core från Pocket.

## 8. Definition of Done

- Alla befintliga Bridge-funktioner tillgängliga på verklig Pocket 26×20, utan överlapp eller klippta kritiska värden; fyra bottom tabs. HÅLL under Mer/aktiv plan fungerar utan extra godkännande.
- Plan/default wait: inga motororder före separat approval, pre-departure exakt en gång enligt policy. Direkt: ett explicit commit, ingen WAIT_CLEARANCE, inga pre-departure-ljud, normal departure och övriga utrop; inga nya kaptenbeslut på Core-restart. Core-ACK styr UI.
- Direktavvisning vid felaktig destination, fel captain/session/protokoll, stale pose/health, checkpointfel, pending HOLD, aktiv rutt; inget oavsiktligt planbyte eller ny movement authority. Duplicat, försenade ACK, HOLD under order/persistens, reboots före/efter commit, stale confirm, schema legacy, no capability. Färdiga loggar bevaras tills ny resa faktiskt börjar.
- Testa alla faser inklusive havs-hover, återhämtning, WAIT_CAPTAIN_DECISION, alternativsökning, ARRIVED/REVALIDATING, returning. Sök och höjdval bevarar planRevision/decisionId/session-checks. Observer kan läsa men aldrig utföra order.
- Offline, attach/detach, borttappad länk, obekräftat resultat, Core/Pocket-restart, klientuppdatering och A/B rollback. Ingen oavsiktlig omsändning av gamla order, ingen Core-reboot från Pocket, ingen spontan HOLD.
- CI: gamla Lua/Python-sviter + nya bridge_pocket_view, bridge_input, direct departure/command integration, audio/checkpoint/recorder lifecycle, mock back-modem/boot. Jämför gamla flight regressioner. Dokumentera riktiga prov, faktiska hardware IDs och kända begränsningar. Ingen deklarerad full migration innan fysisk verifiering.

Planbeslut utan färdig hårdvaruinformation: 4 flikar, default vänta, stationär fallback under övergång, ny atomisk operation i v3, Ender Modem rekommenderat men inte krav. Faktiskt Pocket-ID och serverbeteende fastställs vid P0. Inga körbara filer ändras i denna plancommit.

## 9. Implementerad lösning och avvikelser från planen

- `domination_bridge.lua` återanvänder nuvarande asynkrona kommandokö, dialoggranskning och transport. `domination_bridge_pocket_view.lua` är aktiv renderer på både Pocket och Advanced Computer; den äldre stationära rendererns filnamn ligger kvar som alias för boot-manifestet. Modell/input ligger kvar i den befintliga coordinatorn i stället för att införa extra moduler i detta steg.
- Fast två rader hög bottennavigation, rullningsbara sidor/dialoger, keyboard/paste och klick; standardlayout 26×20. HÅLL under Mer eller aktiv/väntande Plan och inga röda permanenta kontrollknappar. Status/kommandofel kan läsas i diagnostik. Saknade mätningar presenteras som --.
- Direktavgång är en explicit atomisk v3-order, med privat draft och checkpoint före publicering. Legacy-plan, radar/lyftgrind, testflygning, ankomstbeslut, sökbehörighet, återstart, recorder-start och global mute bevaras. Föravgångsmilstolpen finns i checkpoint-ledgret men är filtrerad ur både legacy- och moderna ljudvyer. Ingen ny ljudfil.
- Link open sker med pcall och begränsat omförsök när modem saknas. Attach/detach invalidaterar freshness. Statussekvenser, kapten-ID och Core-session styr kommandokön. Inga automatiska omorder vid klientomstart. A/B-bootstrap, synkronisering och klientens befintliga auto-reboot-policy ändras inte. Fullständig kontroll över Pocket-uppdatering under en pågående kvittens och faktisk chunk-/inventory-livscykel återstår som driftverifiering.
- Inga nya motor-, radar- eller brännaravläsningar, inga kalibreringsändringar. UI visar tillgängliga statusfält; full per-enhetsreadback och kompassgrafik läggs inte till eftersom det inte krävs för övergången.
- Tests: nya renderings- och direktavgångstester samt ett nytt direct-läge i riktiga Core-integrationsharnessen. De körs av befintlig main-diagnostik efter merge, inte som ett krav på förhandstestning. Dokumentera utfallet efter körning. Det fysiska kapten-ID:t måste anges av operatören vid installation (se boot/README.md).

## 10. UI-granskning: undvik AI-antimönster

Granskning av alla aktiva Pocket-sidor, dialoger, bottennavigation och ordermeddelanden. Källor: [Innovatemap – 6 Signs of AI-Generated UI](https://innovatemap.com/resource/signs-of-ai-generated-ui), [GOV.UK – Writing for user interfaces](https://www.gov.uk/service-manual/design/writing-for-user-interfaces), [NN/g – Progressive Disclosure](https://www.nngroup.com/articles/progressive-disclosure/).

- Ingen eyebrow/overline ovanför sidrubriker; huvudflikarna identifieras av bottennavigationen. Undvik upprepade versalrubriker, identiska rubriknivåer, dekorativa knappar, generiska instruktioner och överförklarande mikrocopy.
- Ordinarie sidor visar operativa värden med enheter och korta svenska åtgärdsnamn. Core-ID, råa felorsaker, säkerhetskoder och versionsinformation ligger under Mer. Färg används för aktiv flik, huvudsaklig åtgärd och faktiska varningar.
- Viktiga bekräftelser förankras ovanför bottennavigationen. Alternativa åtgärder är textlänkar. Långt innehåll radbryts och kan rullas; normal drift behöver inte fylla varje rad. Faktiska orderfel kan öppnas i sin helhet från statusraden.
- Föråldrad eller ogiltig pose visas inte som aktuell navigationsdata. Systemfel prioriteras framför test- och återtagningsstatus. Behåll explicit sök-/ankomstgodkännande, valideringsfel och utfall; korthet får inte dölja konsekvenserna av en order.
- Inga ändringar i Flight Manager, motorstyrning eller kommandoprotokoll i denna UI-granskning. Tidigare renderingsimplementation används inte av appen. Nya visuella regressioner körs på main enligt befintlig policy; faktisk Pocket-verifiering återstår.

Den repository-övergripande granskningen har också förenklat Passenger: den önskade roterande varumärkesrubriken och dess ursprungliga animation bevaras, ingen upprepad flygfas i bildspelet, inga överflödiga förklaringar under mätvärden och en faktisk Bildspel-knapp. Gamla Bridge-rendererns filnamn är kvar som alias, inte en separat design. Core- och Audio-terminalerna har kortare statusrader; tekniska diagnostikvärden bevaras. Se ui-guidelines.md.
