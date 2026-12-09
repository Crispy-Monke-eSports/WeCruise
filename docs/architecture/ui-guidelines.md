# UI-riktlinjer för WeCruise

WeCruise är ett operativt system, inte en landningssida eller en demonstrationsdashboard. Bridge är besättningens flygverktyg, Passenger informerar resenärer, Core och Audio är driftterminaler.

## Granska varje vy före ändring

- Ta bort eyebrows, overlines och rubriker som upprepar fliknamnet eller nästa rubrik. En rubrik ska identifiera något användaren inte redan ser.
- Ta bort överförklarande mikrocopy, generiska instruktioner, slogans och beskrivningar av implementationen. Om en knapp behöver en instruktion för att förstås, förbättra knappens namn.
- Visa bara information som behövs i den aktuella uppgiften. Lägg protokoll, ID:n, revisioner, råa felkoder och detaljerade sensormätningar i diagnostik, inte i normala flygvyer.
- Använd en tydlig huvudåtgärd i varje situation; alternativ är enklare textåtgärder. Inga dekorativa badges, staplade kort, upprepade bakgrundsytor eller onödiga animeringar. Uttryckligen önskade visuella funktioner ska bevaras; ta inte bort dem med hänvisning till generella designregler.
- Visa data med enheter och relevant precision. Ingen falsk noggrannhet eller utfyllnad. Saknade eller gamla data är inte aktuella värden.
- Skriv kort, konsekvent svenska. Beskriv konsekvensen av betydelsefulla order, inte intern kod. Säkerhetsrelaterad information, sökgränser, fel, orderutfall och faktiska mätvärden får inte döljas bara för att vyn ska se ren ut.
- Låt navigationsflikar, knappar och statusmeddelanden behålla sitt faktiska beteende. Kontrollera klickytor, långa namn, små terminaler, frånkoppling, fel, väntande beslut och bekräftelser. Inget klickbart utseende utan funktion.
- Bevara den befintliga färgpaletten där den fyller en funktion. Färg ska signalera val, åtgärd eller avvikelse; inte vara dekorativ utfyllnad.

## Rollspecifikt

Bridge: snabb åtkomst till flygplan, avgång, ankomstbeslut och HÅLL utan permanent röd huvudknapp. Diagnostik under Mer.

Passenger: destination, fas och relevanta resmått. Ingen upprepning av fasen som separat bildspelssida. Behåll den uttryckligen önskade roterande varumärkesrubriken (WeCruise, En del av WeAB Group, LZ 01 Domination), fasberoende bildspel, läsbara mätvärden och manuella vyer.

Core/Audio: teknisk driftinformation är relevant här. Prioritera felorsaker och kompakta statusrader framför varumärkesrubriker. Bevara diagnostik som behövs för felsökning.

## Referenser

- [Innovatemap: 6 Signs of AI-Generated UI](https://innovatemap.com/resource/signs-of-ai-generated-ui)
- [GOV.UK: Writing for user interfaces](https://www.gov.uk/service-manual/design/writing-for-user-interfaces)
- [Nielsen Norman Group: Usability heuristics for complex applications](https://www.nngroup.com/articles/usability-heuristics-complex-applications/)
- [Nielsen Norman Group: Progressive disclosure](https://www.nngroup.com/articles/progressive-disclosure/)

UI-regressioner ingår i main-diagnostiken. Ingen separat blockerande förhandstestning.
