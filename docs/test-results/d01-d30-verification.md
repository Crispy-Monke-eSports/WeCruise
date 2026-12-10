# Domination: verifiering av D01–D30

Utgångspunkt: `bc0c14e0cd493f0184072caecd5504fb2eb98d9c`. Ändringarna är
avsedda för LZ 01 Domination i Minecraft. En kodändring eller en grön
simulering godkänner inte en verklig prestandavinst. Issues är kvar för
operatörens granskning.

| Issues | Kod och automatisk verifiering | Återstår i Minecraft |
|---|---|---|
| #9–12 | Gemensam M1/M2/T1-allokering, skyddad T1-girhjälp och prediktiv motgir i Core. `actuator_allocation.lua` testar både tecken, mättnad och ny radarlease. | Matchade 90°/180°-prov, gir, drift och stabilisering. 45–60 s är ett utvecklingsmål, inte ett uppmätt resultat. |
| #13–16 | Lyftreserv, kompensation vid lutning, höjdåterhämtning och tillåten stabilisering under FAULT. `vertical_recovery.lua` och `safety_supervisor.lua` testar saknade data, skydd och gaslease. | Mät höjdförlust, reserv, lutning och återfyllning. Den uppmätta reservmodellen kan inte garantera återhämtning vid verklig lyftbrist. |
| #17–18 | Beständigt tak för verifierad kinetisk identitet och begränsad allokering vid motorbortfall. Mockad omstart, läs-/diskfel, och motorbortfall utan skrivning till bortfallen motor. | Prova omstart på samma nät och varje kontrollerat motorbortfall. Ingen ny destinationsbehörighet vid bortfall. |
| #19–21, #24–29 | Tidssatt val bland tillåtna manövrer, signerad backning/diagonal, skyddade överlapp, bromsning och fasgränser. `navigation_time_model.lua`, `flight.lua`, `passenger_performance.lua`. | Jämför samma rutt och last, båda riktningar, tid, stoppavvikelse, lutning och frigång. Ingen obelagd fartbonus för en viss höjd. |
| #22–23 | Skyddad stigning och prediktivt vertikalt stopp med återfyllning och bevarad ankomstdwell. | Prov på flera höjder, med loggad lyftreserv och slutfas; jämför mot samma mål och starttillstånd. |
| #30–33 | Begränsade estimat för respons/motstånd, teckenspecifika kalibreringsvärden och valfri mätbaserad stressbudget. `adaptive_model.lua` och `actuator_allocation.lua` testar filter, avbrott, hårdvarugräns och fallback. | Individuella motorkoefficienter är neutrala tills parvisa prov finns. Faktiska nätmätare och stresskoefficienter måste verifieras innan prediktiv begränsning aktiveras för den riggen. |
| #34–36 | ETA av Core, loggad tilldelning/utförd skrivning/oberoende avläsning och Bridge-diagnostik. Recorder, klient- och Pocket-tester samt offline ETA-jämförelse. | Kalibrera ETA-fel mot hela färder. Kontrollera Pocket-läsbarhet och Recorder-utrymme samt CPU/tappade rader under jämförbar verklig färd. |
| #37–38 | Beständig separat testjournal, exporter och strömmande jämförelse mellan färder/commits. Lua-mockar strömavbrott och diskfel; Python testar segment, versionsbyten, databrister och avbrott. | Kontrollera journalen efter en verklig uppdatering mitt i prov och kör jämförelsen på råarkiven från 0bfd307/163df9c när de finns tillgängliga. |

[Kalibrering och manöverpolicy](../architecture/passenger-performance.md) ·
[Vertikal återhämtning](../architecture/vertical-recovery.md) ·
[Adaptiv modell](../architecture/adaptive-performance.md) ·
[Export och jämförelser](README.md) · [Testjournal](remaining.md).

Spara hela Recorder-exporten före nästa godkända avgång. Börja med
kontrollerad uppstart, HÅLL och ordinarie kryssning/ankomst. Samla sedan
matchade testpar vid tillräcklig frigång. Ta med full Git-commit, session,
last, höjd, tryck, minsta frigång, toppvärden, faktisk stopptid och
utfall. Blanda inte vattennära eller avbrutna körningar med godkända
observationer utan att markera skillnaden.

## Uppföljning efter granskning

- **Motorstopp och lease:** skilj på nåbarhet, tillgänglighet för allokering
  och verifierad avläsning. Ett skrivbart drivsystem som har felaktig
  avläsning tas ur normal drift men får fortfarande ett stoppkommando.
  Loggen skiljer skickat nollkommando från bekräftat motorvarvsmål på noll. Ändrade
  nät, gränser eller budgetar omprövas före och efter motoranrop som kan pausa.
- **Bromsförmåga:** Core beräknar en gemensam nedåtriktad begränsning med den
  observerade bromsresponsen och den kapacitet som faktiskt är tillgänglig.
  Det styr både kollisionsskydd, planering, fartreglering och ETA.
- **Motorallokering:** begärd kraft och moment fördelas inom aktuella
  motor- och nätgränser innan skrivningen. T1 kan bidra med extra
  girmoment i en skyddad sväng, inte i ordinarie kryssning. Mockar
  verifierar tecken, gränser och att restfel inte bygger upp mer trim.
- **Journalen:** resultatets identitet och commit följer checkpointen
  före den separata journalskrivningen. Ett särskilt test simulerar en omstart
  efter checkpointen och återställer den saknade raden utan att tillskriva
  den den nya programversionen. Kampanjvalet hoppar endast över jämförbara
  journalförda försök med samma testversion och commit.
- **Krysshöjd:** tidsmodellen kan använda jämförbara höjdserier, men
  ingen profil har aktiverats. Underlaget räcker bara för ett
  jämförbart marschprov vid Y185.
