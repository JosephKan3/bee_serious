# GTNH bee tier list

Every bee species (441), ranked. Each bee gets two separate grades, S-F:

- **Product**: how valuable its own output is (from [bee_yields.md](bee_yields.md): centrifuge plus the
  other-machine routes), judged against GTNH progression. Hand-graded; the table is in
  `tools/bee_tierlist.py` (`g(...)` lines) so it's easy to argue with and re-run.
- **Parent**: how much it matters for breeding *other* valuable bees. Computed: every bee with a
  Product grade of B or better is planned from the 18 base species with the repo's breeding planner
  (cheapest tree; special conditions cost more than extra steps), and each bee in that tree earns
  points (1 / 3 / 8 for a B / A / S target). Trait donors (Machinist speed, Majestic fertility, ...) get
  a floor for their genes. Bees that share a name across two mods (Ruby, Lapis, Essentia, ...) are
  kept apart: each mutation is assigned to the mod whose source defines it (`tools/bee_graph.py`).

**Overall** = Product, or Parent one tier lower if that is higher (a bee you only breed *through* tops
out at A); one tier up when both are A or better. Base hive species are capped at C Parent: they sit in
most trees but you get them free. Parent thresholds on the raw points: S 150+, A 80+, B 30+, C 10+.
Within a tier, bees are
sorted by Overall, then Product, then Parent score. 📜 = has a quest in the GTNH Bee Breeding questline
(the quest guide only covers ~160 of these). "Leads to" lists the A/S-product bees whose standard
tree goes through it.

Caveats: Product is my judgment of GTNH value, not a measured number. Parent follows the planner's
cheapest tree; the quest guide sometimes recommends a different recipe. Speciality outputs need
the bee's climate.

**Alveary columns** (`tools/alveary.py`, numbers from the Forestry 4.10.17 jar). Both assume a Plains
pen (Normal/Normal) and bees with no tolerance genes. Per part: heater +0.3 temperature; fan -0.2;
water hygroregulator -0.1 temperature, +0.2 humidity; lava hygroregulator +0.1, -0.2 (Plains is 0.8 /
0.4). Hellish needs an ExtraBees Alveary Stimulator with a Nether circuit (Blazing tube) and no net
cooling.

- **Works in**: the bee's own climate and the cheapest build that gives it, so it works as a queen.
- **Breed**: the cheapest recipe (♀ = the princess, allele1; the drone is the other), the climate
  the mutation runs in and its build, then anything else it needs (foundation, biome, ...). The
  climate is the princess's own unless the mutation requires another; then it's the allowed climate
  closest to hers, and she needs that much tolerance to work there.

## S tier (22 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Platinum 📜 | GT | S | A | platinum nuggets + molten platinum; platline QFT skip; leads to Americium, Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium +9 more | Hot/Arid: 1 heater + 1 lava hygro | Diamond (GT) ♀ + Chrome 5%; alveary Hot/Normal: 1 heater; also foundation: Block of Platinum |
| Iridium 📜 | GT | S | B | iridium nuggets/molten + osmium; platline QFT skip; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Trinium +1 more | Hellish/Arid: 1 lava hygro + Nether stimulator | Tungsten ♀ + Platinum 5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Iridium |
| Lutetium 📜 | GT | S | B | lutetium for ZPM; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium | Normal/Normal: nothing | Thorium ♀ + Decaying 1%; alveary Cold/Normal: 3 fans; also foundation: Block of Lutetium |
| Americium 📜 | GT | S | B | americium without fusion; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium | Normal/Normal: nothing | Lutetium ♀ + Chrome 1.25%; alveary Normal/Normal: nothing; also foundation: Block of Americium |
| Naquadria 📜 | GT | S | B | naquadria ore line without the naquadria chain's ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium | Icy/Arid: 5 fans + 1 lava hygro | Plutonium ♀ + Iridium 0.8%; alveary Icy/Normal: 4 fans; also foundation: Block of Naquadria |
| Trinium | GT | S | C | 75% purified crushed trinium + quantium; leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Cold/Normal: 3 fans | Enceladus ♀ + Iridium 4%; alveary Icy/Normal: 4 fans; also foundation: Block of Trinium, dimension: Enceladus |
| Neutronium 📜 | GT | S | C | neutronium nuggets + molten neutronium; Advanced Mutatron; leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator | Naquadria ♀ + Americium 1%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Block of Neutronium |
| Cosmic Neutronium | GT | S | C | Plasma Forge: comb + copper -> molten cosmic neutronium; leads to Infinity, Infinity Catalyst | Icy/Damp: 3 fans + 3 water hygro | Neutronium ♀ + BarnardaF 0.7%; alveary Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator; also foundation: Cosmic Neutronium Block |
| Infinity Catalyst | GT | S | C | infinity catalyst dust; leads to Infinity | Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator | D-O-B ♀ + Cosmic Neutronium 0.3%; alveary Normal/Normal: nothing; also foundation: Infinity Block |
| Osmium 📜 | GT | S | D | osmium nuggets/molten + iridium; platline QFT skip; leads to Indium | Cold/Arid: 3 fans + 1 lava hygro | Tungsten ♀ + Platinum 5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Osmium |
| Salis Mundus 📜 | GT | S | D | salis mundus on tap; leads to Xenon | Normal/Normal: nothing | Thaumium Dust ♀ + Thaumic Shards 8%; alveary Normal/Normal: nothing; also biome: Magical Forest |
| Nether Shard 📜 | GT | S | D | Ichor: nether shards; leads to Ender Shard | Hot/Arid: 1 heater + 1 lava hygro | Chaos ♀ + Fire 15%; alveary Normal/Normal: nothing; also foundation: Block of Nether Star |
| Oil 📜 | GT | S | D | 4.5 oil berries + 75% oil drop per cycle: the classic GTNH oil/power bee | Normal/Damp: 3 water hygro | Coal ♀ + Sticky Resin 4%; alveary Normal/Normal: nothing |
| Ender Shard 📜 | GT | S | F | Ichor: ender shards | Normal/Normal: nothing | Nether Shard ♀ + End Dust 15%; alveary Icy/Arid: 5 fans + 1 lava hygro; princess (Hot/Arid) needs tolerance temperature down 4; also foundation: Block of Endereye |
| Essentia 📜 | MagicBees | S | F | liquid essentia via Apimancer's Drainer: any aspect on tap | Normal/Normal: nothing | Ordered ♀ + Chaotic 8%; alveary Normal/Normal: nothing; also foundation: Entropy Crystal Cluster |
| Europium | GT | S | F | europium (LuV+ plasma chem) | Hot/Normal: 1 heater | Neodymium ♀ + Hydrogen 1.25%; alveary Hot/Normal: 1 heater; also foundation: Block of Europium |
| Indium 📜 | GT | S | F | triples indium output (LuV/IV); several Indium lines | Hot/Normal: 1 heater | Lead ♀ + Osmium 1%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; also foundation: Block of Indium, dimension: Venus |
| Infinity | GT | S | F | Plasma Forge: comb -> molten infinity | Icy/Normal: 4 fans | Infinity Catalyst ♀ + Cosmic Neutronium 0.1%; alveary Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator; also foundation: Infinity Chest |
| Xenon | GT | S | F | xenon gas (void miners, boosts) | Icy/Normal: 4 fans | Krypton ♀ + Snow Queen 2%; alveary Icy/Normal: 4 fans |
| Titanium 📜 | GT | A | S | titanium ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more | Hot/Arid: 1 heater + 1 lava hygro | Redstone ♀ + Aluminium 5%; alveary Normal/Normal: nothing; also foundation: Block of Titanium |
| Chrome 📜 | GT | A | A | chrome ore + magnesium; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +13 more | Hot/Arid: 1 heater + 1 lava hygro | Titanium ♀ + Ruby (GT) 5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Chrome |
| Tungsten 📜 | GT | A | A | tungsten ore (pure tungsten, not tungstate); leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +4 more | Hot/Arid: 1 heater + 1 lava hygro | Heroic ♀ + Manganese 5%; alveary Normal/Normal: nothing; also foundation: Block of Tungsten |

## A tier (49 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Uranium 📜 | GT | A | B | uranium ore (+ climate modules with Iridium); leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +4 more | Cold/Normal: 3 fans | Avenging ♀ + Platinum 3%; alveary Normal/Normal: nothing; also foundation: Block of Uranium 238 |
| Thaumium Dust 📜 | GT | A | B | thaumium dust in bulk; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +1 more | Normal/Normal: nothing | Ignis ♀ + Edenic 10%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Thaumium, biome: Magical Forest |
| Thorium 📜 | GT | A | B | 75% purified crushed thorium per cycle; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium | Cold/Normal: 3 fans | Coal ♀ + Uranium 3%; alveary Normal/Normal: nothing; also foundation: Block of Thorium |
| Plutonium 📜 | GT | A | B | plutonium ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah | Icy/Normal: 4 fans | Uranium ♀ + Emerald (GT) 3%; alveary Cold/Normal: 3 fans; also foundation: Block of Plutonium 239 |
| Thaumic Shards 📜 | GT | A | B | thaumium dust + every shard propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon | Normal/Normal: nothing | Thaumium Dust ♀ + Aqua 10%; alveary Normal/Normal: nothing; also biome: Magical Forest |
| Air | GT | A | B | 30% infused air shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Fire, Order +1 more | Normal/Damp: 3 water hygro | Supernatural ♀ + Windy 15%; alveary Hot/Normal: 1 heater; princess (Normal/Normal) needs tolerance temperature up 2; also foundation: Air Crystal Cluster |
| Fire | GT | A | C | 30% infused fire shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Order, Water | Normal/Arid: 1 fan + 1 lava hygro | Supernatural ♀ + Air 15%; alveary Hellish/Normal: Nether stimulator; princess (Normal/Normal) needs tolerance temperature up 3; also foundation: Fire Crystal Cluster |
| Water | GT | A | C | 30% infused water shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Order | Normal/Normal: nothing | Fire ♀ + Air 15%; alveary Icy/Arid: 5 fans + 1 lava hygro; princess (Normal/Arid) needs tolerance temperature down 2; also foundation: Water Crystal Cluster |
| Earth | GT | A | C | 30% infused earth shard; leads to Ender Shard, Nether Shard, Chaos, Order | Normal/Normal: nothing | Water ♀ + Fire 15%; alveary Warm/Normal: 1 heater + 1 fan; princess (Normal/Normal) needs tolerance temperature up 1; also foundation: Earth Crystal Cluster |
| Naquadah 📜 | GT | A | C | naquadah ore (and the Mutatron recipe); leads to Infinity, Infinity Catalyst | Icy/Arid: 5 fans + 1 lava hygro | Plutonium ♀ + Iridium 3%; alveary Icy/Normal: 4 fans; also foundation: Block of Naquadah |
| Order | GT | A | C | 30% infused order shard; leads to Ender Shard, Nether Shard, Chaos | Normal/Normal: nothing | Earth ♀ + Fire 15%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2; also foundation: Order Crystal Cluster |
| Chaos | GT | A | C | 30% infused entropy shard; leads to Ender Shard, Nether Shard | Normal/Normal: nothing | Order ♀ + Fire 15%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2; also foundation: Entropy Crystal Cluster |
| Wither 📜 | GT | A | D | nether star dust + wither skull chips; leads to Drake | Normal/Normal: nothing | Withering ♀ + Draconic 1%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Nether Star, biome: END Biome |
| Salt | GT | A | D | 2.1x salt + rock salt + saltpeter + borax | Warm/Arid: 1 lava hygro | Clay ♀ + Aluminium 5%; alveary Normal/Damp: 3 water hygro; also foundation: Block of Salt |
| Drake | GT | A | F | draconium + awakened draconium ore | Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator | Essentia (GT) ♀ + Thauminite 5%; alveary Normal/Normal: nothing; also foundation: Awakened Draconium Coil Block |
| Lapotron 📜 | GT | A | F | lapotron dust + lapis + energium | Icy/Damp: 3 fans + 3 water hygro | Lapis (GT) ♀ + Energy 6%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2; also foundation: Lapis Lazuli Block, dimension: Moon |
| Pyrotheum 📜 | GT | A | F | pyrotheum (Volcanus) + energium | Hellish/Arid: 1 lava hygro + Nether stimulator | Redstone ♀ + Energy 4%; alveary Hellish/Normal: Nether stimulator; princess (Normal/Normal) needs tolerance temperature up 3 |
| Refined 📜 | ExtraBees | A | F | the best oil-propolis bee in an alveary; some diesel | Normal/Normal: nothing | Distilled ♀ + Oily 8%; alveary Normal/Normal: nothing |
| Sunnarium 📜 | GT | A | F | sunnarium dust + glowstone | Normal/Normal: nothing | Glowstone ♀ + Gold 5%; alveary Normal/Normal: nothing; also foundation: Superconducting Coil Block |
| Industrious 📜 | Forestry | B | S | pollen clusters + fast pollination; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more | Normal/Normal: nothing | Diligent ♀ + Unweary 8%; alveary Normal/Normal: nothing |
| Imperial 📜 | Forestry | B | S | royal jelly: alvearies; trait: regeneration effect, royal jelly; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Normal/Normal: nothing | Noble ♀ + Majestic 8%; alveary Normal/Normal: nothing |
| Redstone 📜 | GT | B | S | redstone ore + rare earth; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +18 more | Normal/Normal: nothing | Industrious ♀ + Demonic 10%; alveary Normal/Normal: nothing; also foundation: Block of Redstone |
| Zinc 📜 | GT | B | S | zinc ore + gallium; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Normal/Normal: nothing | Iron ♀ + Tin 13%; alveary Normal/Normal: nothing; also foundation: Block of Zinc |
| Aluminium 📜 | GT | B | S | aluminium ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Hot/Arid: 1 heater + 1 lava hygro | Nickel ♀ + Zinc 9%; alveary Normal/Normal: nothing; also foundation: Block of Aluminum |
| Diamond 📜 | GT | B | S | diamond ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more | Hot/Normal: 1 heater | Certus (GT) ♀ + Coal 3%; alveary Normal/Normal: nothing; also foundation: Block of Diamond |
| Ruby 📜 | GT | B | S | ruby ore (early chrome); leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more | Hot/Damp: 2 heaters + 3 water hygro | Redstone ♀ + Diamond (GT) 5%; alveary Normal/Normal: nothing; also foundation: Block of Ruby |
| Demonic 📜 | Forestry | C | S | glowstone + phosphor; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more | Hellish/Arid: 1 lava hygro + Nether stimulator | Sinister ♀ + Fiendish 25%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Austere 📜 | Forestry | C | S | 45% gunpowder; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more | Hot/Arid: 1 heater + 1 lava hygro | Modest ♀ + Frugal 8%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Copper 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +18 more | Normal/Normal: nothing | Majestic ♀ + Clay 13%; alveary Normal/Normal: nothing; also foundation: Copper Block |
| Coal 📜 | GT | C | S | coal / lignite; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more | Normal/Normal: nothing | Industrious ♀ + Peat 9%; alveary Normal/Normal: nothing; also foundation: Block of Coal |
| Tin 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Normal/Normal: nothing | Clay ♀ + Diligent 13%; alveary Normal/Damp: 3 water hygro; also foundation: Tin Block |
| Iron 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Normal/Normal: nothing | Tin ♀ + Copper 13%; alveary Normal/Normal: nothing; also foundation: Block of Iron |
| Nickel 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more | Normal/Normal: nothing | Iron ♀ + Copper 13%; alveary Normal/Normal: nothing; also foundation: Block of Nickel |
| Lapis 📜 | GT | C | S | gem ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more | Normal/Normal: nothing | Demonic ♀ + Imperial 10%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Lapis Lazuli Block |
| Certus 📜 | GT | C | S | gem ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more | Normal/Normal: nothing | Hermitic ♀ + Lapis (GT) 10%; alveary Normal/Normal: nothing; also foundation: Certus Quartz Block |
| Diligent 📜 | Forestry | D | S | minor output: 20% Propolis; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more | Normal/Normal: nothing | Common ♀ + Cultivated 10%; alveary Normal/Normal: nothing |
| Unweary 📜 | Forestry | D | S | minor output: 30% Propolis; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more | Normal/Normal: nothing | Diligent ♀ + Cultivated 8%; alveary Normal/Normal: nothing |
| Sinister 📜 | Forestry | D | S | minor output: 63% Phosphor; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +25 more | Hellish/Arid: 1 lava hygro + Nether stimulator | Cultivated ♀ + Tropical 60%; alveary Normal/Normal: nothing; also biome: nether |
| Clay 📜 | GT | D | S | minor output: 15% Clay Ball, ★ 5% Mudball (BiomesOPlenty mudball); leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more | Normal/Damp: 3 water hygro | Industrious ♀ + Diligent 10%; alveary Normal/Normal: nothing; also foundation: Clay |
| Fiendish 📜 | Forestry | D | S | minor output: 77% Phosphor, 15% Ash; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more | Hellish/Arid: 1 lava hygro + Nether stimulator | Sinister ♀ + Tropical 40%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Peat 📜 | GT | D | S | minor output: 27% Lignite, ★ 15% Peat, ★ 5% Mulch; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more | Normal/Normal: nothing | Rural ♀ + Clay 10%; alveary Normal/Normal: nothing |
| Rural 📜 | Forestry | D | S | minor output: 16% Wheat; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more | Normal/Normal: nothing | Meadows ♀ + Diligent 12%; alveary Normal/Normal: nothing; also biome: plains |
| Secluded 📜 | Forestry | D | S | minor output: ★ 6% Quartz; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more | Normal/Normal: nothing | Monastic ♀ + Austere 12%; alveary Normal/Normal: nothing |
| Hermitic 📜 | Forestry | D | S | minor output: ★ 6% Quartz; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more | Normal/Normal: nothing | Monastic ♀ + Secluded 8%; alveary Normal/Normal: nothing |
| Common 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more | Normal/Normal: nothing | Forest ♀ + Wintry 15%; alveary Normal/Normal: nothing |
| Cultivated 📜 | Forestry | F | S | no useful output; trait: shortest lifespan (fast crossing princesses); leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more | Normal/Normal: nothing | Common ♀ + Forest 12%; alveary Normal/Normal: nothing |
| Noble 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more | Normal/Normal: nothing | Common ♀ + Cultivated 10%; alveary Normal/Normal: nothing |
| Majestic 📜 | Forestry | F | S | no useful output; trait: fertility 4; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more | Normal/Normal: nothing | Noble ♀ + Cultivated 8%; alveary Normal/Normal: nothing |
| Frugal 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more | Hot/Arid: 1 heater + 1 lava hygro | Modest ♀ + Sinister 16%; alveary Hot/Arid: 1 heater + 1 lava hygro |

## B tier (54 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Emerald 📜 | GT | B | B | emerald ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah +1 more | Cold/Normal: 3 fans | Olivine ♀ + Diamond (GT) 4%; alveary Normal/Normal: nothing; also foundation: Block of Emerald |
| Desh | GT | B | B | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Hot/Arid: 1 heater + 1 lava hygro | Mars ♀ + Titanium 9%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Desh, dimension: Mars |
| Ledox | GT | B | B | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Cold/Normal: 3 fans | Callisto ♀ + Lead 7%; alveary Icy/Damp: 3 fans + 3 water hygro; also foundation: Block of Ledox, dimension: Europa |
| Enderium 📜 | GT | B | B | enderium dusts; trait: blinding speed | Hot/Normal: 1 heater | Platinum ♀ + Phantasmal 3%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Enderium |
| Oriharukon | GT | B | C | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Cold/Damp: 1 fan + 3 water hygro | Lead ♀ + Oberon 5%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; also foundation: Decorative Oriharukon Block, dimension: Oberon |
| Helium 📜 | GT | B | C | helium gas; leads to Europium, Xenon | Icy/Normal: 4 fans | Watery ♀ + End Dust 10%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2 |
| Naga 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon | Normal/Damp: 3 water hygro | Eldritch ♀ + Imperial 8%; alveary Normal/Damp: 3 water hygro; princess (Normal/Normal) needs tolerance humidity up 1 |
| Lich 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon | Normal/Arid: 1 fan + 1 lava hygro | Supernatural ♀ + Naga 7%; alveary Normal/Arid: 1 fan + 1 lava hygro; princess (Normal/Normal) needs tolerance humidity down 1 |
| Hydra 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon | Hellish/Arid: 1 lava hygro + Nether stimulator | Lich ♀ + Ignis 6%; alveary Normal/Arid: 1 fan + 1 lava hygro; also biome: Undergarden |
| Rare Earth | GT | B | D | rare earth dusts; leads to Europium | Normal/Normal: nothing | Fluorine ♀ + Redstone 10%; alveary Icy/Normal: 4 fans |
| Sticky Resin 📜 | GT | B | D | sticky resin without treetaps (early rubber); leads to Oil | Normal/Normal: nothing | Slimeball ♀ + Peat 15%; alveary Normal/Damp: 3 water hygro; also foundation: Rubber Wood |
| Ur Ghast 📜 | GT | B | D | Twilight boss drops without the boss; leads to Xenon | Hellish/Arid: 1 lava hygro + Nether stimulator | Hydra ♀ + Thaumium Dust 5%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Thaumium |
| Neodymium | GT | B | D | rare earth dusts; leads to Europium | Hot/Normal: 1 heater | Rare Earth ♀ + Iron 10%; alveary Normal/Normal: nothing; also foundation: Block of Neodymium |
| Snow Queen 📜 | GT | B | D | Twilight boss drops without the boss; leads to Xenon | Icy/Arid: 5 fans + 1 lava hygro | Ur Ghast ♀ + Salis Mundus 4%; alveary Icy/Arid: 5 fans + 1 lava hygro; princess (Hellish/Arid) needs tolerance temperature down 5; also foundation: Salis Mundus Block |
| Draconic 📜 | MagicBees | B | D | dragon dust (dragon egg); leads to Drake, Wither | Cold/Normal: 3 fans | Imperial ♀ + Abandoned 6%; alveary Normal/Normal: nothing; also biome: end |
| Energy 📜 | GT | B | D | energium + redstone; leads to Lapotron, Pyrotheum | Warm/Normal: 1 heater + 1 fan | Demonic ♀ + Volcanic 10%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: IC2 Hot Coolant, biome: Boneyard Biome |
| Empowering 📜 | MagicBees | B | D | node power; leads to Drake | Normal/Normal: nothing | Vis ♀ + Rejuvenating 6%; alveary Normal/Normal: nothing; also Better success during the Full Moon. |
| Shadow Metal | GT | B | D | shadow metal dusts; leads to Drake | Normal/Normal: nothing | Chaotic ♀ + Void 6%; alveary Normal/Normal: nothing; also foundation: Block of Shadow Metal |
| Mithril | GT | B | D | space-ore purified crushed | Normal/Normal: nothing | Io ♀ + Platinum 7%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Mithril, dimension: IO |
| Mysterious Crystal | GT | B | D | mysterious crystal dust | Icy/Arid: 5 fans + 1 lava hygro | Enceladus ♀ + Emerald (GT) 3%; alveary Icy/Normal: 4 fans; also foundation: Mysterious Crystal Block, dimension: Enceladus |
| Silver 📜 | GT | B | D | silver (electrum at HV) | Cold/Normal: 3 fans | Lead ♀ + Tin 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; also foundation: Block of Silver |
| Black Plutonium | GT | B | F | space-ore purified crushed | Hellish/Arid: 1 lava hygro + Nether stimulator | Pluto ♀ + Plutonium 2%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Block of Black Plutonium, dimension: Pluto |
| Callisto Ice | GT | B | F | space-ore purified crushed | Icy/Normal: 4 fans | Callisto ♀ + Absolute 7%; alveary Icy/Damp: 3 fans + 3 water hygro; also foundation: Callisto Cold Ice Block, dimension: Callisto |
| Cryotheum | GT | B | F | cryotheum + blizz | Icy/Arid: 5 fans + 1 lava hygro | Redstone ♀ + Coolant 4%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2 |
| Dragonblood 📜 | GT++ | B | F | molten dragonblood (Hypogen) via DEFC | Normal/Arid: 1 fan + 1 lava hygro | Dragon Essence ♀ + Neutronium 2%; alveary Normal/Arid: 1 fan + 1 lava hygro; also foundation: Block of Dragonblood, dimension: End |
| Electrotine | GT | B | F | electrotine (redstone) ore | Hot/Normal: 1 heater | Redstone ♀ + Gold 5%; alveary Normal/Normal: nothing; also foundation: Block of Electrotine |
| Explosive 📜 | GT | B | F | industrial TNT (implosion compressor) | Hellish/Arid: 1 lava hygro + Nether stimulator | Firestone ♀ + Coal 4%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; also foundation: Industrial TNT |
| Fluix 📜 | GT | B | F | fluix dust/crystal | Normal/Normal: nothing | Redstone ♀ + Lapis (GT) 7%; alveary Normal/Normal: nothing; also foundation: Fluix Block |
| Fluix | MagicBees | B | F | fluix dust/crystal | Normal/Normal: nothing | Certus (MagicBees) ♀ + Skystone 17%; alveary Normal/Normal: nothing |
| Force | GT++ | B | F | GT++ salts + saltpeter | Hot/Normal: 1 heater | Steel ♀ + Gold 10%; alveary Warm/Arid: 1 lava hygro; princess (Warm/Normal) needs tolerance humidity down 1; also biome: hot |
| Infused Gold | GT | B | F | infused gold | Icy/Damp: 3 fans + 3 water hygro | Gold ♀ + Haume 5%; alveary Warm/Normal: 1 heater + 1 fan; also foundation: Block of Infused Gold, dimension: Haumea |
| Kevlar | GT | B | F | kevlar nuggets; UIV QFT kevlar | Cold/Damp: 1 fan + 3 water hygro | Oil ♀ + Infinity Catalyst 4%; alveary Normal/Damp: 3 water hygro; also foundation: Epic Elemental Composer |
| Lithium | GT | B | F | lithium ore + salts | Cold/Normal: 3 fans | Salt ♀ + Aluminium 5%; alveary Warm/Arid: 1 lava hygro; also foundation: Lithium Frame Box |
| Meteoric Iron | GT | B | F | space-ore purified crushed | Hot/Arid: 1 heater + 1 lava hygro | Space ♀ + Iron 9%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Block of Meteoric Iron, dimension: Moon |
| Mica | GT | B | F | 50% mica dust | Hot/Normal: 1 heater | Peat ♀ + Silicon 15%; alveary Normal/Normal: nothing; also foundation: Cupronickel Coil Block |
| Mytryl | GT | B | F | space-ore purified crushed | Normal/Normal: nothing | Io ♀ + Mithril 6%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Mytryl, dimension: IO |
| Netherite | GT | B | F | netherite (ZPM EBF line) | Hellish/Arid: 1 lava hygro + Nether stimulator | Demonic ♀ + Diamond (GT) 3%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Hellish Metal |
| Phosphorus | GT | B | F | 70% tricalcium phosphate + phosphorus | Hot/Normal: 1 heater | Apatite ♀ + Ash 12%; alveary Hot/Normal: 1 heater; princess (Warm/Normal) needs tolerance temperature up 1; also foundation: Block of Tricalcium Phosphate |
| Quantium | GT | B | F | space-ore purified crushed | Hot/Arid: 1 heater + 1 lava hygro | Venus ♀ + Osmium 6%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Quantium, dimension: Venus |
| Quicksilver | GT | B | F | quicksilver nuggets | Normal/Normal: nothing | Thaumium Dust ♀ + Silver 10%; alveary Normal/Normal: nothing |
| Sulfur | GT | B | F | 70% sulfur + pyrite/firestone ore | Hot/Normal: 1 heater | Ash ♀ + Peat 15%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Unknown Liquid | GT | B | F | unknown water (bio) | Normal/Normal: nothing | Infinity Catalyst ♀ + Mysterious Crystal 5%; alveary Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator |
| Vibrant Alloy 📜 | GT | B | F | vibrant alloy dust | Normal/Damp: 3 water hygro | Energetic Alloy ♀ + Phantasmal 6%; alveary Hot/Damp: 2 heaters + 3 water hygro; princess (Normal/Damp) needs tolerance temperature up 2; also foundation: Vibrant Alloy Block |
| Arcane 📜 | MagicBees | C | A | enchanted drops (aromatic lumps); leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Esoteric ♀ + Mysterious 8%; alveary Normal/Normal: nothing; also Better success between the Waxing Crescent and Waxing Gibbous. |
| Manganese 📜 | GT | C | A | ore-line metal; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more | Hot/Arid: 1 heater + 1 lava hygro | Titanium ♀ + Aluminium 5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Manganese |
| Supernatural 📜 | MagicBees | D | A | minor output: ★ 8% Unusual Pollen; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Charmed ♀ + Enchanted 8%; alveary Normal/Normal: nothing; also Better success between the Waning Gibbous and Waning Crescent. |
| Heroic 📜 | Forestry | D | A | minor output: 20% Cocoa Beans; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more | Normal/Normal: nothing | Steadfast ♀ + Valiant 6%; alveary Normal/Normal: nothing; also biome: forest |
| Machinist | GT | D | A | minor output: 2% Royal Jelly (Forestry royalJelly), 2% Pollen (Forestry pollen), 1% ; trait: speed donor (fastest-production template) | Normal/Normal: nothing | Industrious ♀ + Imperial 1%; alveary Normal/Normal: nothing; also Needs a running GT Machine below to breed |
| Eldritch 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Unusual ♀ + Cultivated 12%; alveary Normal/Normal: nothing |
| Charmed 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Cultivated ♀ + Eldritch 10%; alveary Normal/Normal: nothing |
| Enchanted 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Eldritch ♀ + Charmed 8%; alveary Normal/Normal: nothing |
| Esoteric 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Cultivated ♀ + Eldritch 10%; alveary Normal/Normal: nothing |
| Ethereal 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Arcane ♀ + Supernatural 7%; alveary Normal/Normal: nothing |
| Mysterious 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | Eldritch ♀ + Esoteric 8%; alveary Normal/Normal: nothing |

## C tier (129 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Ignis 📜 | MagicBees | C | B | aspect propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more | Hot/Arid: 1 heater + 1 lava hygro | Firey ♀ + Firey 8%; alveary Normal/Normal: nothing; also foundation: Fire Crystal Cluster |
| Edenic 📜 | Forestry | C | B | silk wisps (silky propolis); leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Exotic ♀ + Tropical 8%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Exotic 📜 | Forestry | C | B | silk wisps (silky propolis); leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Austere ♀ + Tropical 12%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Lead 📜 | GT | C | B | ore-line metal; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Trinium, Sunnarium | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Coal ♀ + Copper 13%; alveary Normal/Normal: nothing; also foundation: Lead Block |
| Olivine 📜 | GT | C | B | gem ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah +1 more | Normal/Normal: nothing | Certus (GT) ♀ + Ender 5%; alveary Normal/Normal: nothing |
| Aqua 📜 | MagicBees | C | B | aspect propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Thaumic Shards | Normal/Damp: 3 water hygro | Watery ♀ + Watery 8%; alveary Normal/Normal: nothing; also foundation: Water Crystal Cluster |
| Mars | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Hot/Arid: 1 heater + 1 lava hygro | Moon ♀ + Iron 20%; alveary Cold/Normal: 3 fans; also foundation: Mars Surface Rock, dimension: Mars |
| Moon | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Cold/Normal: 3 fans | Space ♀ + Clay 25%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Moon Rock, dimension: Moon |
| Jupiter | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Hot/Arid: 1 heater + 1 lava hygro | Mars ♀ + Desh 15%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Ledox, dimension: Asteroids |
| Callisto | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Icy/Damp: 3 fans + 3 water hygro | Jupiter ♀ + Frigid 15%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Callisto Surface Block, dimension: Callisto |
| Enceladus | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Icy/Normal: 4 fans | Saturn ♀ + Chrome 12.5%; alveary Cold/Normal: 3 fans; also foundation: Enceladus Snow, dimension: Enceladus |
| Saturn | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Cold/Normal: 3 fans | Jupiter ♀ + Ledox 12.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Quantium, dimension: Asteriods |
| Tropical | Forestry | C | C | silk wisps (silky propolis); trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +25 more | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | hive species (no mutation) |
| Oberon | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Icy/Arid: 5 fans + 1 lava hygro | Uranus ♀ + Iridium 10%; alveary Icy/Normal: 4 fans; also foundation: Oberon Surface Block, dimension: Oberon |
| Steel 📜 | GT | C | C | ore-line metal; leads to Ender Shard, Europium, Xenon | Warm/Normal: 1 heater + 1 fan | Iron ♀ + Coal 10%; alveary Normal/Normal: nothing; also foundation: Block of Steel |
| Uranus | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Icy/Normal: 4 fans | Saturn ♀ + Trinium 10%; alveary Cold/Normal: 3 fans; also foundation: Decorative Oriharukon Block, dimension: Asteroids |
| End Dust 📜 | GT | C | C | end dust / endergoo; leads to Ender Shard, Europium, Xenon | Normal/Arid: 1 fan + 1 lava hygro | Ender ♀ + Stainless Steel 8%; alveary Cold/Arid: 3 fans + 1 lava hygro; princess (Cold/Normal) needs tolerance humidity down 1; also foundation: End Powder Ore, dimension: End |
| Neptune | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Cold/Damp: 1 fan + 3 water hygro | Uranus ♀ + Oriharukon 7%; alveary Icy/Normal: 4 fans; also foundation: Mysterious Crystal Block, dimension: Asteroids |
| Pluto | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Icy/Arid: 5 fans + 1 lava hygro | Neptune ♀ + Plutonium 5%; alveary Cold/Damp: 1 fan + 3 water hygro; also foundation: Pluto Surface Ice, dimension: Pluto |
| Stainless Steel 📜 | GT | C | C | ore-line metal; leads to Ender Shard, Europium, Xenon | Hot/Normal: 1 heater | Chrome ♀ + Steel 9%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Stainless Steel |
| Barnarda | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Hot/Arid: 1 heater + 1 lava hygro | MakeMake ♀ + Thorium 1.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Barnarda E Surface Block, dimension: Kuiper Belt |
| BarnardaF | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Hot/Arid: 1 heater + 1 lava hygro | Barnarda ♀ + Neutronium 1.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Barnarda F Surface Block, dimension: Barnard F |
| MakeMake | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst | Hot/Arid: 1 heater + 1 lava hygro | Pluto ♀ + Naquadria 3.5%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Makemake Surface Block, dimension: MakeMake |
| Chaotic 📜 | MagicBees | C | C | aspect propolis; leads to Essentia (MagicBees), Drake | Normal/Normal: nothing | Ethereal ♀ + Supernatural 8%; alveary Normal/Normal: nothing; also foundation: Entropy Crystal Cluster |
| Arcane Shard | GT | C | C | end dust / endergoo; leads to Europium | Normal/Arid: 1 fan + 1 lava hygro | Thaumic Shards ♀ + End Dust 5%; alveary Normal/Arid: 1 fan + 1 lava hygro; princess (Normal/Normal) needs tolerance humidity down 1; also foundation: Laboratory Floor, dimension: End |
| Dragon Essence | GT | C | C | dragon dust + nether star bits; leads to Europium | Normal/Arid: 1 fan + 1 lava hygro | Ectoplasma ♀ + Arcane Shard 4%; alveary Normal/Arid: 1 fan + 1 lava hygro; also foundation: Basic Essence Altar, dimension: End |
| Ectoplasma | GT | C | C | end dust / endergoo; leads to Europium | Normal/Arid: 1 fan + 1 lava hygro | Ender ♀ + End Dust 5%; alveary Cold/Arid: 3 fans + 1 lava hygro; princess (Cold/Normal) needs tolerance humidity down 1; also foundation: Spooky Log, dimension: End |
| Ordered 📜 | MagicBees | C | C | aspect propolis; leads to Essentia (MagicBees), Drake | Normal/Normal: nothing | Ethereal ♀ + Arcane 8%; alveary Normal/Normal: nothing; also foundation: Order Crystal Cluster |
| Fluorine | GT | C | C | noble gases; leads to Europium | Icy/Normal: 4 fans | Nitrogen ♀ + Hydrogen 15%; alveary Icy/Normal: 4 fans |
| Hydrogen | GT | C | C | noble gases; leads to Europium | Icy/Normal: 4 fans | Oxygen ♀ + Watery 15%; alveary Icy/Normal: 4 fans |
| Nitrogen | GT | C | C | noble gases; leads to Europium | Icy/Normal: 4 fans | Oxygen ♀ + Hydrogen 15%; alveary Icy/Normal: 4 fans |
| Oxygen | GT | C | C | noble gases; leads to Europium | Icy/Normal: 4 fans | Helium ♀ + Dragon Essence 15%; alveary Icy/Normal: 4 fans |
| Slimeball 📜 | GT | C | C | slime balls + strange food; leads to Oil | Normal/Damp: 3 water hygro | Marshy ♀ + Clay 7%; alveary Normal/Damp: 3 water hygro; also foundation: Congealed Green Slime |
| Fertilizer 📜 | GT | C | C | fertilizer; trait: fastest production, faster pollination | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Ash ♀ + Apatite 8%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Argon | GT | C | D | noble gases; leads to Xenon | Icy/Normal: 4 fans | Helium ♀ + Lich 8%; alveary Icy/Normal: 4 fans |
| Krypton | GT | C | D | noble gases; leads to Xenon | Icy/Normal: 4 fans | Neon ♀ + Ur Ghast 4%; alveary Icy/Normal: 4 fans |
| Neon | GT | C | D | noble gases; leads to Xenon | Icy/Normal: 4 fans | Argon ♀ + Hydra 6%; alveary Icy/Normal: 4 fans |
| Gold 📜 | GT | C | D | ore-line metal; leads to Sunnarium | Warm/Normal: 1 heater + 1 fan | Lead ♀ + Copper 13%; alveary Hot/Damp: 2 heaters + 3 water hygro; princess (Warm/Damp) needs tolerance temperature up 1; also foundation: Block of Gold |
| Withering 📜 | MagicBees | C | D | wither skull chips; leads to Drake, Wither | Hellish/Arid: 1 lava hygro + Nether stimulator | Demonic ♀ + Spiteful 6%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Glowstone 📜 | GT | C | D | glowstone dust; leads to Sunnarium | Normal/Normal: nothing | Redstone ♀ + Gold 10%; alveary Normal/Normal: nothing |
| Io | GT | C | D | planet stone dusts (space ores) | Hellish/Arid: 1 lava hygro + Nether stimulator | Jupiter ♀ + Volcanic 15%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; princess (Hot/Arid) needs tolerance temperature up 1; also foundation: Io Surface Block, dimension: IO |
| Silicon | MagicBees | C | D | silicon dust | Normal/Normal: nothing | Skystone ♀ + Ferrous 17%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Skystone | MagicBees | C | D | skystone | Hot/Arid: 1 heater + 1 lava hygro | Earthen ♀ + Windy 20%; alveary Normal/Normal: nothing; also foundation: Sky Stone |
| Apatite 📜 | GT | C | D | gem ore | Warm/Normal: 1 heater + 1 fan | Ash ♀ + Coal 10%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Apatite |
| Coolant | GT | C | D | coolant drop | Cold/Arid: 3 fans + 1 lava hygro | Icy ♀ + Glacial 10%; alveary Icy/Normal: 4 fans; also foundation: IC2 Coolant |
| Energetic Alloy 📜 | GT | C | D | EnderIO/alloy dusts | Normal/Damp: 3 water hygro | Redstone Alloy ♀ + Demonic 9%; alveary Normal/Normal: nothing; also foundation: Energetic Alloy Block |
| Firestone 📜 | GT | C | D | gem ore | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Redstone ♀ + Ruby (GT) 4%; alveary Normal/Normal: nothing; also foundation: Block of Firestone |
| Haume | GT | C | D | planet stone dusts (space ores) | Icy/Arid: 5 fans + 1 lava hygro | Pluto ♀ + Naquadah 3.5%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Haumea Surface Block, dimension: Haumea |
| Red Alloy 📜 | GT | C | D | EnderIO/alloy dusts | Normal/Normal: nothing | Copper ♀ + Redstone 10%; alveary Normal/Normal: nothing; also foundation: Block of Red Alloy |
| Redstone Alloy 📜 | GT | C | D | EnderIO/alloy dusts | Normal/Normal: nothing | Redstone ♀ + Red Alloy 8%; alveary Normal/Normal: nothing; also foundation: Redstone Alloy Block |
| Venus | GT | C | D | planet stone dusts (space ores) | Hellish/Arid: 1 lava hygro + Nether stimulator | Jupiter ♀ + Mithril 12.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Venus Surface Block, dimension: Venus |
| Abyssal | ExtraBees | C | F | obsidian dust | Hellish/Arid: 1 lava hygro + Nether stimulator | Shadowed ♀ + Darkened 8%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Aer 📜 | MagicBees | C | F | aspect propolis | Normal/Normal: nothing | Windy ♀ + Windy 8%; alveary Normal/Normal: nothing; also foundation: Air Crystal Cluster |
| Amber | GT | C | F | gem ore | Normal/Normal: nothing | Thaumium Dust ♀ + Sticky Resin 10%; alveary Normal/Normal: nothing; also foundation: Block of Amber |
| Arsenic 📜 | GT | C | F | ore-line metal | Warm/Normal: 1 heater + 1 fan | Zinc ♀ + Silver 10%; alveary Normal/Normal: nothing; also foundation: Block of Arsenic |
| BarnardaC | GT | C | F | planet stone dusts (space ores) | Hot/Arid: 1 heater + 1 lava hygro | Barnarda ♀ + Americium 1.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Barnarda E Surface Block, dimension: Barnarda C |
| BarnardaE | GT | C | F | planet stone dusts (space ores) | Hot/Arid: 1 heater + 1 lava hygro | Barnarda ♀ + Unstable (GT) 1.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Barnarda E Surface Block, dimension: Barnard E |
| Black | Gendustry | C | F | dye drops | Normal/Normal: nothing | White ♀ + Diligent 10%; alveary Normal/Normal: nothing |
| Blue 📜 | Gendustry | C | F | dye drops | Normal/Normal: nothing | Forest ♀ + Diligent 10%; alveary Normal/Normal: nothing |
| Brown | Gendustry | C | F | dye drops | Normal/Normal: nothing | Tropical ♀ + Diligent 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Caelestis | GT | C | F | lapis caelestis | Normal/Normal: nothing | Diamond (GT) ♀ + Unstable (GT) 10%; alveary Hot/Normal: 1 heater |
| Centauri | GT | C | F | planet stone dusts (space ores) | Hellish/Arid: 1 lava hygro + Nether stimulator | MakeMake ♀ + Desh 3%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: α Centauri Bb Surface Block, dimension: Kuiper Belt |
| Ceres | GT | C | F | planet stone dusts (space ores) | Hot/Arid: 1 heater + 1 lava hygro | Mars ♀ + Meteoric Iron 20%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Ceres Subsurface Block, dimension: Ceres |
| Conductive Iron | GT | C | F | EnderIO/alloy dusts | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Redstone Alloy ♀ + Iron 8%; alveary Normal/Normal: nothing; also foundation: Conductive Iron Block |
| Cryolite | GT | C | F | ore-line metal | Warm/Normal: 1 heater + 1 fan | Lead ♀ + Silver 9%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; also foundation: Block of Cryolite |
| Cyan | Gendustry | C | F | dye drops | Normal/Normal: nothing | Blue ♀ + Green 10%; alveary Normal/Normal: nothing |
| Dark Steel | GT | C | F | EnderIO/alloy dusts | Cold/Normal: 3 fans | Electrical Steel ♀ + Demonic 7%; alveary Normal/Damp: 3 water hygro; also foundation: Dark Steel Block |
| Deimos | GT | C | F | planet stone dusts (space ores) | Hot/Damp: 2 heaters + 3 water hygro | Mars ♀ + Space 20%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Deimos Subsurface Block, dimension: Deimos |
| Elastic 📜 | ExtraBees | C | F | rubber bars | Normal/Normal: nothing | Distilled ♀ + Resinous 8%; alveary Normal/Normal: nothing |
| Electrical Steel | GT | C | F | EnderIO/alloy dusts | Normal/Damp: 3 water hygro | Steel ♀ + Demonic 9%; alveary Warm/Normal: 1 heater + 1 fan; also foundation: Electrical Steel Block |
| Enderman Head | GT | C | F | end dust / endergoo | Normal/Arid: 1 fan + 1 lava hygro | Enderium ♀ + Stardust 4%; alveary Hot/Arid: 1 heater + 1 lava hygro; princess (Hot/Normal) needs tolerance humidity down 1; also foundation: Ender Goo, dimension: End |
| Endium | GT | C | F | end dust / endergoo | Normal/Arid: 1 fan + 1 lava hygro | Ender ♀ + Thaumium Dust 8%; alveary Cold/Arid: 3 fans + 1 lava hygro; princess (Cold/Normal) needs tolerance humidity down 1; also foundation: Endium Block, dimension: End |
| Europa | GT | C | F | planet stone dusts (space ores) | Icy/Normal: 4 fans | Jupiter ♀ + Iron 15%; alveary Icy/Arid: 5 fans + 1 lava hygro; princess (Hot/Arid) needs tolerance temperature down 4; also foundation: Europa Surface Block, dimension: Europa |
| Fire Essence | GT | C | F | end dust / endergoo | Hellish/Arid: 1 lava hygro + Nether stimulator | Firestone ♀ + Arcane Shard 4%; alveary Warm/Arid: 1 lava hygro; princess (Warm/Damp) needs tolerance humidity down 2; also foundation: Fiery Essence Altar, dimension: End |
| Ganymed | GT | C | F | planet stone dusts (space ores) | Cold/Arid: 3 fans + 1 lava hygro | Jupiter ♀ + Titanium 15%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Ganymede Surface Block, dimension: Ganymede |
| Ghastly 📜 | MagicBees | C | F | ghast tears | Normal/Normal: nothing | Batty ♀ + Ethereal 9%; alveary Normal/Normal: nothing |
| Glowering | ExtraBees | C | F | glowstone dust | Hellish/Arid: 1 lava hygro + Nether stimulator | Furious ♀ + Excited 5%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Gray | Gendustry | C | F | dye drops | Normal/Normal: nothing | Black ♀ + White 10%; alveary Normal/Normal: nothing |
| Green | Gendustry | C | F | dye drops | Normal/Normal: nothing | Blue ♀ + Yellow 10%; alveary Normal/Normal: nothing |
| Lapis | ExtraBees | C | F | lapis lazuli | Normal/Normal: nothing | Imperial ♀ + Resilient 5%; alveary Normal/Normal: nothing |
| Leporine | Forestry | C | F | silk wisps (silky propolis) | Normal/Normal: nothing | Meadows ♀ + Forest 10%; alveary Normal/Normal: nothing; also Occurs between March 29 and April 15. |
| Light Blue | Gendustry | C | F | dye drops | Normal/Normal: nothing | White ♀ + Blue 10%; alveary Normal/Normal: nothing |
| Light Gray | Gendustry | C | F | dye drops | Normal/Normal: nothing | Gray ♀ + White 10%; alveary Normal/Normal: nothing |
| Lime | Gendustry | C | F | dye drops | Normal/Normal: nothing | White ♀ + Green 10%; alveary Normal/Normal: nothing |
| Magenta 📜 | Gendustry | C | F | dye drops | Normal/Normal: nothing | Blue ♀ + Pink 10%; alveary Normal/Normal: nothing |
| Mercury | GT | C | F | planet stone dusts (space ores) | Hellish/Arid: 1 lava hygro + Nether stimulator | Jupiter ♀ + Tungsten 12.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Mercury Surface Block, dimension: Mercury |
| Miranda | GT | C | F | planet stone dusts (space ores) | Icy/Arid: 5 fans + 1 lava hygro | Uranus ♀ + Tin 10%; alveary Icy/Normal: 4 fans; also foundation: Miranda Surface Block, dimension: Miranda |
| Orange | Gendustry | C | F | dye drops | Normal/Normal: nothing | Yellow ♀ + Red 10%; alveary Normal/Normal: nothing |
| Phobos | GT | C | F | planet stone dusts (space ores) | Hot/Arid: 1 heater + 1 lava hygro | Mars ♀ + Moon 20%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Phobos Stone, dimension: Phobos |
| Pink 📜 | Gendustry | C | F | dye drops | Normal/Normal: nothing | White ♀ + Red 10%; alveary Normal/Normal: nothing |
| Prismatic | GT | C | F | prismarine shards (LuV) | Cold/Damp: 1 fan + 3 water hygro | Certus (GT) ♀ + Ocean 10%; alveary Normal/Damp: 3 water hygro; princess (Normal/Normal) needs tolerance humidity up 1; also foundation: Prismarine |
| Proteus | GT | C | F | planet stone dusts (space ores) | Cold/Normal: 3 fans | Neptune ♀ + Copper 7%; alveary Cold/Damp: 1 fan + 3 water hygro; also foundation: Proteus Surface Block, dimension: Proteus |
| Pulsating Iron | GT | C | F | EnderIO/alloy dusts | Normal/Damp: 3 water hygro | Red Alloy ♀ + Ender 9%; alveary Normal/Normal: nothing; also foundation: Pulsating Iron Block |
| Purple | Gendustry | C | F | dye drops | Normal/Normal: nothing | Red ♀ + Blue 10%; alveary Normal/Normal: nothing |
| Red 📜 | Gendustry | C | F | dye drops | Normal/Normal: nothing | Common ♀ + Diligent 10%; alveary Normal/Normal: nothing |
| Red Garnet | GT | C | F | gem ore | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Diamond (GT) ♀ + Ruby (GT) 4%; alveary Hot/Normal: 1 heater; also foundation: Block of Red Garnet |
| Rune | GT | C | F | rune fragments | Hellish/Arid: 1 lava hygro + Nether stimulator | Dragon Essence ♀ + Stardust 2%; alveary Normal/Arid: 1 fan + 1 lava hygro; also foundation: Ender Chest, dimension: End |
| Sapphire | GT | C | F | gem ore | Normal/Normal: nothing | Certus (GT) ♀ + Lapis (GT) 5%; alveary Normal/Normal: nothing; also foundation: Block of Sapphire |
| Seaweed | GT | C | F | planet stone dusts (space ores) | Normal/Damp: 3 water hygro | TCeti ♀ + TCetiE 2.5%; alveary Normal/Damp: 3 water hygro; also foundation: T Ceti E Surface Block, dimension: tCeti E |
| Silverfish | GT | C | F | end dust / endergoo | Normal/Arid: 1 fan + 1 lava hygro | Ectoplasma ♀ + Stardust 5%; alveary Normal/Arid: 1 fan + 1 lava hygro; also foundation: Ender Goo, dimension: End |
| Smouldering 📜 | MagicBees | C | F | blaze rods | Hellish/Normal: Nether stimulator | Ghastly ♀ + Hateful 7%; alveary Normal/Normal: nothing; also biome: nether |
| Solum 📜 | MagicBees | C | F | aspect propolis | Normal/Normal: nothing | Earthen ♀ + Earthen 8%; alveary Normal/Normal: nothing; also foundation: Earth Crystal Cluster |
| Soul 📜 | MagicBees | C | F | soul combs (soul wax frames) | Hellish/Normal: Nether stimulator | Aware ♀ + Spirit 7%; alveary Normal/Normal: nothing |
| Spirit 📜 | MagicBees | C | F | soul combs (soul wax frames) | Warm/Normal: 1 heater + 1 fan | Attuned ♀ + Aware 8%; alveary Normal/Normal: nothing |
| Stardust | GT | C | F | end dust / endergoo | Normal/Arid: 1 fan + 1 lava hygro | Ender ♀ + Zinc 8%; alveary Cold/Arid: 3 fans + 1 lava hygro; princess (Cold/Normal) needs tolerance humidity down 1; also foundation: Stardust Ore, dimension: End |
| TCeti | GT | C | F | planet stone dusts (space ores) | Normal/Damp: 3 water hygro | MakeMake ♀ + Haume 2.5%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: T Ceti E Surface Block, dimension: Kuiper Belt |
| TCetiE | GT | C | F | planet stone dusts (space ores) | Normal/Damp: 3 water hygro | TCeti ♀ + Aqua 2.5%; alveary Normal/Damp: 3 water hygro; also foundation: T Ceti E Surface Block, dimension: tCeti E |
| Titan | GT | C | F | planet stone dusts (space ores) | Hot/Arid: 1 heater + 1 lava hygro | Saturn ♀ + Nickel 12.5%; alveary Cold/Normal: 3 fans; also foundation: Titan Surface Block, dimension: Titan |
| Triton | GT | C | F | planet stone dusts (space ores) | Icy/Damp: 3 fans + 3 water hygro | Neptune ♀ + Gold 7%; alveary Cold/Damp: 1 fan + 3 water hygro; also foundation: Triton Surface Block, dimension: Triton |
| Unstable | GT | C | F | unstable ingots | Normal/Normal: nothing | Diamond (GT) ♀ + Iron 3%; alveary Hot/Normal: 1 heater; also foundation: Unstable Ingot Block |
| Vega | GT | C | F | planet stone dusts (space ores) | Cold/Arid: 3 fans + 1 lava hygro | MakeMake ♀ + Naquadah 2%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Vega B Surface Block, dimension: Kuiper Belt |
| VegaB | GT | C | F | planet stone dusts (space ores) | Cold/Arid: 3 fans + 1 lava hygro | Vega ♀ + Naquadria 2%; alveary Cold/Arid: 3 fans + 1 lava hygro; also foundation: Vega B Surface Block, dimension: VegaB |
| White 📜 | Gendustry | C | F | dye drops | Normal/Normal: nothing | Wintry ♀ + Diligent 10%; alveary Icy/Normal: 4 fans |
| Yellow | Gendustry | C | F | dye drops | Normal/Normal: nothing | Modest ♀ + Diligent 10%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Yellow Garnet | GT | C | F | gem ore | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Emerald (GT) ♀ + Red Garnet 3%; alveary Cold/Normal: 3 fans; also foundation: Block of Yellow Garnet |
| aCentauri | GT | C | F | planet stone dusts (space ores) | Hellish/Arid: 1 lava hygro + Nether stimulator | Centauri ♀ + Infinity Catalyst 3%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: α Centauri Bb Surface Block, dimension: aCentauri |
| Avenging 📜 | Forestry | D | B | minor output: 0.044% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more | Normal/Normal: nothing | Vengeful ♀ + Vindictive 4%; alveary Normal/Normal: nothing |
| Vengeful 📜 | Forestry | D | B | minor output: 0.044% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more | Normal/Normal: nothing | Monastic ♀ + Vindictive 8%; alveary Normal/Normal: nothing |
| Vindictive 📜 | Forestry | D | B | minor output: 0.028% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more | Normal/Normal: nothing | Monastic ♀ + Demonic 4%; alveary Normal/Normal: nothing |
| Firey 📜 | MagicBees | D | B | minor output: 15% Blaze Powder; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more | Normal/Normal: nothing | Supernatural ♀ + Ethereal 14%; alveary Normal/Normal: nothing; also foundation: Lava |
| Decaying 📜 | ExtraBees | D | B | minor output: ★ 8% Rotten Flesh; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium | Hot/Arid: 1 heater + 1 lava hygro | Meadows ♀ + Desolate 15%; alveary Normal/Normal: nothing |
| Watery 📜 | MagicBees | D | B | minor output: 15% Ink Sac, ★ 2.5% Ice; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Thaumic Shards | Normal/Normal: nothing | Supernatural ♀ + Ethereal 14%; alveary Normal/Normal: nothing; also foundation: Water |
| Space 📜 | GT | D | B | minor output: 0.3% Oxygen Drop, 0.1% Coin Space; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Icy/Arid: 5 fans + 1 lava hygro | Industrious ♀ + Heroic 10%; alveary Icy/Normal: 4 fans; princess (Normal/Normal) needs tolerance temperature down 2 |
| Frigid | ExtraBees | D | B | minor output: 10% Snowball, 5% Crystalline Pollen Cluster; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium | Icy/Normal: 4 fans | Wintry ♀ + Diligent 10%; alveary Icy/Normal: 4 fans |
| Windy 📜 | MagicBees | D | B | minor output: 15% Feather; leads to Ender Shard, Nether Shard, Air, Chaos, Earth, Fire +2 more | Normal/Normal: nothing | Supernatural ♀ + Ethereal 14%; alveary Normal/Normal: nothing; also foundation: Oak Leaves |
| Arid 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium | Hot/Arid: 1 heater + 1 lava hygro | Forest ♀ + Frugal 10%; alveary Normal/Normal: nothing |
| Barren 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium | Hot/Arid: 1 heater + 1 lava hygro | Common ♀ + Arid 10%; alveary Normal/Normal: nothing |
| Desolate 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium | Hot/Arid: 1 heater + 1 lava hygro | Arid ♀ + Barren 10%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Blooming 📜 | ExtraBees | F | B | no useful output; trait: fastest pollination | Normal/Normal: nothing | Industrious ♀ + Thriving 8%; alveary Normal/Normal: nothing |

## D tier (162 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Wintry | Forestry | D | C | minor output: 12% Snowball, 6% Crystalline Pollen Cluster; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more | Icy/Normal: 4 fans | hive species (no mutation) |
| Monastic 📜 | Forestry | D | C | minor output: 24% Wheat, ★ 3% Quartz; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more | Normal/Normal: nothing | hive species (no mutation) |
| Steadfast | Forestry | D | C | minor output: 10% Cocoa Beans; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more | Normal/Normal: nothing | hive species (no mutation) |
| Valiant | Forestry | D | C | minor output: 15% Cocoa Beans, ★ 15% Sugar; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more | Normal/Normal: nothing | hive species (no mutation) |
| Ender | Forestry | D | C | minor output: 30% Pulsating Propolis; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Ender Shard, Europium, Infinity, Infinity Catalyst, Naquadria +4 more | Cold/Normal: 3 fans | hive species (no mutation) |
| Embittered | ExtraBees | D | C | minor output: 35% Phosphor; leads to Lapotron, Pyrotheum | Hellish/Arid: 1 lava hygro + Nether stimulator | hive species (no mutation) |
| Furious 📜 | ExtraBees | D | C | minor output: 35% Phosphor; leads to Lapotron, Pyrotheum | Hellish/Arid: 1 lava hygro + Nether stimulator | Fiendish ♀ + Embittered 30%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Volcanic 📜 | ExtraBees | D | C | minor output: 35% Phosphor, ★ 10% Blaze Powder; leads to Lapotron, Pyrotheum | Hellish/Arid: 1 lava hygro + Nether stimulator | Demonic ♀ + Furious 20%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Ash 📜 | GT | D | C | minor output: ★ 7.5% Dark Ash Dust, ★ 7.5% Ash Dust; trait: large territory | Hot/Arid: 1 heater + 1 lava hygro | Coal ♀ + Clay 10%; alveary Hellish/Normal: Nether stimulator; princess (Normal/Normal) needs tolerance temperature up 3 |
| Spidery 📜 | MagicBees | D | C | minor output: 8% String, 2.6% Propolis, ★ 8% Spider Eye; trait: large territory | Normal/Normal: nothing | Tropical ♀ + Skulking 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Abandoned 📜 | MagicBees | D | D | minor output: 12% Pulsating Propolis; leads to Drake, Wither | Cold/Normal: 3 fans | Oblivion ♀ + Nameless 8%; alveary Cold/Normal: 3 fans |
| Nameless 📜 | MagicBees | D | D | minor output: 9.5% Pulsating Propolis; leads to Drake, Wither | Cold/Normal: 3 fans | Ethereal ♀ + Oblivion 10%; alveary Normal/Normal: nothing |
| Oblivion | MagicBees | D | D | minor output: 7% Pulsating Propolis; leads to Drake, Wither | Cold/Normal: 3 fans | hive species (no mutation) |
| Ferrous | MagicBees | D | D | minor output: ★ 18% Nuggets; leads to Drake | Normal/Normal: nothing | Common ♀ + Industrious 12%; alveary Normal/Normal: nothing; also foundation: Block of Iron |
| Rejuvenating 📜 | MagicBees | D | D | minor output: 1.8% Intellect Drop; leads to Drake | Normal/Normal: nothing | Attuned ♀ + Vis 8%; alveary Normal/Normal: nothing |
| Vis 📜 | MagicBees | D | D | minor output: 1% Intellect Drop; leads to Drake | Normal/Normal: nothing | Ethereal ♀ + Infernal 9%; alveary Normal/Normal: nothing; also Occurs between the Waxing Half and Waning Half |
| Flux | MagicBees | D | D | minor output: 21.3% Crafting Resource, 1.8% Intellect Drop; leads to Drake | Normal/Normal: nothing | Transmuting ♀ + Empowering 11%; alveary Normal/Normal: nothing; also During the New Moon |
| Mutable | MagicBees | D | D | minor output: 1.5% Unstable Propolis; leads to Drake | Normal/Normal: nothing | Unusual ♀ + Eldritch 12%; alveary Normal/Normal: nothing |
| Transmuting | MagicBees | D | D | minor output: 7% Phosphor, 4.5% Unstable Propolis, 4% Silky Propolis; leads to Drake | Normal/Normal: nothing | Unusual ♀ + Mutable 9%; alveary Normal/Normal: nothing |
| Void | MagicBees | D | D | minor output: ★ 15.5% Nugget Metal; leads to Drake | Icy/Normal: 4 fans | Ferrous ♀ + Flux 5%; alveary Normal/Normal: nothing; also biome: magical, time: night |
| Essentia | GT | D | D | minor output: 20% Skull Chip; leads to Drake | Normal/Normal: nothing | Shadow Metal ♀ + Wither 5%; alveary Normal/Normal: nothing; also foundation: Mixed Crystal Cluster |
| Oily 📜 | ExtraBees | D | D | minor output: ★ 3% Oil Propolis; leads to Refined | Normal/Normal: nothing | Frugal ♀ + Primeval 8%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Thauminite | GT | D | D | minor output: 16% Order Propolis, 12% Redstone, ★ 2.5% Resource (ThaumicBases resour; leads to Drake | Normal/Normal: nothing | Ordered ♀ + Thaumium Dust 8%; alveary Normal/Normal: nothing; also foundation: Thauminite Block |
| Earthen 📜 | MagicBees | D | D | minor output: 15% Clay Ball | Normal/Normal: nothing | Supernatural ♀ + Ethereal 14%; alveary Normal/Normal: nothing; also foundation: Bricks |
| Phantasmal 📜 | Forestry | D | D | minor output: 40% Pulsating Propolis | Cold/Normal: 3 fans | Spectral ♀ + Ender 2%; alveary Cold/Normal: 3 fans |
| Spectral 📜 | Forestry | D | D | minor output: 50% Pulsating Propolis | Cold/Normal: 3 fans | Hermitic ♀ + Ender 4%; alveary Normal/Normal: nothing |
| Absolute | ExtraBees | D | D | minor output: 8% Snowball, 4% Crystalline Pollen Cluster | Icy/Normal: 4 fans | Ocean ♀ + Frigid 10%; alveary Normal/Damp: 3 water hygro |
| Certus | MagicBees | D | D | minor output: ★ 8% crystal Certus Quartz | Normal/Normal: nothing | Silicon ♀ + Skystone 13%; alveary Normal/Normal: nothing |
| Glacial | Forestry | D | D | minor output: 40% Ice Shard, 8% Snowball, 4% Crystalline Pollen Cluster | Icy/Normal: 4 fans | Icy ♀ + Wintry 8%; alveary Icy/Normal: 4 fans |
| Icy | Forestry | D | D | minor output: 20% Ice Shard, 8% Snowball, 4% Crystalline Pollen Cluster | Icy/Normal: 4 fans | Industrious ♀ + Wintry 12%; alveary Cold/Normal: 3 fans; princess (Normal/Normal) needs tolerance temperature down 1 |
| Ocean 📜 | ExtraBees | D | D | minor output: 30% Water Propolis | Normal/Damp: 3 water hygro | Diligent ♀ + Water 10%; alveary Normal/Normal: nothing; also biome: ocean |
| Abnormal | ExtraBees | D | F | minor output: 7.5% Quartz | Cold/Normal: 3 fans | Secluded ♀ + Ender 5%; alveary Normal/Normal: nothing |
| Acidic | ExtraBees | D | F | minor output: 16% Silky Propolis, ★ 12% Sulfur Dust | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Corrosive ♀ + Caustic 4%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Agrarian 📜 | Forestry | D | F | minor output: 28% Wheat | Normal/Normal: nothing | Farmerly ♀ + Industrious 6%; alveary Normal/Normal: nothing; also biome: plains |
| Aluminum | MagicBees | D | F | minor output: ★ 20% Aluminum Nugget | Normal/Normal: nothing | Industrious ♀ + Cultivated 10%; alveary Normal/Normal: nothing; also foundation: Block of Aluminum |
| Amber | ExtraBees | D | F | minor output: ★ 25% Orange Drop (dye) | Normal/Normal: nothing | Maroon ♀ + Saffron 5%; alveary Normal/Normal: nothing |
| Apatine | MagicBees | D | F | minor output: ★ 10% Nuggets | Normal/Normal: nothing | Rural ♀ + Cuprum 12%; alveary Normal/Normal: nothing; also foundation: Block of Apatite |
| Ardite | MagicBees | D | F | minor output: ★ 18% Ardite Nugget | Hot/Arid: 1 heater + 1 lava hygro | Industrious ♀ + Infernal 9%; alveary Normal/Normal: nothing; also foundation: Block of Ardite |
| Argentum | MagicBees | D | F | minor output: ★ 16% Silver Nugget | Normal/Normal: nothing | Imperial ♀ + Modest 8%; alveary Normal/Normal: nothing; also foundation: Block of Silver |
| Ashen | ExtraBees | D | F | minor output: ★ 25% Lightgray Drop (dye) | Normal/Normal: nothing | Slate ♀ + Bleached 5%; alveary Normal/Normal: nothing |
| Astral Silver | GT | D | F | minor output: 16% Silver Dust, ★ 2.5% Astral Silver Dust, ★ 1.25% Silver Dust | Normal/Normal: nothing | Silver ♀ + Iron 3%; alveary Cold/Normal: 3 fans; also foundation: Block of Astral Silver |
| Auric | MagicBees | D | F | minor output: ★ 16% Gold Nugget | Normal/Normal: nothing | Imperial ♀ + Plumbum 8%; alveary Normal/Normal: nothing; also foundation: Block of Gold |
| Aware 📜 | MagicBees | D | F | minor output: 1.8% Intellect Drop | Normal/Normal: nothing | Ethereal ♀ + Attuned 10%; alveary Normal/Normal: nothing |
| Azure | ExtraBees | D | F | minor output: ★ 25% Lightblue Drop (dye) | Normal/Normal: nothing | Prussian ♀ + Bleached 5%; alveary Normal/Normal: nothing |
| Batty 📜 | MagicBees | D | F | minor output: 2% Propolis, ★ 20% String, ★ 4% Gunpowder | Normal/Normal: nothing | Skulking ♀ + Windy 9%; alveary Normal/Normal: nothing |
| Bedrockium | GT | D | F | minor output: 10% Stone Dust, 4% Granite Black Dust, 4% Granite Red Dust, ★ 27.5% Be | Hot/Normal: 1 heater | Explosive ♀ + Diamond (GT) 2%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also foundation: Block of Bedrockium |
| Beefy | MagicBees | D | F | minor output: 5% Propolis, ★ 16.5% Leather, ★ 9% Nugget Beef | Normal/Normal: nothing | Common ♀ + Skulking 12%; alveary Normal/Normal: nothing; also biome: plains |
| Big Bad | MagicBees | D | F | minor output: 12% Beef, 12% Chicken, 3.6% Propolis, ★ 20% Melon | Normal/Normal: nothing | Skulking ♀ + Mysterious 7%; alveary Normal/Normal: nothing; also During the Full Moon |
| Bleached | ExtraBees | D | F | minor output: ★ 25% White Drop (dye) | Normal/Normal: nothing | Wintry ♀ + Valiant 5%; alveary Icy/Normal: 4 fans |
| Blossom | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 4% Mystical Petal (each of the 16 colours) | Normal/Normal: nothing | Botanic ♀ + Earthen 12%; alveary Normal/Normal: nothing |
| Blutonium | ExtraBees | D | F | minor output: ★ 0.25% Blutonium Dust | Normal/Normal: nothing | Cyanite ♀ + Yellorium 5%; alveary Normal/Normal: nothing |
| Boggy | Forestry | D | F | minor output: ★ 8% Peat | Normal/Damp: 3 water hygro | Marshy ♀ + Miry 9%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; princess (Normal/Damp) needs tolerance temperature up 1 |
| Botanic | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 1% Mystical Petal (each of the 16 colours) | Normal/Normal: nothing | hive species (no mutation) |
| Bovine | ExtraBees | D | F | minor output: 24% Wheat | Normal/Normal: nothing | Farmerly ♀ + Water 10%; alveary Normal/Normal: nothing |
| Brainy | MagicBees | D | F | minor output: 6% Rotten Flesh, 2% Propolis, ★ 2% Zombie Brain | Normal/Normal: nothing | Skulking ♀ + Pupil 9%; alveary Normal/Normal: nothing |
| Caffeinated | ExtraBees | D | F | minor output: 24% Wheat, ★ 6% Item Cofee Powder | Normal/Normal: nothing | Farmerly ♀ + Tropical 10%; alveary Normal/Normal: nothing |
| Catty | MagicBees | D | F | minor output: 5% Propolis, ★ 24% Fish | Hot/Normal: 1 heater | Poultry ♀ + Spidery 15%; alveary Normal/Normal: nothing; also biome: jungle |
| Caustic | ExtraBees | D | F | minor output: 20% Silky Propolis, ★ 2.25% Sulfur Dust | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Fiendish ♀ + Corrosive 8%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Chad | ExtraBees | D | F | minor output: 1x Cake, ★ 50% Pollen Fertile | Normal/Normal: nothing | Cultivated ♀ + Celebratory 5%; alveary Normal/Normal: nothing; also Occurs between February 29 and February 29., During the day., Inspired by , [§4§lR§c§lu§6§ln§e§la§2§lk§a§la§b§li§r, boubou_19§r, Alastors_Game§r, ,  BlueWeabo§r, Lewis_Saber§r, True_Aurastorm§r, ,  mitchej123§r, minecraft7771§r, _Timbo§r, ,  kuba6000§r, Alrightsc§r, YeetYeetDatBoi§r, ,  DreamMasterXXL§r, Colen§r, OrderedSet§r] |
| Cobalt | MagicBees | D | F | minor output: ★ 18% Cobalt Nugget | Hot/Arid: 1 heater + 1 lava hygro | Imperial ♀ + Infernal 11%; alveary Normal/Normal: nothing; also foundation: Block of Cobalt |
| Corroded | ExtraBees | D | F | minor output: ★ 6% Copper Dust | Normal/Normal: nothing | Wintry ♀ + Resilient 5%; alveary Icy/Normal: 4 fans |
| Corrosive | ExtraBees | D | F | minor output: 16% Silky Propolis | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Malicious ♀ + Viscous 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Creepy | ExtraBees | D | F | minor output: ★ 7.2% Gunpowder | Hot/Arid: 1 heater + 1 lava hygro | Modest ♀ + Desolate 15%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Crumbling | MagicBees | D | F | minor output: 9% Gunpowder, 7.5% Cocoa Beans, 4.5% Unstable Propolis | Hot/Arid: 1 heater + 1 lava hygro | Unusual ♀ + Mutable 9%; alveary Normal/Normal: nothing |
| Cuprum | MagicBees | D | F | minor output: ★ 20% Nuggets | Normal/Normal: nothing | Industrious ♀ + Meadows 12%; alveary Normal/Normal: nothing; also foundation: Copper Block |
| Cyanite | ExtraBees | D | F | minor output: ★ 0.25% Cyanite Dust | Normal/Normal: nothing | Nuclear ♀ + Yellorium 5%; alveary Normal/Normal: nothing |
| Darkened | ExtraBees | D | F | minor output: 7.5% Obsidian Dust | Hellish/Arid: 1 lava hygro + Nether stimulator | Shadowed ♀ + Rocky 8%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Decomposing | ExtraBees | D | F | minor output: ★ 8% Fertilizer Bio | Hot/Arid: 1 heater + 1 lava hygro | Marshy ♀ + Barren 15%; alveary Normal/Damp: 3 water hygro |
| Derpious | Gendustry | D | F | minor output: 15% Propolis | Normal/Normal: nothing | Marshy ♀ + Cultivated 10%; alveary Normal/Damp: 3 water hygro |
| Diamandi | MagicBees | D | F | minor output: ★ 6% Nuggets | Normal/Normal: nothing | Austere ♀ + Auric 7%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Diamond |
| Diamond | ExtraBees | D | F | minor output: ★ 1% Diamond Shard | Normal/Normal: nothing | Cultivated ♀ + Lapis (ExtraBees) 5%; alveary Normal/Normal: nothing |
| Doctoral | MagicBees | D | F | minor output: 1.32% Phased Pollen, ★ 7.8% Jelly Baby | Normal/Normal: nothing | Timely ♀ + Lordly 7%; alveary Normal/Normal: nothing |
| Dreaming | MagicBees | D | F | minor output: 9.6% Ink Sac | Normal/Normal: nothing | Windy ♀ + Somnolent 8%; alveary Normal/Normal: nothing; also time: night |
| Ebony | ExtraBees | D | F | minor output: ★ 25% Black Drop (dye) | Normal/Normal: nothing | Valiant ♀ + Rocky 5%; alveary Normal/Normal: nothing |
| Ecstatic | ExtraBees | D | F | minor output: 20% Redstone, ★ 6% Redstone | Normal/Normal: nothing | Excited ♀ + Energetic 8%; alveary Normal/Normal: nothing |
| Emerald | ExtraBees | D | F | minor output: ★ 4% Emerald Shard | Normal/Normal: nothing | Forest ♀ + Lapis (ExtraBees) 5%; alveary Normal/Normal: nothing |
| Energetic | ExtraBees | D | F | minor output: 12% Redstone | Normal/Normal: nothing | Diligent ♀ + Excited 8%; alveary Normal/Normal: nothing |
| Esmeraldi | MagicBees | D | F | minor output: ★ 4% Nuggets | Normal/Normal: nothing | Austere ♀ + Argentum 6%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Emerald |
| Excited 📜 | ExtraBees | D | F | minor output: 10% Redstone | Normal/Normal: nothing | Valiant ♀ + Cultivated 10%; alveary Normal/Normal: nothing |
| Farmed | ExtraBees | D | F | minor output: 24% Wheat | Normal/Normal: nothing | Farmerly ♀ + Meadows 10%; alveary Normal/Normal: nothing |
| Farmerly 📜 | Forestry | D | F | minor output: 21.6% Wheat | Normal/Normal: nothing | Rural ♀ + Unweary 10%; alveary Normal/Normal: nothing; also biome: plains |
| Fermented | ExtraBees | D | F | minor output: 24% Wheat | Normal/Normal: nothing | Farmerly ♀ + Meadows 10%; alveary Normal/Normal: nothing |
| Floral | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 16% Mystical Petal (each of the 16 colours) | Normal/Normal: nothing | Botanic ♀ + Blossom 8%; alveary Normal/Normal: nothing |
| Forlorn | MagicBees | D | F | minor output: 15% Pulsating Propolis | Cold/Normal: 3 fans | Nameless ♀ + Abandoned 6%; alveary Cold/Normal: 3 fans |
| Fossilised | ExtraBees | D | F | minor output: ★ 8% Coal Dust | Normal/Normal: nothing | Primeval ♀ + Growing 8%; alveary Normal/Normal: nothing |
| Fruity 📜 | ExtraBees | D | F | minor output: 15% Sugar | Normal/Normal: nothing | Sweetened ♀ + Thriving 5%; alveary Normal/Normal: nothing |
| Fuchsia | ExtraBees | D | F | minor output: ★ 25% Magenta Drop (dye) | Normal/Normal: nothing | Indigo ♀ + Lavender 5%; alveary Normal/Normal: nothing |
| Fungal | ExtraBees | D | F | minor output: ★ 15% Brown Mushroom Block, ★ 11.2% Red Mushroom Block | Normal/Normal: nothing | Boggy ♀ + Miry 8%; alveary Normal/Damp: 3 water hygro |
| Galvanized | ExtraBees | D | F | minor output: ★ 5% Zinc Dust | Normal/Normal: nothing | Wintry ♀ + Resilient 5%; alveary Icy/Normal: 4 fans |
| Glittering | ExtraBees | D | F | minor output: ★ 2% Gold Dust | Normal/Normal: nothing | Majestic ♀ + Lustered 2%; alveary Normal/Normal: nothing |
| Glutinous | ExtraBees | D | F | minor output: 20% Silky Propolis | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Exotic ♀ + Viscous 8%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Gnawing | ExtraBees | D | F | minor output: ★ 25% Sawdust Dust, ★ 25% sawdust | Hot/Arid: 1 heater + 1 lava hygro | Forest ♀ + Barren 15%; alveary Normal/Normal: nothing |
| Hazardous | ExtraBees | D | F | minor output: 12% Saltpeter Dust | Hot/Arid: 1 heater + 1 lava hygro | Austere ♀ + Desolate 5%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Indigo | ExtraBees | D | F | minor output: ★ 25% Purple Drop (dye) | Normal/Normal: nothing | Maroon ♀ + Prussian 5%; alveary Normal/Normal: nothing |
| Infectious | ExtraBees | D | F | minor output: 20% Silky Propolis | Normal/Normal: nothing | Tropical ♀ + Malicious 8%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Jaded | ExtraBees | D | F | minor output: ★ 20% Pollen, ★ 15% Purple Drop (dye) | Normal/Normal: nothing | Ender ♀ + Relic 2%; alveary Cold/Normal: 3 fans; also Inspired by [jadedcat§r] |
| Jaegermeister | GT | D | F | minor output: 1% Bpp Potions (CropsPlusPlus BppPotions@8) | Normal/Normal: nothing | Infinity Catalyst ♀ + Naquadria 5%; alveary Hellish/Damp: 1 heater + 3 water hygro + Nether stimulator; also foundation: SpaceTime Frame Box (TileEntity), dimension: Deep Dark |
| Lavender | ExtraBees | D | F | minor output: ★ 25% Pink Drop (dye) | Normal/Normal: nothing | Maroon ♀ + Bleached 5%; alveary Normal/Normal: nothing |
| Leaden | ExtraBees | D | F | minor output: ★ 5% Lead Dust | Normal/Normal: nothing | Meadows ♀ + Resilient 5%; alveary Normal/Normal: nothing |
| Lime | ExtraBees | D | F | minor output: ★ 25% Limegreen Drop (dye) | Normal/Normal: nothing | Natural ♀ + Bleached 5%; alveary Normal/Normal: nothing |
| Lordly | MagicBees | D | F | minor output: 1.05% Phased Pollen | Normal/Normal: nothing | Imperial ♀ + Timely 8%; alveary Normal/Normal: nothing |
| Lustered | ExtraBees | D | F | minor output: ★ 5% Nickel Dust | Normal/Normal: nothing | Marshy ♀ + Resilient 5%; alveary Normal/Damp: 3 water hygro |
| Malicious | ExtraBees | D | F | minor output: 20% Silky Propolis | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Sinister ♀ + Tropical 10%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Manyullyn | MagicBees | D | F | minor output: ★ 18% Manyullyn Nugget | Hot/Arid: 1 heater + 1 lava hygro | Ardite ♀ + Cobalt 9%; alveary Hot/Arid: 1 heater + 1 lava hygro; also foundation: Block of Manyullyn |
| Maroon | ExtraBees | D | F | minor output: ★ 25% Red Drop (dye) | Normal/Normal: nothing | Forest ♀ + Valiant 5%; alveary Normal/Normal: nothing |
| Merry | Forestry | D | F | minor output: 20% Ice Shard, 12% Snowball, 6% Crystalline Pollen Cluster | Icy/Normal: 4 fans | Wintry ♀ + Forest 10%; alveary Icy/Normal: 4 fans; also Occurs between December 21 and December 27. |
| Natural | ExtraBees | D | F | minor output: ★ 25% Green Drop (dye) | Normal/Normal: nothing | Tropical ♀ + Valiant 5%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Neighsayer | MagicBees | D | F | minor output: 5% Propolis, ★ 38% Apple, ★ 24% Leather | Normal/Normal: nothing | Beefy ♀ + Sheepish 12%; alveary Normal/Normal: nothing; also biome: plains |
| Nexus | MagicBees | D | F | minor output: 2.5% Intellect Drop, 0.66% Phased Pollen, ★ 2% Pollen | Normal/Normal: nothing | Rejuvenating ♀ + Empowering 10%; alveary Normal/Normal: nothing; also biome: magical, foundation: Aura Node |
| Plumbum | MagicBees | D | F | minor output: ★ 17% Lead Nugget | Normal/Normal: nothing | Stannum ♀ + Common 10%; alveary Normal/Normal: nothing; also foundation: Lead Block |
| Porcine | MagicBees | D | F | minor output: 2% Propolis, ★ 16.5% Carrot, ★ 9% Nugget Pork | Normal/Normal: nothing | Common ♀ + Skulking 12%; alveary Normal/Normal: nothing; also biome: mountain |
| Poultry | MagicBees | D | F | minor output: 4.6% Propolis, ★ 9% Nugget Chicken, ★ 8% Feather, ★ 8% Egg | Normal/Normal: nothing | Common ♀ + Skulking 12%; alveary Normal/Normal: nothing; also biome: forest |
| Prussian | ExtraBees | D | F | minor output: ★ 25% Blue Drop (dye) | Normal/Normal: nothing | Valiant ♀ + Water 5%; alveary Normal/Normal: nothing |
| Pupil | MagicBees | D | F | minor output: 1.14% Paper | Normal/Arid: 1 fan + 1 lava hygro | Monastic ♀ + Arcane 10%; alveary Normal/Normal: nothing |
| Pure | MagicBees | D | F | minor output: 1.6% Intellect Drop | Normal/Normal: nothing | Transmuting ♀ + Rejuvenating 8%; alveary Normal/Normal: nothing; also biome: magical, During the New Moon |
| Quantum | ExtraBees | D | F | minor output: 7.5% Quartz, ★ 3.75% Quartz, ★ 3.75% Ender Pearl Dust, ★ 3% Certus Qua | Normal/Normal: nothing | Spectral ♀ + Spatial 5%; alveary Cold/Normal: 3 fans |
| Ravening | MagicBees | D | F | minor output: 2.8% Intellect Drop, ★ 1.07% Phased Pollen | Normal/Normal: nothing | Big Bad ♀ + Vis 20%; alveary Normal/Normal: nothing |
| Resinous 📜 | ExtraBees | D | F | minor output: ★ 7.5% Sticky Resin | Normal/Normal: nothing | Miry ♀ + Primeval 8%; alveary Normal/Damp: 3 water hygro |
| Ripening | ExtraBees | D | F | minor output: 10% Sugar | Normal/Normal: nothing | Sweetened ♀ + Growing 5%; alveary Normal/Normal: nothing |
| River | ExtraBees | D | F | minor output: 30% Water Propolis, ★ 16% Clay Ball | Normal/Damp: 3 water hygro | Diligent ♀ + Water 10%; alveary Normal/Normal: nothing; also biome: river |
| Ruby | ExtraBees | D | F | minor output: ★ 3% Ruby Shard | Normal/Normal: nothing | Modest ♀ + Lapis (ExtraBees) 5%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Rusty | ExtraBees | D | F | minor output: ★ 5% Iron Dust | Normal/Normal: nothing | Meadows ♀ + Resilient 5%; alveary Normal/Normal: nothing |
| Saffron | ExtraBees | D | F | minor output: ★ 25% Yellow Drop (dye) | Normal/Normal: nothing | Meadows ♀ + Valiant 5%; alveary Normal/Normal: nothing |
| Sandwich 📜 | GT | D | F | minor output: ★ 5% Sliced Cucumber, ★ 5% Sliced Onion, ★ 5% Sliced Tomato, ★ 5% Slic | Normal/Normal: nothing | Agrarian ♀ + Batty 10%; alveary Normal/Normal: nothing |
| Sapphire | ExtraBees | D | F | minor output: ★ 3% Sapphire Shard | Normal/Normal: nothing | Water ♀ + Lapis (ExtraBees) 5%; alveary Normal/Normal: nothing |
| Savant | MagicBees | D | F | minor output: 2.28% Paper, ★ 5% Lore Fragment | Normal/Arid: 1 fan + 1 lava hygro | Pupil ♀ + Scholarly 6%; alveary Normal/Arid: 1 fan + 1 lava hygro |
| Scholarly | MagicBees | D | F | minor output: 1.43% Paper, ★ 2% Lore Fragment | Normal/Arid: 1 fan + 1 lava hygro | Arcane ♀ + Pupil 8%; alveary Normal/Normal: nothing |
| Scummy | Computronics | D | F | minor output: ★ 20% Scummy specialty (Computronics forestry part #0) | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Tipsy ♀ + Exotic 10%; alveary Icy/Normal: 4 fans; also time: night |
| Sepia | ExtraBees | D | F | minor output: ★ 25% Brown Drop (dye) | Normal/Normal: nothing | Marshy ♀ + Valiant 5%; alveary Normal/Damp: 3 water hygro |
| Shadowed | ExtraBees | D | F | minor output: 3.75% Obsidian Dust | Hellish/Arid: 1 lava hygro + Nether stimulator | Sinister ♀ + Rocky 10%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator |
| Sheepish | MagicBees | D | F | minor output: 5% Propolis, ★ 24% Wheat, ★ 16% Wool | Normal/Normal: nothing | Porcine ♀ + Skulking 13%; alveary Normal/Normal: nothing; also biome: plains |
| Shining | ExtraBees | D | F | minor output: ★ 2% Silver Dust | Normal/Normal: nothing | Majestic ♀ + Leaden 2%; alveary Normal/Normal: nothing |
| Skeletal | ExtraBees | D | F | minor output: ★ 8% Bone Meal | Hot/Arid: 1 heater + 1 lava hygro | Forest ♀ + Desolate 15%; alveary Normal/Normal: nothing |
| Skulking 📜 | MagicBees | D | F | minor output: 2% Propolis | Normal/Normal: nothing | Modest ♀ + Eldritch 12%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Slate | ExtraBees | D | F | minor output: ★ 25% Gray Drop (dye) | Normal/Normal: nothing | Ebony ♀ + Bleached 5%; alveary Normal/Normal: nothing |
| Somnolent | MagicBees | D | F | minor output: 4.8% Ink Sac | Normal/Normal: nothing | Rooted ♀ + Watery 16%; alveary Normal/Normal: nothing; also time: night |
| Spatial | ExtraBees | D | F | minor output: 7.5% Quartz, ★ 1.25% Quartz, ★ 1% Certus Quartz Dust | Cold/Normal: 3 fans | Hermitic ♀ + Abnormal 5%; alveary Normal/Normal: nothing |
| Stained | ExtraBees | D | F | minor output: 30% Water Propolis, ★ 10% Ink Sac | Normal/Damp: 3 water hygro | Ebony ♀ + Ocean 8%; alveary Normal/Normal: nothing |
| Stannum | MagicBees | D | F | minor output: ★ 20% Nuggets | Normal/Normal: nothing | Industrious ♀ + Forest 12%; alveary Normal/Normal: nothing; also foundation: Tin Block |
| Sticky | ExtraBees | D | F | minor output: 20% Silky Propolis, ★ 9% Slime Ball | Normal/Normal: nothing | Viscous ♀ + Glutinous 8%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Sugary | ExtraBees | D | F | minor output: 20% Sugar | Normal/Normal: nothing | Rural ♀ + Sweetened 15%; alveary Normal/Normal: nothing |
| Sweetened 📜 | ExtraBees | D | F | minor output: 10% Sugar | Normal/Normal: nothing | Valiant ♀ + Diligent 15%; alveary Normal/Normal: nothing |
| Tainted | GT | D | F | minor output: 30% Propolis, ★ 3% Item Resource (Thaumcraft ItemResource@11), ★ 3% It | Normal/Normal: nothing | Thaumium Dust ♀ + Thaumic Shards 7%; alveary Normal/Normal: nothing; also biome: Tainted Land |
| Tarnished | ExtraBees | D | F | minor output: ★ 6% Tin Dust | Normal/Normal: nothing | Tropical ♀ + Resilient 5%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Tarry | ExtraBees | D | F | minor output: 10% Coal Dust, ★ 4.9% Creosote Propolis | Normal/Normal: nothing | Distilled ♀ + Fossilised 8%; alveary Normal/Normal: nothing |
| Tea | GT | D | F | minor output: 10% Tea Leaf | Normal/Normal: nothing | Fertilizer ♀ + Ash 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Timely | MagicBees | D | F | minor output: 0.88% Phased Pollen | Normal/Normal: nothing | Imperial ♀ + Ethereal 8%; alveary Normal/Normal: nothing |
| Tipsy | Forestry | D | F | minor output: 20% Ice Shard, 12% Snowball, 6% Crystalline Pollen Cluster | Icy/Normal: 4 fans | Wintry ♀ + Meadows 10%; alveary Icy/Normal: 4 fans; also Occurs between December 27 and January 2. |
| Tricky | Forestry | D | F | minor output: 15% Cookie, ★ 2% Skeleton Skull, ★ 2% Zombie Head, ★ 2% Player Head, ★ | Normal/Normal: nothing | Sinister ♀ + Common 10%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also Occurs between October 15 and November 3. |
| Turquoise | ExtraBees | D | F | minor output: ★ 25% Cyan Drop (dye) | Normal/Normal: nothing | Natural ♀ + Prussian 5%; alveary Normal/Normal: nothing |
| Valuable | ExtraBees | D | F | minor output: ★ 1% Platinum Dust | Normal/Normal: nothing | Glittering ♀ + Shining 2%; alveary Normal/Normal: nothing |
| Virulent | ExtraBees | D | F | minor output: 20% Silky Propolis | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Malicious ♀ + Infectious 8%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Viscous | ExtraBees | D | F | minor output: 20% Silky Propolis | Warm/Damp: 2 heaters + 1 fan + 3 water hygro | Exotic ♀ + Water 10%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro |
| Walrus | GT | D | F | minor output: 1x Walrus (AE2FluidCraft walrus) | Normal/Damp: 3 water hygro | Watery ♀ + Catty 22.5%; alveary Normal/Normal: nothing |
| Wispy | MagicBees | D | F | minor output: 17.6% Silky Propolis, ★ 4% Crafting Resource | Normal/Normal: nothing | Ethereal ♀ + Ghastly 9%; alveary Normal/Normal: nothing; also Occurs between the Waning Crescent and Waxing Crescent |
| Yellorium | ExtraBees | D | F | minor output: ★ 0.5% Yellorium Dust | Normal/Normal: nothing | Frugal ♀ + Nuclear 5%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Forest 📜 | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more | Normal/Normal: nothing | hive species (no mutation) |
| Modest | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more | Hot/Arid: 1 heater + 1 lava hygro | hive species (no mutation) |
| Meadows 📜 | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more | Normal/Normal: nothing | hive species (no mutation) |
| Unusual | MagicBees | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more | Normal/Normal: nothing | hive species (no mutation) |
| D-O-B 📜 | GT | F | C | no useful output; leads to Infinity, Infinity Catalyst | Normal/Normal: nothing | Naquadah ♀ + Thaumic Shards 2%; alveary Icy/Arid: 5 fans + 1 lava hygro; also foundation: Advanced Solar Panel II, biome: END Biome |
| Marshy | Forestry | F | C | no useful output; leads to Oil | Normal/Damp: 3 water hygro | hive species (no mutation) |

## F tier (25 bees)

| Bee | Mod | Product | Parent | Why | Works in (alveary) | Breed (cheapest recipe, alveary) |
|---|---|---|---|---|---|---|
| Infernal | MagicBees | F | D | no useful output; leads to Drake, Wither | Hellish/Arid: 1 lava hygro + Nether stimulator | hive species (no mutation) |
| Hateful 📜 | MagicBees | F | D | no useful output; leads to Drake, Wither | Hellish/Arid: 1 lava hygro + Nether stimulator | Infernal ♀ + Eldritch 9%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Spiteful 📜 | MagicBees | F | D | no useful output; leads to Drake, Wither | Hellish/Arid: 1 lava hygro + Nether stimulator | Infernal ♀ + Hateful 7%; alveary Hellish/Arid: 1 lava hygro + Nether stimulator; also biome: nether |
| Attuned | MagicBees | F | D | no useful output; leads to Drake | Normal/Normal: nothing | hive species (no mutation) |
| Ancient 📜 | ExtraBees | F | D | no useful output; leads to Refined | Normal/Normal: nothing | Noble ♀ + Diligent 10%; alveary Normal/Normal: nothing |
| Distilled 📜 | ExtraBees | F | D | no useful output; leads to Refined | Normal/Normal: nothing | Industrious ♀ + Oily 8%; alveary Normal/Normal: nothing |
| Primeval 📜 | ExtraBees | F | D | no useful output; leads to Refined | Normal/Normal: nothing | Secluded ♀ + Ancient 8%; alveary Normal/Normal: nothing |
| Celebratory 📜 | ExtraBees | F | F | no useful output | Icy/Normal: 4 fans | Austere ♀ + Excited 5%; alveary Hot/Arid: 1 heater + 1 lava hygro |
| Damp | ExtraBees | F | F | no useful output | Normal/Damp: 3 water hygro | Miry ♀ + Water 10%; alveary Normal/Damp: 3 water hygro |
| Growing 📜 | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Forest ♀ + Diligent 10%; alveary Normal/Normal: nothing |
| Invisible | MagicBees | F | F | no useful output | Normal/Normal: nothing | Mystical ♀ + Mutable 15%; alveary Normal/Normal: nothing |
| Miry 📜 | Forestry | F | F | no useful output | Normal/Damp: 3 water hygro | Marshy ♀ + Noble 15%; alveary Warm/Damp: 2 heaters + 1 fan + 3 water hygro; princess (Normal/Damp) needs tolerance temperature up 1 |
| Mystical | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Noble ♀ + Monastic 5%; alveary Normal/Normal: nothing |
| Nuclear | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Unstable (ExtraBees) ♀ + Leaden 5%; alveary Normal/Normal: nothing |
| Prehistoric | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Primeval ♀ + Ancient 8%; alveary Normal/Normal: nothing |
| Relic | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Imperial ♀ + Prehistoric 8%; alveary Normal/Normal: nothing |
| Resilient | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Industrious ♀ + Robust 6%; alveary Normal/Normal: nothing |
| Robust | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Unweary ♀ + Tolerant 10%; alveary Normal/Normal: nothing |
| Rocky | ExtraBees | F | F | no useful output | Normal/Normal: nothing | hive species (no mutation) |
| Rooted | MagicBees | F | F | no useful output | Normal/Normal: nothing | Eldritch ♀ + Forest 15%; alveary Normal/Normal: nothing; also foundation: Livingwood |
| Sodden | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Boggy ♀ + Damp 8%; alveary Normal/Damp: 3 water hygro |
| Sorcerous | MagicBees | F | F | no useful output | Hot/Arid: 1 heater + 1 lava hygro | hive species (no mutation) |
| Thriving 📜 | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Unweary ♀ + Growing 10%; alveary Normal/Normal: nothing |
| Tolerant | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Diligent ♀ + Rocky 12%; alveary Normal/Normal: nothing |
| Unstable | ExtraBees | F | F | no useful output | Normal/Normal: nothing | Prehistoric ♀ + Resilient 5%; alveary Normal/Normal: nothing |

