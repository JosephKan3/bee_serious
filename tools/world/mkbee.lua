-- mkbee.lua: TESTING ONLY. Put template bees of a species into the pen
-- chests via the Debug Card, for a species that isn't in the pen at all
-- (user, 2026-11-29: Rocky, the nocturnal + tolerant-flyer donor). Clones a
-- real bee item from the chests (for the item/tag shape) and rewrites every
-- chromosome to the species' template below.
--
--   mkbee Rocky <princesses> <drones> [dry] [pen2|pen3|pen4|watson|sherlock|martin|martin_in|fister|elly]
--   mkbee analyze <chest 1|2> <slot> ...   mark those slots analyzed
--   mkbee remove <chest 1|2> <slot> ...    remove those stacks (undo a bad spawn)
local w = require("component").debug.getWorld()
-- a trailing "pen2" / "pen3" works on that pen's chests. Pen 2 was
-- re-laid-out by the user (chests at X -225); pen 3 is pen 2 shifted Z - 10.
local PEN_CHESTS = {
  pen1 = { { -221, 78, -11 }, { -221, 78, -12 } },
  pen2 = { { -225, 78, -21 }, { -225, 78, -22 } },
  pen3 = { { -225, 78, -31 }, { -225, 78, -32 } },
  pen4 = { { -225, 78, -41 }, { -225, 78, -42 } }, -- Jimmy: pen 3 shifted Z - 10
  watson = { { -190, 78, 6 }, { -190, 78, 7 } },   -- Watson's Plains pen
  sherlock = { { -178, 78, 6 }, { -178, 78, 7 } }, -- Watson's pen cloned 12 east
  martin = { { -166, 78, 6 }, { -166, 78, 7 } },   -- Sherlock's pen cloned 12 east
  martin_in = { { -166, 78, 4 } },  -- Martin's INPUT chest (envcheck scan_input tests)
  fister = { { -154, 78, 6 }, { -154, 78, 7 } },    -- ... 24 east
  elly = { { -142, 78, 6 }, { -142, 78, 7 } },  -- ... 36 east
}
local args, PEN = {}, "pen1"
for _, v in ipairs({ ... }) do if PEN_CHESTS[v] then PEN = v else args[#args + 1] = v end end
local DZ = PEN == "pen1" and 0 or -1 -- only used as "not pen 1" below
local name, nP, nD = args[1], tonumber(args[2]) or 1, tonumber(args[3]) or 0
local DRY = args[4] == "dry"

-- chromosome slot -> allele UID (Forestry order: 0 species, 1 speed,
-- 2 lifespan, 3 fertility, 4 temperature, 5 nocturnal, 7 humidity,
-- 8 tolerantFlyer, 9 caveDwelling, 10 flower, 11 flowering, 12 territory,
-- 13 effect). Unlisted traits use Forestry's default template.
local TEMPLATES = {
  -- Forestry default + fertility high, flowering slower (bee_templates.dat FOREST)
  Forest = {
    [0] = "forestry.speciesForest", [1] = "forestry.speedSlowest", [2] = "forestry.lifespanShorter",
    [3] = "forestry.fertilityHigh", [4] = "forestry.toleranceNone", [5] = "forestry.boolFalse",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersVanilla", [11] = "forestry.floweringSlower", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectNone",
  },
  -- Forestry's default template + flowering slower (bee_templates.dat
  -- MEADOWS): the plain spare princesses the BFS climb mutates onto
  Meadows = {
    [0] = "forestry.speciesMeadows", [1] = "forestry.speedSlowest", [2] = "forestry.lifespanShorter",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceNone", [5] = "forestry.boolFalse",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersVanilla", [11] = "forestry.floweringSlower", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectNone",
  },
  -- the Plains trees' other base parents (Watson): Marshy (Slimeball's
  -- princess) and MagicBees' Unusual (Eldritch's princess). Stand-ins for hive
  -- bees: Marshy (Damp) gets humidity tolerance both 1 so her queen works in a
  -- Normal-humidity Plains apiary.
  Marshy = {
    [0] = "forestry.speciesMarshy", [1] = "forestry.speedSlowest", [2] = "forestry.lifespanShorter",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceNone", [5] = "forestry.boolFalse",
    [7] = "forestry.toleranceBoth1", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersMushrooms", [11] = "forestry.floweringSlowest", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectNone",
  },
  Unusual = {
    [0] = "magicbees.speciesUnusual", [1] = "forestry.speedSlowest", [2] = "forestry.lifespanShorter",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceBoth2", [5] = "forestry.boolFalse",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersVanilla", [11] = "forestry.floweringSlowest", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectNone",
  },
  -- the Nether imports (Watson's Plains list: Sinister / Fiendish / Demonic,
  -- bred by hand in the Nether). Forestry BeeBranchDefinition.INFERNAL:
  -- default + temperature tolerance down 2, nocturnal, Nether flowers,
  -- flowering average; per species (BeeDefinition) speed / lifespan / effect.
  Sinister = {
    [0] = "forestry.speciesSinister", [1] = "forestry.speedSlower", [2] = "forestry.lifespanNormal",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceDown2", [5] = "forestry.boolTrue",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersNether", [11] = "forestry.floweringAverage", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectAggressive",
  },
  Fiendish = {
    [0] = "forestry.speciesFiendish", [1] = "forestry.speedNormal", [2] = "forestry.lifespanLong",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceDown2", [5] = "forestry.boolTrue",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersNether", [11] = "forestry.floweringAverage", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectAggressive",
  },
  Demonic = {
    [0] = "forestry.speciesDemonic", [1] = "forestry.speedSlower", [2] = "forestry.lifespanLonger",
    [3] = "forestry.fertilityNormal", [4] = "forestry.toleranceDown2", [5] = "forestry.boolTrue",
    [7] = "forestry.toleranceNone", [8] = "forestry.boolFalse", [9] = "forestry.boolFalse",
    [10] = "forestry.flowersNether", [11] = "forestry.floweringAverage", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectIgnition",
  },
  Rocky = {
    [0] = "extrabees.species.rock", [1] = "forestry.speedSlowest", [2] = "forestry.lifespanShort",
    [3] = "forestry.fertilityLow", [4] = "forestry.toleranceBoth1", [5] = "forestry.boolTrue",
    [7] = "forestry.toleranceBoth1", [8] = "forestry.boolTrue", [9] = "forestry.boolTrue",
    [10] = "extrabees.flower.rock", [11] = "forestry.floweringSlowest", [12] = "forestry.territoryAverage",
    [13] = "forestry.effectNone",
  },
}
if name == "remove" then
  local CH = PEN_CHESTS[PEN]
  local c = CH[tonumber(args[2])]
  for i = 3, #args do
    local slot, n = tonumber(args[i]), 0
    local k = w.removeItem(c[1], c[2], c[3], slot)
    while k and k > 0 do n = n + k; k = w.removeItem(c[1], c[2], c[3], slot) end
    print("slot " .. slot .. ": removed " .. n)
  end
  return
end
if name == "analyze" then
  local CH = PEN_CHESTS[PEN]
  local c = CH[tonumber(args[2])]
  local slots = {}
  for i = 3, #args do slots[tonumber(args[i]) - 1] = true end
  local nbt = w.getTileNBT(c[1], c[2], c[3])
  local n = 0
  for _, item in ipairs(nbt.value.Items.value) do
    local tag = item.value.tag
    if slots[item.value.Slot.value] and tag and tag.value.IsAnalyzed then tag.value.IsAnalyzed.value = 1; n = n + 1 end
  end
  print("marked " .. n .. " stack(s) analyzed; setTileNBT", tostring(w.setTileNBT(c[1], c[2], c[3], nbt)))
  return
end
local T = assert(TEMPLATES[name], "no template for " .. tostring(name))
local IDS = { princess = 5011, drone = 5010 }
local CHESTS = PEN_CHESTS[PEN]

local function copy(node)
  if type(node) ~= "table" then return node end
  local o = {}
  for k, v in pairs(node) do o[k] = copy(v) end
  return o
end

-- pen 2's chests may hold no bee yet: borrow one item from pen 1's chest 1
-- (its NBT is dropped before pen 2's chest is read: two full chest NBTs at
-- once ran the Debug Card computer out of memory)
local BORROWED
-- pen 1's working chest may be empty too (bees in cargo / the bank chest):
-- then borrow from pen 1's chest 2
local SRC = DZ ~= 0 and { -221, 78, -11 } or { -221, 78, -12 }
do
  local nbt = w.getTileNBT(SRC[1], SRC[2], SRC[3])
  for _, item in ipairs(nbt.value.Items.value) do
    local tag = item.value.tag
    if tag and tag.value.Genome then BORROWED = copy(item); break end
  end
  nbt = nil
  for _ = 1, 3 do os.sleep(0.05) end
end

-- ONE chest NBT in memory at a time (two full Apiarist's Chest NBTs ran the
-- 2 MB Debug Card computer out of memory): clone a bee from the chest we
-- are writing into, and place everything there.
local want = {}
for _ = 1, nP do want[#want + 1] = { "princess", 1 } end
if nD > 0 then want[#want + 1] = { "drone", nD } end
local placed = 0
for _, c in ipairs(CHESTS) do
  if placed >= #want then break end
  local nbt = w.getTileNBT(c[1], c[2], c[3])
  local items = nbt.value.Items.value
  local proto, used = nil, {}
  for _, item in ipairs(items) do
    used[item.value.Slot.value] = true
    local tag = item.value.tag
    if not proto and tag and tag.value.Genome then proto = item end
  end
  proto = proto or BORROWED
  assert(proto, "no bee in this chest to clone")
  local function make(role, count)
    local it = copy(proto)
    it.value.id.value = IDS[role]
    it.value.Count.value = count
    for _, ch in ipairs(it.value.tag.value.Genome.value.Chromosomes.value) do
      local s = ch.value.Slot and ch.value.Slot.value
      if s and T[s] then ch.value.UID0.value, ch.value.UID1.value = T[s], T[s] end
    end
    -- analyzed (the genome is the template anyway): the planner skips
    -- unanalyzed bees in storage, and only cargo bees get analyzed
    if it.value.tag.value.IsAnalyzed then it.value.tag.value.IsAnalyzed.value = 1 end
    if it.value.tag.value.GEN then it.value.tag.value.GEN.value = 0 end
    return it
  end
  for s = 0, 124 do
    if placed >= #want then break end
    if not used[s] then
      placed = placed + 1
      local it = make(want[placed][1], want[placed][2])
      it.value.Slot.value = s
      items[#items + 1] = it
      print(string.format("  + %s %s x%d -> chest (%d,%d,%d) slot %d", name, want[placed][1], want[placed][2],
        c[1], c[2], c[3], s + 1))
    end
  end
  if not DRY then print("  setTileNBT", tostring(w.setTileNBT(c[1], c[2], c[3], nbt))) end
  nbt, items, proto = nil, nil, nil
  for _ = 1, 5 do os.sleep(0.05) end
end
print((DRY and "would place " or "placed ") .. placed .. " stack(s)")
