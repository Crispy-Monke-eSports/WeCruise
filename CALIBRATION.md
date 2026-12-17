# Driftsättning och kalibrering – LZ 01 Domination

Utgå från [aktuell hårdvaruinventering](docs/hardware/lz01-domination/README.md) och [den aktiva konfigurationen](core/domination_config.lua). Använd säkerhetskopia av världen, säkrad parkering och fri korridor. Avsluta tidigare Core innan enskilda periferier testas. Preflight gör inte automatiska motortester. Ändra en reglerparameter i taget, dokumentera mätningen och bevara Recorder.

## 1. Hårdvara och start

- Core: CC-ID 2. Passenger: ID 1 (inklusive ljud), Audio: ID 3, Bridge: Advanced Pocket Computer ID 5. ID 4 saknar verifierad roll. ID 0 används inte.
- Kör [installationsguiden](boot/README.md) och `domination_preflight` på Core. Kontrollera de 19 radarerna, alla sju RSC och 42 brännare, rätt modem och färsk pose/tryck/fysik.
- Motor-ID: M1=6, M2=3, T1=5, S1=10, S2=2, S3=7, S4=4. Kontrollera att M1/M2:s negativa varvtal ger framåt, att S1–S4:s negativa varvtal ger lyft och att T1:s sidleds- och yaw-tecken stämmer. Gruppernas lager och monteringspunkter finns i inventeringen.
- Verifiera alla rotoromslutningar från den aktuella geometriprofilen efter fysisk ombyggnad. Kontrollera att radarstrålar inte skär skrov/rotorer och att block-, pose- och världsriktningar motsvarar förväntad rörelse.

## 2. Kinetisk kapacitet

Läs den befintliga `ship_Create_Stressometer_1` och nätverksidentiteter under verklig belastning. T1 får normalt sakna nätverksidentitet vid 0 RPM; aktiv motor utan källa kräver felsökning. Verifiera effektmarginal vid enskild och samtidig belastning, först på lågt RPM. Använd aldrig en sparad SU-kapacitet som live tillstånd. `kineticMeters` innehåller huvudstressometern. En restriktiv preliminär budget används endast när live-ID, stress/kapacitet, samtliga flyggrupper och kommandorevisioner är koherenta; annars gäller reaktiv begränsning. Koefﬁcienterna för M/T är konservativa uppskattningar, inte uppmätt fullast. Fysisk nätverksändring eller återmontering kräver ny kontroll. Ta inte bort gamla persistenta begränsningar eller höj gränser utan verifierad drivförmåga.

## 3. Attityd och höjd

Vid säkrad provning börja med begränsat huvudvarv (t.ex. 64) och ordinarie lyftgräns 64. Neutral 48 RPM är reglerreferens, inte ett uppmätt hovringsvarv. Kontrollera att låga hörn får mer lyft, båda riktningarna i pitch/roll, yaw och kombinationer. Vid växande lutning: avbryt och kontrollera tecken och axlar. Verifiera uppmätt native-vinkelhastighet/linjärhastighet mot pose; ställ nativeAngular/nativeLinear till pose om direktmätning är felaktig. Mät faktisk loopfrekvens och `dt`.

Fyra separata ballongzoner. Uppmätt 2026-12-10: FORE/AFT 5147 m³ vardera och MID_A/MID_B 1603 m³ vardera, totalt 13 500 m³ och 42 brännare. Mappning verifierad från saven. Kapaciteterna i `domination_config.lua` är bara startvärden: varje kammares levande `getBalloonCapacity()` ersätter dem vid varje gasavläsning (begränsat till antal brännare × `gasMax`), så ballonger som växer eller krymper vid ombyggnad kräver ingen konfigurationsändring. Brännare i samma kammare som rapporterar olika kapacitet ger DEGRADED, och den senast godkända kapaciteten behålls. Varje ändring loggas som `gas.capacity_changed`. Nya brännare (fler än de 42 i `burnerZones`) kopplas automatiskt till den ballong vars delade volym och målvolym de rapporterar (`gas.burner_adopted`). Under det pollvarvet är gassystemet DEGRADED. En brännare som inte matchar exakt en ballong gissas inte fram: den listas som `zone?` och blockerar start tills den läggs in i `burnerZones`. Kontrollera fyllnad och faktisk fördröjning samt hur gastrim påverkar pitch. Geometrisk mittzonshävarm och relativa uppmätta lyft/volym-koefficienter används vid komplett kammarevidens, med begränsad ändringstakt och gasMidLever som fallback. Gas, kollektiv och höjdreglering ska samverka, inte jaga varandras transienter. Följ `gasFineRate`, `gasPitchGain`, `gasPitchSlew`, `gasRise`, `gasFall`, kollektiv och mättnad i loggen.

## 4. Framdrift, bromsning och ankomst

Normal önskad krysshöjd är Y185; effektiv höjd och tillstånd styrs av navigation, terräng, lyftreserv och live-fysik. GuardY295 är en konfigurerad gräns, inte en uppmätt maximal lyfthöjd. Prova framdrift successivt (64, 96, 128, 192, 256 RPM) endast när skeppet har stabil höjd, marginal och fri korridor. Följ faktisk fart, acceleration, pitch/roll, yaw, nätverksstress och reserver. Mät stopplängd vid olika tryck, massor och farter; ändra brakeAccel/emergencyBrakeAccel först efter reproducerbara mätningar. Aktuella konfigurerade tjänste- och nödbromsvärden finns i config. Ingen garanti om fri volym från enskilda radarstrålar.

Prova lågfarsturn, sidoförflyttning och kort korrigering. T1 har två små propellrar; anta inte samma dragkraft som M1/M2. Mät verklig rotation/dragkraft separat. Vid ankomst: kontrollera att målposition, kurs, central hover, lokalt skrov och alla giltiga radargrupper uppfylls. Ingen slutlig nedstigning över okänd terräng. Verifiera samtidig buffrad inflygning/rotation separat, liksom omstart och förlust av radar. ARRIVED ska bygga på verifierad, sammanhängande ankomstevidens, inte en enstaka höjdmätning.

## 5. Export och acceptans

Kopiera hela `/data/flight_recorder/latest/` efter varje prov, inklusive sessioner över Core-omstart. Se [Recorder](docs/recorder/README.md) och [aktuell flygreferens](FLIGHT-REFERENCE.md). Prova avbruten rutt, HOLD/FAULT, sensoravbrott och omstart först i säkert driftläge. Automatisk CI verifierar mjukvara, inte verklig propellerkraft eller fysisk kollisionsfrihet. Ny fysisk ombyggnad ska uppdatera [hårdvarudata](docs/hardware/lz01-domination/README.md), runtime-profiler och regressionstester i samma ändring.
