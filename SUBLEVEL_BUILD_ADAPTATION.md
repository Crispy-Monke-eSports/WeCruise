# LZ 01 – fast sublevelbygge (2026-12-08)

Källa: uppladdad sublevels.zip, r.0.0.0.slvls, post 1, Avionics-kontrollerns PeripheralNames och block entities. Bow/NamedFor = south (+Z). 19 radarblock och 12 propellerlager. Inga manuella namn; Avionics sparar namn per blockposition.

| Riktning | Namn (prefix ship_radar_) | Antal |
|---|---|---:|
| Ned | down_0–6 | 7 |
| För | fore_0–3 | 4 |
| Babord | port_0–2 | 3 |
| Styrbord | starboard_0–2 | 3 |
| Upp | up_0–1 | 2 |
| Akter | saknas | 0 |

Referensblock: down_0, plotkoordinater (20481039,101,20485128). Alla individuella koordinater och propellerlagrens referenspunkter finns i domination_radar.lua. Statisk blockomslutning 57 × 41 × 102, inte propellrarnas svepta volym. Motor-ID och polaritet samt PID bevaras. Aktuell rotationPoint och quaternion korrigerar för masscentrum och lutning; byggnation utanför den uppmätta omslutningen måste kalibreras om. Återmontering som flyttar plotkoordinater eller tilldelar nya namn kräver ny verifiering.

Höjd- och monteringskompenserad minsta nedåtradarfrigång, samtliga förväntade enheter per grupp, stopp vid saknad grupp eller hinder, kontroll i snabb motorreglering och vertikal/gasreglering. Ingen automatisk backning; negativt framåtpådrag tillåts endast för bromsning av framåtfart. Ingen blind automatisk undanmanöver eller stigning runt hinder. Uppåtradar kan blockera stigning. Rutten bevaras vid radarhåll.

Begränsningar: separata smala strålar, ingen mättidsstämpel från Avionics, ingen säker detektering av oladdade chunks, ingen akterradar. Skyddet kan inte garantera fri svept volym eller bromsning med verklig massa; ingen fullständig autonom hinderundvikning. Bromsparametrarna måste mätas i spelet. Fast krysshöjd 226 är oförändrad; adaptiv lyftbegränsning är inte del av denna PR. Kör preflight och säkrade lågfarstester före fri flygning. Bevara blackbox.
