# Historical: remaining experiments and low-altitude repeats

This was the previous in-game schedule, not the current Bridge test program. See [the current measurement campaign](../architecture/test-flight.md).

Baseline evidence: [0bfd307](2026-12-09-0bfd307.md) and [163df9c](2026-12-09-163df9c.md). Per operator request, repeat trials 9–15: their start lower radar clearance was below 45 blocks (2.84–37.46 blocks), and their results may be influenced by proximity to water or terrain. Earlier results are preserved, not deleted or reattributed. Trials 1–8 and 16–17 remain completed; trial 18 was interrupted. New campaign climbs to Y185 and starts with trial 9.

| Order | Trial | Status |
|---:|---|---|
| 1 | 9 ROLL_PORT | repeat; previous start Y127.13 |
| 2 | 10 ROLL_STARBOARD | repeat; previous start Y94.88 |
| 3 | 11 BANKED_PORT | repeat; previous start Y82.16 |
| 4 | 12 BANKED_STARBOARD | repeat; previous start Y84.78 |
| 5 | 13 FORWARD_BANK_PORT | repeat; previous start Y83.92 |
| 6 | 14 FORWARD_BANK_STARBOARD | repeat; previous start Y79.53 |
| 7 | 15 FULL_LIFT | repeat; previous start Y81.97 |
| 8 | 19 OVERDRIVE_BANK_PORT | pending |
| 9 | 20 OVERDRIVE_BANK_STARBOARD | pending |
| 10 | 21 OVERDRIVE_PITCH_UP | pending |
| 11 | 22 OVERDRIVE_PITCH_DOWN | pending |
| 12 | 18 GAS_DRAIN | retry, hardware minimum 5 per burner |
| 13 | 23 TOTAL_LOSS | pending |

Best-effort recovery toward Y185 for up to 180 seconds after altitude loss, rather than 90. No hard altitude gate: if recovery fails, the experiment still proceeds, and actual start height and clearance must be evaluated when classifying its results. Do not treat another low-altitude run as evidence of free-air behavior. Record actual commit hash and initial conditions for all trials. Existing checkpoints preserve the earlier campaign selection. Normal passenger limits unchanged.

## Exportera provresultat

Core sparar nya delresultat som separata JSON-filer i `/data/test_results/`.
Journalen skrivs av Recorder-arbetaren, inte i regleringsloopen. Den innehåller
provvariant, flyg-ID, Core-session och inspelningssession om sådan finns,
programcommit och uppmätta start-/slutvärden. Avbrutna prov och prov nära mark
eller vatten får inte räknas som godkända friluftsprov. Gör den bedömningen
mot mätvärdena och hela inspelningen. Gamla resultat från en återläst checkpoint
får ingen ny commit-etikett.

Kopiera katalogen till analysdatorn och kör
`python3 tools/flight_analysis/export_test_journal.py test_results > results.jsonl`.
Journalen ersätter varken checkpoint eller Recorder och ger ingen
flygbehörighet. När ett prov avslutas får det sitt ID, commit och
sessionsuppgifter innan flygcheckpointen sparas. Om strömmen går efter
checkpointen men innan journalen skrivs kompletterar nästa start den saknade
raden med de ursprungliga uppgifterna. Gamla checkpoints utan proveniens
importeras inte som nya mätningar. Resultat som inte hunnit sparas någonstans
före ett avbrott kan inte återskapas.

När operatören begär `Testflygning` används kampanjen ovan i den fasta
ordningen. Journalen kan bara stryka ett redan dokumenterat prov med samma
testversion och fullständiga programcommit. Avbrutna, otillräckligt
observerade, vattennära eller mättade starter stryks inte. Detta är inte ett
godkännande av ett fysiskt resultat. En full journal (256 delresultat) måste
arkiveras innan nya resultat kan skrivas; följ felstatusen i Core-status.
Redan bekräftade filer skrivs inte över.
