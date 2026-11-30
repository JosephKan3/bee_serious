-- foundations.lua (Debug Card): spawn the foundation-block array for Watson's
-- dislocator (foundation/dislocate_config.lua `storage` + `blocks`; the ids
-- are this world's numeric block ids from level.dat FML ItemData).
--   foundations          list what each cell holds
--   foundations place    put each block in its cell, ONLY where the cell is air,
--                        place the crystals' stone supports, mount the crystals
--   foundations remount  also overwrite a cell that holds a DIFFERENT array
--                        block (re-layout: blocks only trade places), then mount
-- Never replaces anything that is not an array block.
--
-- Crystal clusters hang on a side (orientation 4 = on the block to the EAST,
-- TileCrystal "orientation", a short); bottom-mounted ones drop when a
-- neighbour changes. Each sits in its home cell (dislocate_config homeCell)
-- with a static stone support to its east (SUPPORTS); the foundation cell
-- gets one too, at (-184,77,5) (its west side is a GT cable).
local w = require("component").debug.getWorld()

-- { x, y, z, key, id, meta }
local CELLS = {
  { -192, 78, 0, "clay", 82, 0 },          -- minecraft:clay
  { -191, 78, 0, "copper", 2470, 7 },      -- gregtech:gt.blockmetal2:7
  { -190, 78, 0, "tin", 2475, 7 },         -- gregtech:gt.blockmetal7:7
  { -189, 78, 0, "iron", 42, 0 },          -- minecraft:iron_block
  { -188, 78, 0, "nickel", 2473, 4 },      -- gregtech:gt.blockmetal5:4
  { -187, 78, 0, "zinc", 2476, 6 },        -- gregtech:gt.blockmetal8:6
  { -185, 78, 0, "coal", 173, 0 },         -- minecraft:coal_block
  { -184, 78, 0, "entropy", 474, 5 },      -- Thaumcraft:blockCrystal:5 (home cell)
  { -192, 78, -1, "redstone", 152, 0 },    -- minecraft:redstone_block
  { -191, 78, -1, "lapis", 22, 0 },        -- minecraft:lapis_block
  { -190, 78, -1, "salt", 2250, 0 },       -- harvestcraft:spamcompressedsaltBlockalt
  { -189, 78, -1, "titanium", 2475, 9 },   -- gregtech:gt.blockmetal7:9
  { -188, 78, -1, "slime", 611, 1 },       -- TConstruct:slime.gel:1 (green)
  { -187, 78, -1, "rubber", 169, 0 },      -- IC2:blockRubWood
  { -185, 78, -1, "aluminium", 2469, 1 },  -- gregtech:gt.blockmetal1:1
  { -184, 78, -1, "order", 474, 4 },       -- Thaumcraft:blockCrystal:4 (home cell)
}
local CRYSTAL_ID, ORIENT = 474, 4
-- minecraft:stone, east of each crystal's home cell + east of the foundation
local SUPPORTS = { { -183, 78, 0 }, { -183, 78, -1 }, { -184, 77, 5 } }
local ARRAY = {}
for _, c in ipairs(CELLS) do ARRAY[c[5] .. ":" .. c[6]] = true end

local function mount(x, y, z)
  local nbt = w.getTileNBT(x, y, z)
  if not (nbt and nbt.value) then return "no tile entity" end
  local o = nbt.value.orientation
  if o then o.value = ORIENT else nbt.value.orientation = { type = 2, value = ORIENT } end
  w.setTileNBT(x, y, z, nbt)
  local back = w.getTileNBT(x, y, z)
  local v = back and back.value.orientation and back.value.orientation.value
  return "orientation " .. tostring(v) .. (v == ORIENT and "" or " MOUNT FAILED")
end

local mode = ...
local place = mode == "place" or mode == "remount"
if place then
  for _, p in ipairs(SUPPORTS) do
    -- air or a plant (tall grass 31, flowers 37/38, double plants 175): a
    -- crystal can't hang on those. Supports go in BEFORE any crystal, so
    -- replacing a plant never knocks a mounted cluster off.
    local cur = w.getBlockId(p[1], p[2], p[3])
    local soft = cur == 0 or cur == 31 or cur == 37 or cur == 38 or cur == 175
    if soft then w.setBlock(p[1], p[2], p[3], 1, 0) end
    print(string.format("support %d %d %d: %d%s", p[1], p[2], p[3], w.getBlockId(p[1], p[2], p[3]),
      soft and " placed" or (cur == 1 and "" or " (NOT STONE: check it is solid)")))
  end
end
for _, c in ipairs(CELLS) do
  local x, y, z, key, id, meta = table.unpack(c)
  local cur, cm = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
  local note = ""
  if place then
    if cur == 0 then
      w.setBlock(x, y, z, id, meta)
      cur, cm = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
      note = (cur == id and cm == meta) and " placed" or " PLACE FAILED"
    elseif (cur ~= id or cm ~= meta) and mode == "remount" and ARRAY[cur .. ":" .. cm] then
      w.setBlock(x, y, z, id, meta)
      cur, cm = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
      note = (cur == id and cm == meta) and " re-laid" or " PLACE FAILED"
    elseif cur ~= id or cm ~= meta then
      note = " (not air: left alone)"
    end
    if id == CRYSTAL_ID and cur == id and cm == meta then note = note .. "; " .. mount(x, y, z) end
  end
  print(string.format("%5d %3d %3d %-10s want %d:%d  now %d:%d%s", x, y, z, key, id, meta, cur, cm, note))
end
