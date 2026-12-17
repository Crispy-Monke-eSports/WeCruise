# LZ 01 — aktuell geometri och fysisk modell

Den gällande källan är [världssavens inventering 2026-12-10](docs/hardware/lz01-domination/README.md). Alla monteringspunkter anges som lokala XYZ-offset från down_0 (20481039,101,20485128), för +Z. Radarer, lager och statisk grid kommer från den aktiva Sable-posten; de tolv roterande konstruktionerna har extraherats separat.

## Runtime

- `core/domination_hull_profile.lua`: statisk nedre/övre kolumnprofil genererad från 32 715 block och 3 502 kolumner. `domination_static_hull.lua` använder samma profil; inga separata motstridiga patches.
- `core/domination_rotor_profile.lua`: fullblockssvep för åtta lyftrotorer, två huvudrotorer och två sidrotorer. Radier 8,631338 / 5,700877 / 2,549510 block. Aktiva signerade axiala intervall per lager. Rotationssvep blir inte statisk kollisionsbevisning.
- `core/domination_geometry.lua`: förenar statiskt skrov och svepta rotorer, använder live rotationPoint/quaternion, projicerar radarpunkter. Lokal terräng bedöms med exakt statisk kolumn, enblocks osäkerhetsområde, rotorsvep och lutningsmarginal.
- `core/domination_environment.lua` och `domination_estimator.lua`: separat ursprunglig tid för återanvända nedåtriktade observationer. Frigång beror på aktuell pose, sensorålder och rörelse.
- `core/domination_arrival.lua` och `domination_collision.lua`: verifierad ankomst-/rörelsegeometri; skrovfrigång, central hover och konservativ global box är olika mått. Vändning och translation behöver aktuell frigång i berörda riktningar.

19 radarstrålar: ned 6, för 4, babord 3, styrbord 3, upp 2, akter 1. Strålar kan missa hinder mellan dem; ingen garanterad kollisionsfri passage. Massan, trögheten, rotationspunkten och trycket läses live. Ingen statisk modell eller sparad pose ger flygauktoritet. Den uppdaterade geometrin får inte användas som motiv för att höja otestade broms- eller lyftkoefficienter.

## Uppdatering

Ballongstorlek anpassas automatiskt: kärnan läser varje kammares kapacitet live och fördelar gas, trim och full fyllning efter den. Ändras bara storleken behöver ingenting uppdateras. Flyttas en ballong långt, byts brännare eller ändras zonindelningen gäller fortfarande stegen nedan, inklusive `balloonCentroids` och `burnerZones`.

Efter ändrad konstruktion: ersätt inventering, block- och rotorprofiler och berörda konfigurationsmappningar; kör dataverifieringen och regressionstesterna, sedan säkra prov i spelet. Se [CALIBRATION.md](CALIBRATION.md). Inga äldre fysiska profiler är gällande parallellt.
