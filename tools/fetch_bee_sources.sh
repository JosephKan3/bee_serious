#!/bin/bash
# fetch_bee_sources.sh <outdir>: the mod sources tools/bee_yields.py reads,
# at the versions of the GTNH 2.8.4 jars. Forestry / Binnie / MagicBees come
# from the local clones (docs/data_sources.md) by tag; GT5-Unofficial and
# Computronics from GitHub; gendustry's bee configs from the installed jar.
#   bash tools/fetch_bee_sources.sh "$TMP/beesrc"
#   python -I tools/bee_yields.py "$TMP/beesrc" > docs/bee_yields.md
#   python -I tools/bee_tierlist.py > docs/bee_tierlist.md && python -I tools/bee_tierlist_export.py
#   python -I tools/bee_requirements.py "$TMP/beesrc" > docs/bee_requirements.md
set -e
OUT=${1:?usage: fetch_bee_sources.sh <outdir>}
DESK="/c/Users/Joseph Kan/Desktop"
MODS="/c/Users/Joseph Kan/AppData/Roaming/PrismLauncher/instances/GT_New_Horizons_2.8.4_Java_17-25/.minecraft/mods"
GT_TAG=5.09.51.482
mkdir -p "$OUT/gt" "$OUT/fo" "$OUT/eb" "$OUT/mb" "$OUT/gd"

gt() { curl -sfL "https://raw.githubusercontent.com/GTNewHorizons/GT5-Unofficial/$GT_TAG/src/main/java/$1" -o "$OUT/gt/$(basename "$1")"; }
gt gregtech/common/items/CombType.java
gt gregtech/common/items/ItemComb.java
gt gregtech/loaders/misc/GTBeeDefinition.java
gt gtPlusPlus/xmod/forestry/bees/registry/GTPP_BeeDefinition.java
gt gtPlusPlus/xmod/forestry/bees/items/output/GTPPComb.java

git -C "$DESK/ForestryMC" show 4.10.17:src/main/java/forestry/apiculture/genetics/BeeDefinition.java > "$OUT/fo/BeeDefinition.java"
git -C "$DESK/ForestryMC" show 4.10.17:src/main/java/forestry/plugins/PluginApiculture.java > "$OUT/fo/PluginApiculture.java"
git -C "$DESK/ForestryMC" show 4.10.17:src/main/java/forestry/apiculture/items/EnumHoneyComb.java > "$OUT/fo/EnumHoneyComb.java"
for f in genetics/ExtraBeeDefinition products/EnumHoneyComb products/ItemHoneyComb products/EnumHoneyDrop; do
  git -C "$DESK/Binnie" show "2.5.24:src/main/java/binnie/extrabees/$f.java" > "$OUT/eb/$(basename $f).java"
done
for f in bees/BeeSpecies bees/BeeProductHelper main/utils/CraftingManager item/types/CombType item/types/ResourceType; do
  git -C "$DESK/MagicBees" show "2.9.4-GTNH:src/main/java/magicbees/$f.java" > "$OUT/mb/$(basename $f).java"
done
# flower alleles + branch templates, for tools/bee_requirements.py
mkdir -p "$OUT/fl"
gtf() { curl -sfL "https://raw.githubusercontent.com/GTNewHorizons/GT5-Unofficial/$GT_TAG/src/main/java/$1" -o "$OUT/fl/$(basename "$1")"; }
gtf gregtech/loaders/misc/GTBranchDefinition.java
gtf gregtech/loaders/misc/bees/GTFlowers.java
gtf gtPlusPlus/xmod/forestry/bees/registry/GTPP_BranchDefinition.java
git -C "$DESK/ForestryMC" show 4.10.17:src/main/java/forestry/apiculture/genetics/BeeBranchDefinition.java > "$OUT/fl/fo_branch.java"
git -C "$DESK/Binnie" show 2.5.24:src/main/java/binnie/extrabees/genetics/ExtraBeeBranchDefinition.java > "$OUT/fl/eb_branch.java"
git -C "$DESK/MagicBees" show 2.9.4-GTNH:src/main/java/magicbees/bees/BeeGenomeManager.java > "$OUT/fl/mb_genome.java"
(cd "$OUT/gd" && unzip -o -q "$MODS/gendustry-1.9.4-GTNH.jar" 'assets/gendustry/config/*')
echo "sources in $OUT"
