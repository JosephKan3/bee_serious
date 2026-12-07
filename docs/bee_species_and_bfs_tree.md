# Bee species and the BFS climb tree

Generated from `legacy/bee_mutations.dat` (the GTNH 2.8.4 mutation list the robots load: 538 mutations, 430 species). Regenerate with `lua tools/bfs_tree.lua > docs/bee_species_and_bfs_tree.md`.

## How the BFS climb picks (`PBC.bfsFrontier`, `RW.bfsClimbTarget`)

- A species can **parent** once it has 1 pure princess and 2 or more pure drones.
- The frontier is every species not yet held that has a recipe whose princess and drone species can both parent: one layer out from what is banked.
- Recipe per species: no special condition first, then the highest chance. Recipes with conditions pass only if `gateSpecialConditions` clears them for the pen (biome, foundation block), else the species is deferred.
- Order among frontier species: most carriers already in stock first (keeps the current target stable), then the recipe score, then the name.

The tree below replays that rule layer by layer, as if each layer were fully banked before the next. Mutation direction matters: the first parent is the **princess**, the second the **drone**.

## The tree from Forest + Meadows + Rocky (what both robots start with)

Reaches 69 species in 12 layers. ✅ = Billy holds a traitmax bank (21 in his last saved census plus Resilient). 🔒 = needs a special condition (Billy defers these unless the pen satisfies it).

| Layer | Species | Princess × Drone | Chance | Condition |
|---|---|---|---|---|
| 0 | ✅ Forest, ✅ Meadows, ✅ Rocky | base | | |
| 1 | ✅ Common | Forest × Meadows | 15% |  |
| 1 | Leporine | Meadows × Forest | 10% | 🔒 Occurs between March 29 and April 15. |
| 2 | ✅ Cultivated | Common × Forest | 12% |  |
| 3 | ✅ Diligent | Common × Cultivated | 10% |  |
| 3 | ✅ Noble | Common × Cultivated | 10% |  |
| 4 | ✅ Ancient | Noble × Diligent | 10% |  |
| 4 | ✅ Blue | Forest × Diligent | 10% |  |
| 4 | ✅ Growing | Forest × Diligent | 10% |  |
| 4 | ✅ Majestic | Noble × Cultivated | 8% |  |
| 4 | ✅ Red | Common × Diligent | 10% |  |
| 4 | Rural | Meadows × Diligent | 12% | 🔒 Occurs within a plains biome. |
| 4 | ✅ Tolerant | Diligent × Rocky | 12% |  |
| 4 | ✅ Unweary | Diligent × Cultivated | 8% |  |
| 5 | Farmerly | Rural × Unweary | 10% | 🔒 Occurs within a plains biome. |
| 5 | ✅ Imperial | Noble × Majestic | 8% |  |
| 5 | ✅ Industrious | Diligent × Unweary | 8% |  |
| 5 | ✅ Purple | Red × Blue | 10% |  |
| 5 | ✅ Robust | Unweary × Tolerant | 10% |  |
| 5 | ✅ Thriving | Unweary × Growing | 10% |  |
| 6 | Agrarian | Farmerly × Industrious | 6% | 🔒 Occurs within a plains biome. |
| 6 | Aluminum | Industrious × Cultivated | 10% | 🔒 Requires Block of Aluminum as a foundation. |
| 6 | ✅ Blooming | Industrious × Thriving | 8% |  |
| 6 | Clay | Industrious × Diligent | 10% | 🔒 Requires Clay as a foundation. |
| 6 | Cuprum | Industrious × Meadows | 12% | 🔒 Requires Copper Block as a foundation. |
| 6 | Farmed | Farmerly × Meadows | 10% |  |
| 6 | Fermented | Farmerly × Meadows | 10% |  |
| 6 | Ferrous | Common × Industrious | 12% | 🔒 Requires Block of Iron as a foundation. |
| 6 | ✅ Machinist | Industrious × Imperial | 1% | 🔒 Needs a running GT Machine below to breed |
| 6 | ✅ Resilient | Industrious × Robust | 6% |  |
| 6 | Stannum | Industrious × Forest | 12% | 🔒 Requires Tin Block as a foundation. |
| 7 | Apatine | Rural × Cuprum | 12% | 🔒 Requires Block of Apatite as a foundation. |
| 7 | Copper | Majestic × Clay | 13% | 🔒 Requires Copper Block as a foundation. |
| 7 | Lapis | Imperial × Resilient | 5% |  |
| 7 | Leaden | Meadows × Resilient | 5% |  |
| 7 | Lustered | Forest × Resilient | 5% |  |
| 7 | Peat | Rural × Clay | 10% |  |
| 7 | Plumbum | Stannum × Common | 10% | 🔒 Requires Lead Block as a foundation. |
| 7 | Rusty | Meadows × Resilient | 5% |  |
| 7 | Tin | Clay × Diligent | 13% | 🔒 Requires Tin Block as a foundation. |
| 8 | Auric | Imperial × Plumbum | 8% | 🔒 Requires Block of Gold as a foundation. |
| 8 | Coal | Industrious × Peat | 9% | 🔒 Requires Block of Coal as a foundation. |
| 8 | Diamond | Cultivated × Lapis | 5% |  |
| 8 | Emerald | Forest × Lapis | 5% |  |
| 8 | Glittering | Majestic × Lustered | 2% |  |
| 8 | Iron | Tin × Copper | 13% | 🔒 Requires Block of Iron as a foundation. |
| 8 | Shining | Majestic × Leaden | 2% |  |
| 9 | Ash | Coal × Clay | 10% | 🔒 Requires Hellish temperature. |
| 9 | Lead | Coal × Copper | 13% | 🔒 Requires Lead Block as a foundation. |
| 9 | Nickel | Iron × Copper | 13% | 🔒 Requires Block of Nickel as a foundation. |
| 9 | Steel | Iron × Coal | 10% | 🔒 Requires Block of Steel as a foundation. |
| 9 | Unstable | Diamond × Iron | 3% | 🔒 Requires Unstable Ingot Block as a foundation. |
| 9 | Valuable | Glittering × Shining | 2% |  |
| 9 | Zinc | Iron × Tin | 13% | 🔒 Requires Block of Zinc as a foundation. |
| 10 | Aluminium | Nickel × Zinc | 9% | 🔒 Requires Block of Aluminum as a foundation. |
| 10 | Apatite | Ash × Coal | 10% | 🔒 Requires Block of Apatite as a foundation. |
| 10 | Caelestis | Diamond × Unstable | 10% |  |
| 10 | Gold | Lead × Copper | 13% | 🔒 Requires Block of Gold as a foundation. Requires Hot temperature. |
| 10 | Nuclear | Unstable × Leaden | 5% |  |
| 10 | Silver | Lead × Tin | 10% | 🔒 Requires Block of Silver as a foundation. |
| 10 | Sulfur | Ash × Peat | 15% |  |
| 11 | Arsenic | Zinc × Silver | 10% | 🔒 Requires Block of Arsenic as a foundation. |
| 11 | Astral Silver | Silver × Iron | 3% | 🔒 Requires Block of Astral Silver as a foundation. |
| 11 | Cryolite | Lead × Silver | 9% | 🔒 Requires Block of Cryolite as a foundation. |
| 11 | Fertilizer | Ash × Apatite | 8% |  |
| 11 | Force | Steel × Gold | 10% | 🔒 Requires Arid humidity. Occurs within a hot biome. |
| 11 | Phosphorus | Apatite × Ash | 12% | 🔒 Requires Hot temperature. Requires Block of Tricalcium Phosphate as a foundation. |
| 11 | Salt | Clay × Aluminium | 5% | 🔒 Requires Block of Salt as a foundation. |
| 12 | Lithium | Salt × Aluminium | 5% | 🔒 Requires Lithium Frame Box as a foundation. |
| 12 | Tea | Fertilizer × Ash | 10% |  |

Machinist is banked even though its recipe is conditional: the user accepted the GT-machine condition (`mc/accept`).

### Unconditioned core (what the climb can do with no special setup)

```mermaid
flowchart LR
  n6["✅ Ancient"]
  n41["Apatite"]
  n39["Ash"]
  n19["✅ Blooming"]
  n7["✅ Blue"]
  n37["Caelestis"]
  n28["Clay"]
  n2["✅ Common"]
  n3["✅ Cultivated"]
  n31["Diamond"]
  n4["✅ Diligent"]
  n32["Emerald"]
  n21["Farmed"]
  n20["Farmerly"]
  n22["Fermented"]
  n42["Fertilizer"]
  n0["✅ Forest"]
  n33["Glittering"]
  n8["✅ Growing"]
  n14["✅ Imperial"]
  n15["✅ Industrious"]
  n24["Lapis"]
  n25["Leaden"]
  n26["Lustered"]
  n9["✅ Majestic"]
  n1["✅ Meadows"]
  n5["✅ Noble"]
  n38["Nuclear"]
  n29["Peat"]
  n16["✅ Purple"]
  n10["✅ Red"]
  n23["✅ Resilient"]
  n17["✅ Robust"]
  n11["✅ Rocky"]
  n27["Rural"]
  n30["Rusty"]
  n34["Shining"]
  n40["Sulfur"]
  n43["Tea"]
  n18["✅ Thriving"]
  n12["✅ Tolerant"]
  n36["Unstable"]
  n13["✅ Unweary"]
  n35["Valuable"]
  n0 -->|P| n2
  n1 -.->|D| n2
  n2 -->|P| n3
  n0 -.->|D| n3
  n2 -->|P| n4
  n3 -.->|D| n4
  n2 -->|P| n5
  n3 -.->|D| n5
  n5 -->|P| n6
  n4 -.->|D| n6
  n0 -->|P| n7
  n4 -.->|D| n7
  n0 -->|P| n8
  n4 -.->|D| n8
  n5 -->|P| n9
  n3 -.->|D| n9
  n2 -->|P| n10
  n4 -.->|D| n10
  n4 -->|P| n12
  n11 -.->|D| n12
  n4 -->|P| n13
  n3 -.->|D| n13
  n5 -->|P| n14
  n9 -.->|D| n14
  n4 -->|P| n15
  n13 -.->|D| n15
  n10 -->|P| n16
  n7 -.->|D| n16
  n13 -->|P| n17
  n12 -.->|D| n17
  n13 -->|P| n18
  n8 -.->|D| n18
  n15 -->|P| n19
  n18 -.->|D| n19
  n20 -->|P| n21
  n1 -.->|D| n21
  n20 -->|P| n22
  n1 -.->|D| n22
  n15 -->|P| n23
  n17 -.->|D| n23
  n14 -->|P| n24
  n23 -.->|D| n24
  n1 -->|P| n25
  n23 -.->|D| n25
  n0 -->|P| n26
  n23 -.->|D| n26
  n27 -->|P| n29
  n28 -.->|D| n29
  n1 -->|P| n30
  n23 -.->|D| n30
  n3 -->|P| n31
  n24 -.->|D| n31
  n0 -->|P| n32
  n24 -.->|D| n32
  n9 -->|P| n33
  n26 -.->|D| n33
  n9 -->|P| n34
  n25 -.->|D| n34
  n33 -->|P| n35
  n34 -.->|D| n35
  n31 -->|P| n37
  n36 -.->|D| n37
  n36 -->|P| n38
  n25 -.->|D| n38
  n39 -->|P| n40
  n29 -.->|D| n40
  n39 -->|P| n42
  n41 -.->|D| n42
  n42 -->|P| n43
  n39 -.->|D| n43
```

Solid arrow = princess species, dotted = drone species.

## Base species (18: no mutation makes them)

Layer 0 of every climb: these come from hives (or the starting chest), never from a mutation.

| Bee | Mod | Climate (temp / humidity) | Species uid |
|---|---|---|---|
| Attuned | MagicBees | Normal / Normal | `magicbees.speciesAttuned` |
| Botanic | MagicBees | Normal / Normal | `magicbees.speciesBotBotanic` |
| Embittered | ExtraBees | Hellish / Arid | `extrabees.species.basalt` |
| Ender | Forestry | Cold / Normal | `forestry.speciesEnded` |
| Forest | Forestry | Normal / Normal | `forestry.speciesForest` |
| Infernal | MagicBees | Hellish / Arid | `magicbees.speciesInfernal` |
| Marshy | Forestry | Normal / Damp | `forestry.speciesMarshy` |
| Meadows | Forestry | Normal / Normal | `forestry.speciesMeadows` |
| Modest | Forestry | Hot / Arid | `forestry.speciesModest` |
| Monastic | Forestry | Normal / Normal | `forestry.speciesMonastic` |
| Oblivion | MagicBees | Cold / Normal | `magicbees.speciesOblivion` |
| Rocky | ExtraBees | Normal / Normal | `extrabees.species.rock` |
| Sorcerous | MagicBees | Hot / Arid | `magicbees.speciesSorcerous` |
| Steadfast | Forestry | Normal / Normal | `forestry.speciesSteadfast` |
| Tropical | Forestry | Warm / Damp | `forestry.speciesTropical` |
| Unusual | MagicBees | Normal / Normal | `magicbees.speciesUnusual` |
| Valiant | Forestry | Normal / Normal | `forestry.speciesValiant` |
| Wintry | Forestry | Icy / Normal | `forestry.speciesWintry` |

## Reachable only with other base species (358)

With all 18 base species banked, the BFS would reach 412 bred species in 29 layers. These are the ones that Forest + Meadows + Rocky can't reach, by the layer they'd appear at:

- **Layer 1:** Bleached, Ebony, Heroic, Maroon, Merry, Natural, Saffron, Sepia, Tipsy
- **Layer 2:** Amber, Lavender, Lime, Slate
- **Layer 3:** Ashen, Derpious, Eldritch, Excited, Sinister
- **Layer 4:** Brown, Charmed, Energetic, Esoteric, Fiendish, Frigid, Frugal, Hateful, Malicious, Miry, Mutable, Mystical, Rooted, Shadowed, Skulking, Sweetened, Tricky, White, Yellow
- **Layer 5:** Arid, Austere, Beefy, Black, Boggy, Crumbling, Darkened, Demonic, Ecstatic, Enchanted, Furious, Green, Infectious, Invisible, Light Blue, Mysterious, Orange, Pink, Porcine, Poultry, Ripening, Spidery, Spiteful, Sugary, Transmuting
- **Layer 6:** Abyssal, Arcane, Ardite, Argentum, Barren, Big Bad, Caffeinated, Catty, Celebratory, Cobalt, Cyan, Exotic, Fruity, Fungal, Glowering, Gray, Icy, Magenta, Naga, Redstone, Secluded, Sheepish, Space, Supernatural, Vindictive, Virulent, Volcanic, Withering
- **Layer 7:** Abnormal, Chad, Corroded, Decomposing, Desolate, Edenic, Energy, Esmeraldi, Ethereal, Fluix, Galvanized, Glacial, Gnawing, Hermitic, Lich, Light Gray, Manyullyn, Moon, Neighsayer, Primeval, Pupil, Ruby, Scummy, Slimeball, Tarnished, Vengeful
- **Layer 8:** Avenging, Aware, Brainy, Certus, Chaotic, Coolant, Creepy, Decaying, Earthen, Firestone, Firey, Fossilised, Hazardous, Lapotron, Nameless, Netherite, Oily, Ordered, Prehistoric, Pyrotheum, Red Alloy, Red Garnet, Resinous, Scholarly, Skeletal, Spatial, Spectral, Sticky Resin, Timely, Vis, Watery, Windy
- **Layer 9:** Abandoned, Aer, Air, Aqua, Batty, Blossom, Cryotheum, Diamandi, Distilled, Essentia, Explosive, Ignis, Lordly, Mars, Meteoric Iron, Oil, Olivine, Phantasmal, Pulsating Iron, Quantum, Ravening, Redstone Alloy, Rejuvenating, Relic, Sapphire, Savant, Skystone, Solum, Somnolent, Spirit, Walrus, Yellow Garnet
- **Layer 10:** Bedrockium, Ceres, Conductive Iron, Deimos, Doctoral, Draconic, Dreaming, Elastic, Electrical Steel, Empowering, Energetic Alloy, Fire, Floral, Forlorn, Ghastly, Hydra, Jaded, Phobos, Pure, Refined, Sandwich, Silicon, Soul, Stardust, Tarry, Thaumium Dust
- **Layer 11:** Dark Steel, Electrotine, Endium, Flux, Glowstone, Mica, Nexus, Quicksilver, Smouldering, Thaumic Shards, Thauminite, Titanium, Ur Ghast, Vibrant Alloy, Water, Wispy, Wither, Yellorium
- **Layer 12:** Bovine, Chrome, Cyanite, Damp, Desh, Drake, Earth, Manganese, Ocean, Prussian, River, Salis Mundus, Sunnarium, Tainted, Viscous, Void
- **Layer 13:** Absolute, Azure, Blutonium, Corrosive, Glutinous, Indigo, Jupiter, Order, Platinum, Prismatic, Shadow Metal, Snow Queen, Sodden, Stained, Stainless Steel, Tungsten, Turquoise
- **Layer 14:** Callisto, Caustic, Chaos, End Dust, Enderium, Europa, Fuchsia, Ganymed, Io, Iridium, Mercury, Osmium, Sticky, Uranium
- **Layer 15:** Acidic, Arcane Shard, Callisto Ice, Ectoplasma, Enderman Head, Helium, Indium, Ledox, Mithril, Nether Shard, Plutonium, Thorium
- **Layer 16:** Argon, Dragon Essence, Ender Shard, Fire Essence, Lutetium, Mytryl, Naquadah, Naquadria, Saturn, Silverfish, Venus
- **Layer 17:** Americium, D-O-B, Enceladus, Neon, Oxygen, Quantium, Rune, Titan
- **Layer 18:** Hydrogen, Krypton, Mysterious Crystal, Neutronium, Trinium
- **Layer 19:** Dragonblood, Nitrogen, Uranus, Xenon
- **Layer 20:** Fluorine, Miranda, Oberon
- **Layer 21:** Oriharukon, Rare Earth
- **Layer 22:** Neodymium, Neptune
- **Layer 23:** Europium, Pluto, Proteus, Triton
- **Layer 24:** Black Plutonium, Haume, MakeMake
- **Layer 25:** Barnarda, Centauri, Infused Gold, TCeti, Vega
- **Layer 26:** BarnardaC, BarnardaE, BarnardaF, TCetiE, VegaB
- **Layer 27:** Cosmic Neutronium, Seaweed
- **Layer 28:** Infinity Catalyst
- **Layer 29:** Infinity, Jaegermeister, Kevlar, Unknown Liquid, aCentauri

## Never reachable from the mutation list (0)

(none)

## All 430 species, A to Z

- **A:** Abandoned, Abnormal, Absolute, Abyssal, Acidic, Aer, Agrarian, Air, Aluminium, Aluminum, Amber, Americium, Ancient, Apatine, Apatite, Aqua, Arcane, Arcane Shard, Ardite, Argentum, Argon, Arid, Arsenic, Ash, Ashen, Astral Silver, Attuned, Auric, Austere, Avenging, Aware, Azure
- **B:** Barnarda, BarnardaC, BarnardaE, BarnardaF, Barren, Batty, Bedrockium, Beefy, Big Bad, Black, Black Plutonium, Bleached, Blooming, Blossom, Blue, Blutonium, Boggy, Botanic, Bovine, Brainy, Brown
- **C:** Caelestis, Caffeinated, Callisto, Callisto Ice, Catty, Caustic, Celebratory, Centauri, Ceres, Certus, Chad, Chaos, Chaotic, Charmed, Chrome, Clay, Coal, Cobalt, Common, Conductive Iron, Coolant, Copper, Corroded, Corrosive, Cosmic Neutronium, Creepy, Crumbling, Cryolite, Cryotheum, Cultivated, Cuprum, Cyan, Cyanite
- **D:** D-O-B, Damp, Dark Steel, Darkened, Decaying, Decomposing, Deimos, Demonic, Derpious, Desh, Desolate, Diamandi, Diamond, Diligent, Distilled, Doctoral, Draconic, Dragon Essence, Dragonblood, Drake, Dreaming
- **E:** Earth, Earthen, Ebony, Ecstatic, Ectoplasma, Edenic, Elastic, Eldritch, Electrical Steel, Electrotine, Embittered, Emerald, Empowering, Enceladus, Enchanted, End Dust, Ender, Ender Shard, Enderium, Enderman Head, Endium, Energetic, Energetic Alloy, Energy, Esmeraldi, Esoteric, Essentia, Ethereal, Europa, Europium, Excited, Exotic, Explosive
- **F:** Farmed, Farmerly, Fermented, Ferrous, Fertilizer, Fiendish, Fire, Fire Essence, Firestone, Firey, Floral, Fluix, Fluorine, Flux, Force, Forest, Forlorn, Fossilised, Frigid, Frugal, Fruity, Fuchsia, Fungal, Furious
- **G:** Galvanized, Ganymed, Ghastly, Glacial, Glittering, Glowering, Glowstone, Glutinous, Gnawing, Gold, Gray, Green, Growing
- **H:** Hateful, Haume, Hazardous, Helium, Hermitic, Heroic, Hydra, Hydrogen
- **I:** Icy, Ignis, Imperial, Indigo, Indium, Industrious, Infectious, Infernal, Infinity, Infinity Catalyst, Infused Gold, Invisible, Io, Iridium, Iron
- **J:** Jaded, Jaegermeister, Jupiter
- **K:** Kevlar, Krypton
- **L:** Lapis, Lapotron, Lavender, Lead, Leaden, Ledox, Leporine, Lich, Light Blue, Light Gray, Lime, Lithium, Lordly, Lustered, Lutetium
- **M:** Machinist, Magenta, Majestic, MakeMake, Malicious, Manganese, Manyullyn, Maroon, Mars, Marshy, Meadows, Mercury, Merry, Meteoric Iron, Mica, Miranda, Miry, Mithril, Modest, Monastic, Moon, Mutable, Mysterious, Mysterious Crystal, Mystical, Mytryl
- **N:** Naga, Nameless, Naquadah, Naquadria, Natural, Neighsayer, Neodymium, Neon, Neptune, Nether Shard, Netherite, Neutronium, Nexus, Nickel, Nitrogen, Noble, Nuclear
- **O:** Oberon, Oblivion, Ocean, Oil, Oily, Olivine, Orange, Order, Ordered, Oriharukon, Osmium, Oxygen
- **P:** Peat, Phantasmal, Phobos, Phosphorus, Pink, Platinum, Plumbum, Pluto, Plutonium, Porcine, Poultry, Prehistoric, Primeval, Prismatic, Proteus, Prussian, Pulsating Iron, Pupil, Pure, Purple, Pyrotheum
- **Q:** Quantium, Quantum, Quicksilver
- **R:** Rare Earth, Ravening, Red, Red Alloy, Red Garnet, Redstone, Redstone Alloy, Refined, Rejuvenating, Relic, Resilient, Resinous, Ripening, River, Robust, Rocky, Rooted, Ruby, Rune, Rural, Rusty
- **S:** Saffron, Salis Mundus, Salt, Sandwich, Sapphire, Saturn, Savant, Scholarly, Scummy, Seaweed, Secluded, Sepia, Shadow Metal, Shadowed, Sheepish, Shining, Silicon, Silver, Silverfish, Sinister, Skeletal, Skulking, Skystone, Slate, Slimeball, Smouldering, Snow Queen, Sodden, Solum, Somnolent, Sorcerous, Soul, Space, Spatial, Spectral, Spidery, Spirit, Spiteful, Stained, Stainless Steel, Stannum, Stardust, Steadfast, Steel, Sticky, Sticky Resin, Sugary, Sulfur, Sunnarium, Supernatural, Sweetened
- **T:** TCeti, TCetiE, Tainted, Tarnished, Tarry, Tea, Thaumic Shards, Thauminite, Thaumium Dust, Thorium, Thriving, Timely, Tin, Tipsy, Titan, Titanium, Tolerant, Transmuting, Tricky, Trinium, Triton, Tropical, Tungsten, Turquoise
- **U:** Unknown Liquid, Unstable, Unusual, Unweary, Ur Ghast, Uranium, Uranus
- **V:** Valiant, Valuable, Vega, VegaB, Vengeful, Venus, Vibrant Alloy, Vindictive, Virulent, Vis, Viscous, Void, Volcanic
- **W:** Walrus, Water, Watery, White, Windy, Wintry, Wispy, Wither, Withering
- **X:** Xenon
- **Y:** Yellorium, Yellow, Yellow Garnet
- **Z:** Zinc
- **A:** aCentauri
