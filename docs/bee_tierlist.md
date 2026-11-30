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

## S tier (22 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Platinum 📜 | GT | S | A | platinum nuggets + molten platinum; platline QFT skip; leads to Americium, Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium +9 more |
| Iridium 📜 | GT | S | B | iridium nuggets/molten + osmium; platline QFT skip; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Trinium +1 more |
| Lutetium 📜 | GT | S | B | lutetium for ZPM; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium |
| Americium 📜 | GT | S | B | americium without fusion; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium |
| Naquadria 📜 | GT | S | B | naquadria ore line without the naquadria chain's ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Neutronium |
| Trinium | GT | S | C | 75% purified crushed trinium + quantium; leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Neutronium 📜 | GT | S | C | neutronium nuggets + molten neutronium; Advanced Mutatron; leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Cosmic Neutronium | GT | S | C | Plasma Forge: comb + copper -> molten cosmic neutronium; leads to Infinity, Infinity Catalyst |
| Infinity Catalyst | GT | S | C | infinity catalyst dust; leads to Infinity |
| Osmium 📜 | GT | S | D | osmium nuggets/molten + iridium; platline QFT skip; leads to Indium |
| Salis Mundus 📜 | GT | S | D | salis mundus on tap; leads to Xenon |
| Nether Shard 📜 | GT | S | D | Ichor: nether shards; leads to Ender Shard |
| Oil 📜 | GT | S | D | 4.5 oil berries + 75% oil drop per cycle: the classic GTNH oil/power bee |
| Ender Shard 📜 | GT | S | F | Ichor: ender shards |
| Essentia 📜 | MagicBees | S | F | liquid essentia via Apimancer's Drainer: any aspect on tap |
| Europium | GT | S | F | europium (LuV+ plasma chem) |
| Indium 📜 | GT | S | F | triples indium output (LuV/IV); several Indium lines |
| Infinity | GT | S | F | Plasma Forge: comb -> molten infinity |
| Xenon | GT | S | F | xenon gas (void miners, boosts) |
| Titanium 📜 | GT | A | S | titanium ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more |
| Chrome 📜 | GT | A | A | chrome ore + magnesium; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +13 more |
| Tungsten 📜 | GT | A | A | tungsten ore (pure tungsten, not tungstate); leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +4 more |

## A tier (49 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Uranium 📜 | GT | A | B | uranium ore (+ climate modules with Iridium); leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +4 more |
| Thaumium Dust 📜 | GT | A | B | thaumium dust in bulk; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +1 more |
| Thorium 📜 | GT | A | B | 75% purified crushed thorium per cycle; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium |
| Plutonium 📜 | GT | A | B | plutonium ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah |
| Thaumic Shards 📜 | GT | A | B | thaumium dust + every shard propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon |
| Air | GT | A | B | 30% infused air shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Fire, Order +1 more |
| Fire | GT | A | C | 30% infused fire shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Order, Water |
| Water | GT | A | C | 30% infused water shard; leads to Ender Shard, Nether Shard, Chaos, Earth, Order |
| Earth | GT | A | C | 30% infused earth shard; leads to Ender Shard, Nether Shard, Chaos, Order |
| Naquadah 📜 | GT | A | C | naquadah ore (and the Mutatron recipe); leads to Infinity, Infinity Catalyst |
| Order | GT | A | C | 30% infused order shard; leads to Ender Shard, Nether Shard, Chaos |
| Chaos | GT | A | C | 30% infused entropy shard; leads to Ender Shard, Nether Shard |
| Wither 📜 | GT | A | D | nether star dust + wither skull chips; leads to Drake |
| Salt | GT | A | D | 2.1x salt + rock salt + saltpeter + borax |
| Drake | GT | A | F | draconium + awakened draconium ore |
| Lapotron 📜 | GT | A | F | lapotron dust + lapis + energium |
| Pyrotheum 📜 | GT | A | F | pyrotheum (Volcanus) + energium |
| Refined 📜 | ExtraBees | A | F | the best oil-propolis bee in an alveary; some diesel |
| Sunnarium 📜 | GT | A | F | sunnarium dust + glowstone |
| Industrious 📜 | Forestry | B | S | pollen clusters + fast pollination; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more |
| Imperial 📜 | Forestry | B | S | royal jelly: alvearies; trait: regeneration effect, royal jelly; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Redstone 📜 | GT | B | S | redstone ore + rare earth; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +18 more |
| Zinc 📜 | GT | B | S | zinc ore + gallium; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Aluminium 📜 | GT | B | S | aluminium ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Diamond 📜 | GT | B | S | diamond ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more |
| Ruby 📜 | GT | B | S | ruby ore (early chrome); leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more |
| Demonic 📜 | Forestry | C | S | glowstone + phosphor; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more |
| Austere 📜 | Forestry | C | S | 45% gunpowder; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more |
| Copper 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +18 more |
| Coal 📜 | GT | C | S | coal / lignite; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more |
| Tin 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Iron 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Nickel 📜 | GT | C | S | ore-line metal; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +17 more |
| Lapis 📜 | GT | C | S | gem ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more |
| Certus 📜 | GT | C | S | gem ore; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more |
| Diligent 📜 | Forestry | D | S | minor output: 20% Propolis; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more |
| Unweary 📜 | Forestry | D | S | minor output: 30% Propolis; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more |
| Sinister 📜 | Forestry | D | S | minor output: 63% Phosphor; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +25 more |
| Clay 📜 | GT | D | S | minor output: 15% Clay Ball, ★ 5% Mudball (BiomesOPlenty mudball); leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more |
| Fiendish 📜 | Forestry | D | S | minor output: 77% Phosphor, 15% Ash; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more |
| Peat 📜 | GT | D | S | minor output: 27% Lignite, ★ 15% Peat, ★ 5% Mulch; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more |
| Rural 📜 | Forestry | D | S | minor output: 16% Wheat; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more |
| Secluded 📜 | Forestry | D | S | minor output: ★ 6% Quartz; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more |
| Hermitic 📜 | Forestry | D | S | minor output: ★ 6% Quartz; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +14 more |
| Common 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more |
| Cultivated 📜 | Forestry | F | S | no useful output; trait: shortest lifespan (fast crossing princesses); leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more |
| Noble 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +22 more |
| Majestic 📜 | Forestry | F | S | no useful output; trait: fertility 4; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +21 more |
| Frugal 📜 | Forestry | F | S | no useful output; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more |

## B tier (54 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Emerald 📜 | GT | B | B | emerald ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah +1 more |
| Desh | GT | B | B | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Ledox | GT | B | B | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Enderium 📜 | GT | B | B | enderium dusts; trait: blinding speed |
| Oriharukon | GT | B | C | space-ore purified crushed; leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Helium 📜 | GT | B | C | helium gas; leads to Europium, Xenon |
| Naga 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon |
| Lich 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon |
| Hydra 📜 | GT | B | C | Twilight boss drops without the boss; leads to Xenon |
| Rare Earth | GT | B | D | rare earth dusts; leads to Europium |
| Sticky Resin 📜 | GT | B | D | sticky resin without treetaps (early rubber); leads to Oil |
| Ur Ghast 📜 | GT | B | D | Twilight boss drops without the boss; leads to Xenon |
| Neodymium | GT | B | D | rare earth dusts; leads to Europium |
| Snow Queen 📜 | GT | B | D | Twilight boss drops without the boss; leads to Xenon |
| Draconic 📜 | MagicBees | B | D | dragon dust (dragon egg); leads to Drake, Wither |
| Energy 📜 | GT | B | D | energium + redstone; leads to Lapotron, Pyrotheum |
| Empowering 📜 | MagicBees | B | D | node power; leads to Drake |
| Shadow Metal | GT | B | D | shadow metal dusts; leads to Drake |
| Mithril | GT | B | D | space-ore purified crushed |
| Mysterious Crystal | GT | B | D | mysterious crystal dust |
| Silver 📜 | GT | B | D | silver (electrum at HV) |
| Black Plutonium | GT | B | F | space-ore purified crushed |
| Callisto Ice | GT | B | F | space-ore purified crushed |
| Cryotheum | GT | B | F | cryotheum + blizz |
| Dragonblood 📜 | GT++ | B | F | molten dragonblood (Hypogen) via DEFC |
| Electrotine | GT | B | F | electrotine (redstone) ore |
| Explosive 📜 | GT | B | F | industrial TNT (implosion compressor) |
| Fluix 📜 | GT | B | F | fluix dust/crystal |
| Fluix | MagicBees | B | F | fluix dust/crystal |
| Force | GT++ | B | F | GT++ salts + saltpeter |
| Infused Gold | GT | B | F | infused gold |
| Kevlar | GT | B | F | kevlar nuggets; UIV QFT kevlar |
| Lithium | GT | B | F | lithium ore + salts |
| Meteoric Iron | GT | B | F | space-ore purified crushed |
| Mica | GT | B | F | 50% mica dust |
| Mytryl | GT | B | F | space-ore purified crushed |
| Netherite | GT | B | F | netherite (ZPM EBF line) |
| Phosphorus | GT | B | F | 70% tricalcium phosphate + phosphorus |
| Quantium | GT | B | F | space-ore purified crushed |
| Quicksilver | GT | B | F | quicksilver nuggets |
| Sulfur | GT | B | F | 70% sulfur + pyrite/firestone ore |
| Unknown Liquid | GT | B | F | unknown water (bio) |
| Vibrant Alloy 📜 | GT | B | F | vibrant alloy dust |
| Arcane 📜 | MagicBees | C | A | enchanted drops (aromatic lumps); leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Manganese 📜 | GT | C | A | ore-line metal; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more |
| Supernatural 📜 | MagicBees | D | A | minor output: ★ 8% Unusual Pollen; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Heroic 📜 | Forestry | D | A | minor output: 20% Cocoa Beans; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more |
| Machinist | GT | D | A | minor output: 2% Royal Jelly (Forestry royalJelly), 2% Pollen (Forestry pollen), 1% ; trait: speed donor (fastest-production template) |
| Eldritch 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Charmed 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Enchanted 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Esoteric 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Ethereal 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| Mysterious 📜 | MagicBees | F | A | no useful output; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |

## C tier (129 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Ignis 📜 | MagicBees | C | B | aspect propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more |
| Edenic 📜 | Forestry | C | B | silk wisps (silky propolis); leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more |
| Exotic 📜 | Forestry | C | B | silk wisps (silky propolis); leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more |
| Lead 📜 | GT | C | B | ore-line metal; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Trinium, Sunnarium |
| Olivine 📜 | GT | C | B | gem ore; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Naquadria, Neutronium, Naquadah +1 more |
| Aqua 📜 | MagicBees | C | B | aspect propolis; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Thaumic Shards |
| Mars | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Moon | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Jupiter | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Callisto | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Enceladus | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Saturn | GT | C | B | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Tropical | Forestry | C | C | silk wisps (silky propolis); trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +25 more |
| Oberon | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Steel 📜 | GT | C | C | ore-line metal; leads to Ender Shard, Europium, Xenon |
| Uranus | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| End Dust 📜 | GT | C | C | end dust / endergoo; leads to Ender Shard, Europium, Xenon |
| Neptune | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Pluto | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Stainless Steel 📜 | GT | C | C | ore-line metal; leads to Ender Shard, Europium, Xenon |
| Barnarda | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| BarnardaF | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| MakeMake | GT | C | C | planet stone dusts (space ores); leads to Cosmic Neutronium, Infinity, Infinity Catalyst |
| Chaotic 📜 | MagicBees | C | C | aspect propolis; leads to Essentia (MagicBees), Drake |
| Arcane Shard | GT | C | C | end dust / endergoo; leads to Europium |
| Dragon Essence | GT | C | C | dragon dust + nether star bits; leads to Europium |
| Ectoplasma | GT | C | C | end dust / endergoo; leads to Europium |
| Ordered 📜 | MagicBees | C | C | aspect propolis; leads to Essentia (MagicBees), Drake |
| Fluorine | GT | C | C | noble gases; leads to Europium |
| Hydrogen | GT | C | C | noble gases; leads to Europium |
| Nitrogen | GT | C | C | noble gases; leads to Europium |
| Oxygen | GT | C | C | noble gases; leads to Europium |
| Slimeball 📜 | GT | C | C | slime balls + strange food; leads to Oil |
| Fertilizer 📜 | GT | C | C | fertilizer; trait: fastest production, faster pollination |
| Argon | GT | C | D | noble gases; leads to Xenon |
| Krypton | GT | C | D | noble gases; leads to Xenon |
| Neon | GT | C | D | noble gases; leads to Xenon |
| Gold 📜 | GT | C | D | ore-line metal; leads to Sunnarium |
| Withering 📜 | MagicBees | C | D | wither skull chips; leads to Drake, Wither |
| Glowstone 📜 | GT | C | D | glowstone dust; leads to Sunnarium |
| Io | GT | C | D | planet stone dusts (space ores) |
| Silicon | MagicBees | C | D | silicon dust |
| Skystone | MagicBees | C | D | skystone |
| Apatite 📜 | GT | C | D | gem ore |
| Coolant | GT | C | D | coolant drop |
| Energetic Alloy 📜 | GT | C | D | EnderIO/alloy dusts |
| Firestone 📜 | GT | C | D | gem ore |
| Haume | GT | C | D | planet stone dusts (space ores) |
| Red Alloy 📜 | GT | C | D | EnderIO/alloy dusts |
| Redstone Alloy 📜 | GT | C | D | EnderIO/alloy dusts |
| Venus | GT | C | D | planet stone dusts (space ores) |
| Abyssal | ExtraBees | C | F | obsidian dust |
| Aer 📜 | MagicBees | C | F | aspect propolis |
| Amber | GT | C | F | gem ore |
| Arsenic 📜 | GT | C | F | ore-line metal |
| BarnardaC | GT | C | F | planet stone dusts (space ores) |
| BarnardaE | GT | C | F | planet stone dusts (space ores) |
| Black | Gendustry | C | F | dye drops |
| Blue 📜 | Gendustry | C | F | dye drops |
| Brown | Gendustry | C | F | dye drops |
| Caelestis | GT | C | F | lapis caelestis |
| Centauri | GT | C | F | planet stone dusts (space ores) |
| Ceres | GT | C | F | planet stone dusts (space ores) |
| Conductive Iron | GT | C | F | EnderIO/alloy dusts |
| Cryolite | GT | C | F | ore-line metal |
| Cyan | Gendustry | C | F | dye drops |
| Dark Steel | GT | C | F | EnderIO/alloy dusts |
| Deimos | GT | C | F | planet stone dusts (space ores) |
| Elastic 📜 | ExtraBees | C | F | rubber bars |
| Electrical Steel | GT | C | F | EnderIO/alloy dusts |
| Enderman Head | GT | C | F | end dust / endergoo |
| Endium | GT | C | F | end dust / endergoo |
| Europa | GT | C | F | planet stone dusts (space ores) |
| Fire Essence | GT | C | F | end dust / endergoo |
| Ganymed | GT | C | F | planet stone dusts (space ores) |
| Ghastly 📜 | MagicBees | C | F | ghast tears |
| Glowering | ExtraBees | C | F | glowstone dust |
| Gray | Gendustry | C | F | dye drops |
| Green | Gendustry | C | F | dye drops |
| Lapis | ExtraBees | C | F | lapis lazuli |
| Leporine | Forestry | C | F | silk wisps (silky propolis) |
| Light Blue | Gendustry | C | F | dye drops |
| Light Gray | Gendustry | C | F | dye drops |
| Lime | Gendustry | C | F | dye drops |
| Magenta 📜 | Gendustry | C | F | dye drops |
| Mercury | GT | C | F | planet stone dusts (space ores) |
| Miranda | GT | C | F | planet stone dusts (space ores) |
| Orange | Gendustry | C | F | dye drops |
| Phobos | GT | C | F | planet stone dusts (space ores) |
| Pink 📜 | Gendustry | C | F | dye drops |
| Prismatic | GT | C | F | prismarine shards (LuV) |
| Proteus | GT | C | F | planet stone dusts (space ores) |
| Pulsating Iron | GT | C | F | EnderIO/alloy dusts |
| Purple | Gendustry | C | F | dye drops |
| Red 📜 | Gendustry | C | F | dye drops |
| Red Garnet | GT | C | F | gem ore |
| Rune | GT | C | F | rune fragments |
| Sapphire | GT | C | F | gem ore |
| Seaweed | GT | C | F | planet stone dusts (space ores) |
| Silverfish | GT | C | F | end dust / endergoo |
| Smouldering 📜 | MagicBees | C | F | blaze rods |
| Solum 📜 | MagicBees | C | F | aspect propolis |
| Soul 📜 | MagicBees | C | F | soul combs (soul wax frames) |
| Spirit 📜 | MagicBees | C | F | soul combs (soul wax frames) |
| Stardust | GT | C | F | end dust / endergoo |
| TCeti | GT | C | F | planet stone dusts (space ores) |
| TCetiE | GT | C | F | planet stone dusts (space ores) |
| Titan | GT | C | F | planet stone dusts (space ores) |
| Triton | GT | C | F | planet stone dusts (space ores) |
| Unstable | GT | C | F | unstable ingots |
| Vega | GT | C | F | planet stone dusts (space ores) |
| VegaB | GT | C | F | planet stone dusts (space ores) |
| White 📜 | Gendustry | C | F | dye drops |
| Yellow | Gendustry | C | F | dye drops |
| Yellow Garnet | GT | C | F | gem ore |
| aCentauri | GT | C | F | planet stone dusts (space ores) |
| Avenging 📜 | Forestry | D | B | minor output: 0.044% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more |
| Vengeful 📜 | Forestry | D | B | minor output: 0.044% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more |
| Vindictive 📜 | Forestry | D | B | minor output: 0.028% Iridium Dust; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Naquadria +5 more |
| Firey 📜 | MagicBees | D | B | minor output: 15% Blaze Powder; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Drake +2 more |
| Decaying 📜 | ExtraBees | D | B | minor output: ★ 8% Rotten Flesh; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium |
| Watery 📜 | MagicBees | D | B | minor output: 15% Ink Sac, ★ 2.5% Ice; leads to Europium, Infinity, Infinity Catalyst, Salis Mundus, Xenon, Thaumic Shards |
| Space 📜 | GT | D | B | minor output: 0.3% Oxygen Drop, 0.1% Coin Space; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Frigid | ExtraBees | D | B | minor output: 10% Snowball, 5% Crystalline Pollen Cluster; leads to Cosmic Neutronium, Infinity, Infinity Catalyst, Trinium |
| Windy 📜 | MagicBees | D | B | minor output: 15% Feather; leads to Ender Shard, Nether Shard, Air, Chaos, Earth, Fire +2 more |
| Arid 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium |
| Barren 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium |
| Desolate 📜 | ExtraBees | F | B | no useful output; leads to Americium, Cosmic Neutronium, Infinity, Infinity Catalyst, Lutetium, Neutronium |
| Blooming 📜 | ExtraBees | F | B | no useful output; trait: fastest pollination |

## D tier (162 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Wintry | Forestry | D | C | minor output: 12% Snowball, 6% Crystalline Pollen Cluster; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more |
| Monastic 📜 | Forestry | D | C | minor output: 24% Wheat, ★ 3% Quartz; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +15 more |
| Steadfast | Forestry | D | C | minor output: 10% Cocoa Beans; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more |
| Valiant | Forestry | D | C | minor output: 15% Cocoa Beans, ★ 15% Sugar; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Indium, Infinity, Infinity Catalyst, Iridium, Naquadria +5 more |
| Ender | Forestry | D | C | minor output: 30% Pulsating Propolis; trait: base species (hive), in most trees but never the bottleneck; leads to Cosmic Neutronium, Ender Shard, Europium, Infinity, Infinity Catalyst, Naquadria +4 more |
| Embittered | ExtraBees | D | C | minor output: 35% Phosphor; leads to Lapotron, Pyrotheum |
| Furious 📜 | ExtraBees | D | C | minor output: 35% Phosphor; leads to Lapotron, Pyrotheum |
| Volcanic 📜 | ExtraBees | D | C | minor output: 35% Phosphor, ★ 10% Blaze Powder; leads to Lapotron, Pyrotheum |
| Ash 📜 | GT | D | C | minor output: ★ 7.5% Dark Ash Dust, ★ 7.5% Ash Dust; trait: large territory |
| Spidery 📜 | MagicBees | D | C | minor output: 8% String, 2.6% Propolis, ★ 8% Spider Eye; trait: large territory |
| Abandoned 📜 | MagicBees | D | D | minor output: 12% Pulsating Propolis; leads to Drake, Wither |
| Nameless 📜 | MagicBees | D | D | minor output: 9.5% Pulsating Propolis; leads to Drake, Wither |
| Oblivion | MagicBees | D | D | minor output: 7% Pulsating Propolis; leads to Drake, Wither |
| Ferrous | MagicBees | D | D | minor output: ★ 18% Nuggets; leads to Drake |
| Rejuvenating 📜 | MagicBees | D | D | minor output: 1.8% Intellect Drop; leads to Drake |
| Vis 📜 | MagicBees | D | D | minor output: 1% Intellect Drop; leads to Drake |
| Flux | MagicBees | D | D | minor output: 21.3% Crafting Resource, 1.8% Intellect Drop; leads to Drake |
| Mutable | MagicBees | D | D | minor output: 1.5% Unstable Propolis; leads to Drake |
| Transmuting | MagicBees | D | D | minor output: 7% Phosphor, 4.5% Unstable Propolis, 4% Silky Propolis; leads to Drake |
| Void | MagicBees | D | D | minor output: ★ 15.5% Nugget Metal; leads to Drake |
| Essentia | GT | D | D | minor output: 20% Skull Chip; leads to Drake |
| Oily 📜 | ExtraBees | D | D | minor output: ★ 3% Oil Propolis; leads to Refined |
| Thauminite | GT | D | D | minor output: 16% Order Propolis, 12% Redstone, ★ 2.5% Resource (ThaumicBases resour; leads to Drake |
| Earthen 📜 | MagicBees | D | D | minor output: 15% Clay Ball |
| Phantasmal 📜 | Forestry | D | D | minor output: 40% Pulsating Propolis |
| Spectral 📜 | Forestry | D | D | minor output: 50% Pulsating Propolis |
| Absolute | ExtraBees | D | D | minor output: 8% Snowball, 4% Crystalline Pollen Cluster |
| Certus | MagicBees | D | D | minor output: ★ 8% crystal Certus Quartz |
| Glacial | Forestry | D | D | minor output: 40% Ice Shard, 8% Snowball, 4% Crystalline Pollen Cluster |
| Icy | Forestry | D | D | minor output: 20% Ice Shard, 8% Snowball, 4% Crystalline Pollen Cluster |
| Ocean 📜 | ExtraBees | D | D | minor output: 30% Water Propolis |
| Abnormal | ExtraBees | D | F | minor output: 7.5% Quartz |
| Acidic | ExtraBees | D | F | minor output: 16% Silky Propolis, ★ 12% Sulfur Dust |
| Agrarian 📜 | Forestry | D | F | minor output: 28% Wheat |
| Aluminum | MagicBees | D | F | minor output: ★ 20% Aluminum Nugget |
| Amber | ExtraBees | D | F | minor output: ★ 25% Orange Drop (dye) |
| Apatine | MagicBees | D | F | minor output: ★ 10% Nuggets |
| Ardite | MagicBees | D | F | minor output: ★ 18% Ardite Nugget |
| Argentum | MagicBees | D | F | minor output: ★ 16% Silver Nugget |
| Ashen | ExtraBees | D | F | minor output: ★ 25% Lightgray Drop (dye) |
| Astral Silver | GT | D | F | minor output: 16% Silver Dust, ★ 2.5% Astral Silver Dust, ★ 1.25% Silver Dust |
| Auric | MagicBees | D | F | minor output: ★ 16% Gold Nugget |
| Aware 📜 | MagicBees | D | F | minor output: 1.8% Intellect Drop |
| Azure | ExtraBees | D | F | minor output: ★ 25% Lightblue Drop (dye) |
| Batty 📜 | MagicBees | D | F | minor output: 2% Propolis, ★ 20% String, ★ 4% Gunpowder |
| Bedrockium | GT | D | F | minor output: 10% Stone Dust, 4% Granite Black Dust, 4% Granite Red Dust, ★ 27.5% Be |
| Beefy | MagicBees | D | F | minor output: 5% Propolis, ★ 16.5% Leather, ★ 9% Nugget Beef |
| Big Bad | MagicBees | D | F | minor output: 12% Beef, 12% Chicken, 3.6% Propolis, ★ 20% Melon |
| Bleached | ExtraBees | D | F | minor output: ★ 25% White Drop (dye) |
| Blossom | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 4% Mystical Petal (each of the 16 colours) |
| Blutonium | ExtraBees | D | F | minor output: ★ 0.25% Blutonium Dust |
| Boggy | Forestry | D | F | minor output: ★ 8% Peat |
| Botanic | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 1% Mystical Petal (each of the 16 colours) |
| Bovine | ExtraBees | D | F | minor output: 24% Wheat |
| Brainy | MagicBees | D | F | minor output: 6% Rotten Flesh, 2% Propolis, ★ 2% Zombie Brain |
| Caffeinated | ExtraBees | D | F | minor output: 24% Wheat, ★ 6% Item Cofee Powder |
| Catty | MagicBees | D | F | minor output: 5% Propolis, ★ 24% Fish |
| Caustic | ExtraBees | D | F | minor output: 20% Silky Propolis, ★ 2.25% Sulfur Dust |
| Chad | ExtraBees | D | F | minor output: 1x Cake, ★ 50% Pollen Fertile |
| Cobalt | MagicBees | D | F | minor output: ★ 18% Cobalt Nugget |
| Corroded | ExtraBees | D | F | minor output: ★ 6% Copper Dust |
| Corrosive | ExtraBees | D | F | minor output: 16% Silky Propolis |
| Creepy | ExtraBees | D | F | minor output: ★ 7.2% Gunpowder |
| Crumbling | MagicBees | D | F | minor output: 9% Gunpowder, 7.5% Cocoa Beans, 4.5% Unstable Propolis |
| Cuprum | MagicBees | D | F | minor output: ★ 20% Nuggets |
| Cyanite | ExtraBees | D | F | minor output: ★ 0.25% Cyanite Dust |
| Darkened | ExtraBees | D | F | minor output: 7.5% Obsidian Dust |
| Decomposing | ExtraBees | D | F | minor output: ★ 8% Fertilizer Bio |
| Derpious | Gendustry | D | F | minor output: 15% Propolis |
| Diamandi | MagicBees | D | F | minor output: ★ 6% Nuggets |
| Diamond | ExtraBees | D | F | minor output: ★ 1% Diamond Shard |
| Doctoral | MagicBees | D | F | minor output: 1.32% Phased Pollen, ★ 7.8% Jelly Baby |
| Dreaming | MagicBees | D | F | minor output: 9.6% Ink Sac |
| Ebony | ExtraBees | D | F | minor output: ★ 25% Black Drop (dye) |
| Ecstatic | ExtraBees | D | F | minor output: 20% Redstone, ★ 6% Redstone |
| Emerald | ExtraBees | D | F | minor output: ★ 4% Emerald Shard |
| Energetic | ExtraBees | D | F | minor output: 12% Redstone |
| Esmeraldi | MagicBees | D | F | minor output: ★ 4% Nuggets |
| Excited 📜 | ExtraBees | D | F | minor output: 10% Redstone |
| Farmed | ExtraBees | D | F | minor output: 24% Wheat |
| Farmerly 📜 | Forestry | D | F | minor output: 21.6% Wheat |
| Fermented | ExtraBees | D | F | minor output: 24% Wheat |
| Floral | MagicBees | D | F | minor output: 0.75% Unstable Propolis, ★ 16% Mystical Petal (each of the 16 colours) |
| Forlorn | MagicBees | D | F | minor output: 15% Pulsating Propolis |
| Fossilised | ExtraBees | D | F | minor output: ★ 8% Coal Dust |
| Fruity 📜 | ExtraBees | D | F | minor output: 15% Sugar |
| Fuchsia | ExtraBees | D | F | minor output: ★ 25% Magenta Drop (dye) |
| Fungal | ExtraBees | D | F | minor output: ★ 15% Brown Mushroom Block, ★ 11.2% Red Mushroom Block |
| Galvanized | ExtraBees | D | F | minor output: ★ 5% Zinc Dust |
| Glittering | ExtraBees | D | F | minor output: ★ 2% Gold Dust |
| Glutinous | ExtraBees | D | F | minor output: 20% Silky Propolis |
| Gnawing | ExtraBees | D | F | minor output: ★ 25% Sawdust Dust, ★ 25% sawdust |
| Hazardous | ExtraBees | D | F | minor output: 12% Saltpeter Dust |
| Indigo | ExtraBees | D | F | minor output: ★ 25% Purple Drop (dye) |
| Infectious | ExtraBees | D | F | minor output: 20% Silky Propolis |
| Jaded | ExtraBees | D | F | minor output: ★ 20% Pollen, ★ 15% Purple Drop (dye) |
| Jaegermeister | GT | D | F | minor output: 1% Bpp Potions (CropsPlusPlus BppPotions@8) |
| Lavender | ExtraBees | D | F | minor output: ★ 25% Pink Drop (dye) |
| Leaden | ExtraBees | D | F | minor output: ★ 5% Lead Dust |
| Lime | ExtraBees | D | F | minor output: ★ 25% Limegreen Drop (dye) |
| Lordly | MagicBees | D | F | minor output: 1.05% Phased Pollen |
| Lustered | ExtraBees | D | F | minor output: ★ 5% Nickel Dust |
| Malicious | ExtraBees | D | F | minor output: 20% Silky Propolis |
| Manyullyn | MagicBees | D | F | minor output: ★ 18% Manyullyn Nugget |
| Maroon | ExtraBees | D | F | minor output: ★ 25% Red Drop (dye) |
| Merry | Forestry | D | F | minor output: 20% Ice Shard, 12% Snowball, 6% Crystalline Pollen Cluster |
| Natural | ExtraBees | D | F | minor output: ★ 25% Green Drop (dye) |
| Neighsayer | MagicBees | D | F | minor output: 5% Propolis, ★ 38% Apple, ★ 24% Leather |
| Nexus | MagicBees | D | F | minor output: 2.5% Intellect Drop, 0.66% Phased Pollen, ★ 2% Pollen |
| Plumbum | MagicBees | D | F | minor output: ★ 17% Lead Nugget |
| Porcine | MagicBees | D | F | minor output: 2% Propolis, ★ 16.5% Carrot, ★ 9% Nugget Pork |
| Poultry | MagicBees | D | F | minor output: 4.6% Propolis, ★ 9% Nugget Chicken, ★ 8% Feather, ★ 8% Egg |
| Prussian | ExtraBees | D | F | minor output: ★ 25% Blue Drop (dye) |
| Pupil | MagicBees | D | F | minor output: 1.14% Paper |
| Pure | MagicBees | D | F | minor output: 1.6% Intellect Drop |
| Quantum | ExtraBees | D | F | minor output: 7.5% Quartz, ★ 3.75% Quartz, ★ 3.75% Ender Pearl Dust, ★ 3% Certus Qua |
| Ravening | MagicBees | D | F | minor output: 2.8% Intellect Drop, ★ 1.07% Phased Pollen |
| Resinous 📜 | ExtraBees | D | F | minor output: ★ 7.5% Sticky Resin |
| Ripening | ExtraBees | D | F | minor output: 10% Sugar |
| River | ExtraBees | D | F | minor output: 30% Water Propolis, ★ 16% Clay Ball |
| Ruby | ExtraBees | D | F | minor output: ★ 3% Ruby Shard |
| Rusty | ExtraBees | D | F | minor output: ★ 5% Iron Dust |
| Saffron | ExtraBees | D | F | minor output: ★ 25% Yellow Drop (dye) |
| Sandwich 📜 | GT | D | F | minor output: ★ 5% Sliced Cucumber, ★ 5% Sliced Onion, ★ 5% Sliced Tomato, ★ 5% Slic |
| Sapphire | ExtraBees | D | F | minor output: ★ 3% Sapphire Shard |
| Savant | MagicBees | D | F | minor output: 2.28% Paper, ★ 5% Lore Fragment |
| Scholarly | MagicBees | D | F | minor output: 1.43% Paper, ★ 2% Lore Fragment |
| Scummy | Computronics | D | F | minor output: ★ 20% Scummy specialty (Computronics forestry part #0) |
| Sepia | ExtraBees | D | F | minor output: ★ 25% Brown Drop (dye) |
| Shadowed | ExtraBees | D | F | minor output: 3.75% Obsidian Dust |
| Sheepish | MagicBees | D | F | minor output: 5% Propolis, ★ 24% Wheat, ★ 16% Wool |
| Shining | ExtraBees | D | F | minor output: ★ 2% Silver Dust |
| Skeletal | ExtraBees | D | F | minor output: ★ 8% Bone Meal |
| Skulking 📜 | MagicBees | D | F | minor output: 2% Propolis |
| Slate | ExtraBees | D | F | minor output: ★ 25% Gray Drop (dye) |
| Somnolent | MagicBees | D | F | minor output: 4.8% Ink Sac |
| Spatial | ExtraBees | D | F | minor output: 7.5% Quartz, ★ 1.25% Quartz, ★ 1% Certus Quartz Dust |
| Stained | ExtraBees | D | F | minor output: 30% Water Propolis, ★ 10% Ink Sac |
| Stannum | MagicBees | D | F | minor output: ★ 20% Nuggets |
| Sticky | ExtraBees | D | F | minor output: 20% Silky Propolis, ★ 9% Slime Ball |
| Sugary | ExtraBees | D | F | minor output: 20% Sugar |
| Sweetened 📜 | ExtraBees | D | F | minor output: 10% Sugar |
| Tainted | GT | D | F | minor output: 30% Propolis, ★ 3% Item Resource (Thaumcraft ItemResource@11), ★ 3% It |
| Tarnished | ExtraBees | D | F | minor output: ★ 6% Tin Dust |
| Tarry | ExtraBees | D | F | minor output: 10% Coal Dust, ★ 4.9% Creosote Propolis |
| Tea | GT | D | F | minor output: 10% Tea Leaf |
| Timely | MagicBees | D | F | minor output: 0.88% Phased Pollen |
| Tipsy | Forestry | D | F | minor output: 20% Ice Shard, 12% Snowball, 6% Crystalline Pollen Cluster |
| Tricky | Forestry | D | F | minor output: 15% Cookie, ★ 2% Skeleton Skull, ★ 2% Zombie Head, ★ 2% Player Head, ★ |
| Turquoise | ExtraBees | D | F | minor output: ★ 25% Cyan Drop (dye) |
| Valuable | ExtraBees | D | F | minor output: ★ 1% Platinum Dust |
| Virulent | ExtraBees | D | F | minor output: 20% Silky Propolis |
| Viscous | ExtraBees | D | F | minor output: 20% Silky Propolis |
| Walrus | GT | D | F | minor output: 1x Walrus (AE2FluidCraft walrus) |
| Wispy | MagicBees | D | F | minor output: 17.6% Silky Propolis, ★ 4% Crafting Resource |
| Yellorium | ExtraBees | D | F | minor output: ★ 0.5% Yellorium Dust |
| Forest 📜 | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Essentia (MagicBees), Europium, Indium +35 more |
| Modest | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +19 more |
| Meadows 📜 | Forestry | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Americium, Cosmic Neutronium, Ender Shard, Europium, Indium, Infinity +16 more |
| Unusual | MagicBees | F | C | no useful output; trait: base species (hive), in most trees but never the bottleneck; leads to Ender Shard, Essentia (MagicBees), Europium, Infinity, Infinity Catalyst, Nether Shard +12 more |
| D-O-B 📜 | GT | F | C | no useful output; leads to Infinity, Infinity Catalyst |
| Marshy | Forestry | F | C | no useful output; leads to Oil |

## F tier (25 bees)

| Bee | Mod | Product | Parent | Why |
|---|---|---|---|---|
| Infernal | MagicBees | F | D | no useful output; leads to Drake, Wither |
| Hateful 📜 | MagicBees | F | D | no useful output; leads to Drake, Wither |
| Spiteful 📜 | MagicBees | F | D | no useful output; leads to Drake, Wither |
| Attuned | MagicBees | F | D | no useful output; leads to Drake |
| Ancient 📜 | ExtraBees | F | D | no useful output; leads to Refined |
| Distilled 📜 | ExtraBees | F | D | no useful output; leads to Refined |
| Primeval 📜 | ExtraBees | F | D | no useful output; leads to Refined |
| Celebratory 📜 | ExtraBees | F | F | no useful output |
| Damp | ExtraBees | F | F | no useful output |
| Growing 📜 | ExtraBees | F | F | no useful output |
| Invisible | MagicBees | F | F | no useful output |
| Miry 📜 | Forestry | F | F | no useful output |
| Mystical | ExtraBees | F | F | no useful output |
| Nuclear | ExtraBees | F | F | no useful output |
| Prehistoric | ExtraBees | F | F | no useful output |
| Relic | ExtraBees | F | F | no useful output |
| Resilient | ExtraBees | F | F | no useful output |
| Robust | ExtraBees | F | F | no useful output |
| Rocky | ExtraBees | F | F | no useful output |
| Rooted | MagicBees | F | F | no useful output |
| Sodden | ExtraBees | F | F | no useful output |
| Sorcerous | MagicBees | F | F | no useful output |
| Thriving 📜 | ExtraBees | F | F | no useful output |
| Tolerant | ExtraBees | F | F | no useful output |
| Unstable | ExtraBees | F | F | no useful output |

