# Testflygning för LZ 01 Domination

På Bridge: **Mer → Testflygning → Starta test**. Börja med ett stillastående,
friskt skepp och ett område där Domination får manövrera utan trafik. Core
flyger vid behov först till testbasen (X433 Z63) och startar proven först efter
verifierad ankomst dit. Samma flyg-ID och Recorder följer hela körningen.
Ingen teststart vid en alternativ landningsplats.

## Vad den mäter

| Moment | Vad vi vill få svar på |
| --- | --- |
| Fyra 170°-svängar på Y185 | A/B: huvudmotorer mot huvudmotorer med radargodkänd T1-hjälp. Båda varianterna körs åt båda håll. Tid till stabil kurs, översläng, sidodrift och allokerad T1-hjälp journalförs. |
| Fyra fram- och återben, Y185 / Y165 / Y165 / Y185 | Hur mycket motorpådrag krävs för samma fart på respektive höjd? Varje höjd provas i båda riktningarna. Farttak 6 b/s; lokal radar eller tillgänglig bromsförmåga får sätta ett lägre tak. |
| Kursvändning inför varje ben | Hur lång tid tar en verklig 180°-vändning med ordinarie girreglering? Recorder visar huvudmotorer, T1, girhastighet, bromsning och översläng. |
| Bromsning efter varje ben | Hur lång blir den uppmätta stoppsträckan jämfört med modellens prognos? Ingångsfart, uppmätt sträcka och eventuell nödbroms särredovisas. |
| Sex blocks sidoförflyttning respektive sväng och framåt | Tid och slutfel för två normala lokala manövrer. |
| Höjdprofil upp mot Y205 och ned mot Y165 | Stig- och sjunkhastighet, gasvolym, lyftreserv, mättnad och eventuell höjdplatå. |
| Normal återfärd och ankomst | Kolla att hela förloppet fungerar, inklusive inbromsning, frigång, ETA och slutläge. |

En höjd måste uppnås och hållas innan nästa ben startar. För sänkningen krävs
utrymme för både höjdändringen och minst 45 blocks observerad frigång. Ett
kryssningsfönster kräver minst 12 sammanhängande sekunder med stabil fart,
höjd och kurs utan mättnad eller nödbroms. En avbruten eller för kort mätning
får inte ersättas med ett antaget värde. Jämför samma riktning och överlappande
korridor från Recorder, med liknande massa och styrförutsättningar; skillnad
i lufttryck mellan höjderna är en del av mätningen. Fartprov med samma farttak
visar framför allt skillnad i pådrag, inte vilken höjd som har högst toppfart.

En T1-sväng utan registrerad T1-allokering är inget bevis för att hjälpen är snabbare eller långsammare. Bekräfta faktisk utskrift och återläsning i Recorder, inte bara beordrad hjälp.

Kampanjen ändrar inte kalibreringen från ett testresultat. Den använder
ordinarie regulator och skydd, utan råa motororder, tömning av ballonger eller
planerat kraftbortfall. Avsiktliga givarfel, stopp vid felaktig motoråterläsning
och brännarnas minvärde hör till regressionstesterna. Om brännarens kommando
naturligt når 5 under flygningen kan Recorder visa om avläsningen också är 5;
om det inte observeras är det inte verifierat i Minecraft.

## Avbrott och export

HÅLL avbryter testet. Vid för låg frigång, otillräckliga mätdata eller annat
avbrott sparas orsaken och Core bromsar; normal återfärd förutsätter att Core
fortfarande har flygbehörighet och tillräckliga observationer. Det befintliga
testområdet och tidsgränsen gäller fortsatt. Omstart kräver färsk återvalidering.
En avbruten fart-/bromsmätning jämförs inte över Core-sessioner. Vid byte från en
äldre testversion återupptas inte den gamla testlistan.

Kopiera hela `/data/flight_recorder/latest/` efter landning och **före nästa
godkända avgång**. Ta även med `/data/test_results/`: journalen har
delresultat och commit, Recorder har tidsserierna, faktisk frigång och
motor-/brännaråterläsning. Se [jämförelseverktyget](../test-results/README.md).
[Tidigare mätningar](../test-results/remaining.md) ligger kvar som historik.
