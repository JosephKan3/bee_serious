-- spawnbee.lua: TESTING ONLY (user, 2026-11-29: "if we run out of
-- princesses, feel free to spawn in more meadows princesses"). Copies a
-- pure princess of a species already in the pen chests into empty slots of
-- the same chests, via the Debug Card (getTileNBT / setTileNBT).
--
--   spawnbee <Species> [n]        e.g. spawnbee Meadows 3
--   spawnbee <Species> [n] dry    show what would happen only
--
-- Run it only while Billy is idle (mc/run rescans storage at start, so the
-- new princesses are seen on the next run). Nothing is removed.
local component = require("component")
local w = component.debug.getWorld()
local args = { ... }
local species, n = args[1], tonumber(args[2]) or 1
local DRY = args[2] == "dry" or args[3] == "dry"
assert(species, "usage: spawnbee <Species> [n] [dry]")

local CHESTS = { { -221, 78, -11 }, { -221, 78, -12 } }
local PRINCESS_ID = 5011
local SIZE = 125

local function copy(node)
  if type(node) ~= "table" then return node end
  local o = {}
  for k, v in pairs(node) do o[k] = copy(v) end
  return o
end

-- the species UIDs of a typed-NBT bee item (nil if not a bee)
local function speciesOf(item)
  local tag = item.value.tag
  local g = tag and tag.value.Genome
  local ch = g and g.value.Chromosomes and g.value.Chromosomes.value[1]
  if not ch then return nil end
  return ch.value.UID0 and ch.value.UID0.value, ch.value.UID1 and ch.value.UID1.value
end

local want = "species" .. species:lower()
local function isPurePrincess(item)
  if item.value.id.value ~= PRINCESS_ID then return false end
  local a, b = speciesOf(item)
  return a ~= nil and a:lower():find(want, 1, true) ~= nil and a == b
end

-- find a template princess
local template
for _, c in ipairs(CHESTS) do
  local nbt = w.getTileNBT(c[1], c[2], c[3])
  for _, item in ipairs((nbt and nbt.value.Items and nbt.value.Items.value) or {}) do
    if isPurePrincess(item) then template = copy(item); break end
  end
  nbt = nil
  os.sleep(0)
  if template then break end
end
assert(template, "no pure " .. species .. " princess in the pen chests to copy")

local placed = 0
for _, c in ipairs(CHESTS) do
  if placed >= n then break end
  local nbt = w.getTileNBT(c[1], c[2], c[3])
  local items = nbt.value.Items.value
  local used = {}
  for _, item in ipairs(items) do used[item.value.Slot.value] = true end
  for s = 0, SIZE - 1 do
    if placed >= n then break end
    if not used[s] then
      local it = copy(template)
      it.value.Slot.value = s
      items[#items + 1] = it
      placed = placed + 1
      print(string.format("  + pure %s princess -> chest (%d,%d,%d) slot %d", species, c[1], c[2], c[3], s + 1))
    end
  end
  if not DRY then
    local ok, err = w.setTileNBT(c[1], c[2], c[3], nbt)
    if not ok then print("  setTileNBT failed: " .. tostring(err)) end
  end
  nbt = nil
  os.sleep(0)
end
print(string.format("%s %d pure %s princess(es)%s", DRY and "would place" or "placed", placed, species,
  placed < n and " (chests full)" or ""))
