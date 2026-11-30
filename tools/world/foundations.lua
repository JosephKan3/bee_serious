-- foundations.lua (Debug Card): spawn the foundation-block array for Watson's
-- dislocator (foundation/dislocate_config.lua `storage` + `blocks`; the ids
-- are this world's numeric block ids from level.dat FML ItemData).
--   foundations          list what each cell holds
--   foundations place    put each block in its cell, ONLY where the cell is air
-- Never replaces anything.
local w = require("component").debug.getWorld()

-- { x, y, z, key, id, meta }
local CELLS = {
  { -192, 78, 0, "clay", 82, 0 },          -- minecraft:clay
  { -191, 78, 0, "copper", 2470, 7 },      -- gregtech:gt.blockmetal2:7
  { -190, 78, 0, "tin", 2475, 7 },         -- gregtech:gt.blockmetal7:7
  { -189, 78, 0, "iron", 42, 0 },          -- minecraft:iron_block
  { -188, 78, 0, "nickel", 2473, 4 },      -- gregtech:gt.blockmetal5:4
  { -187, 78, 0, "zinc", 2476, 6 },        -- gregtech:gt.blockmetal8:6
  { -185, 78, 0, "aluminium", 2469, 1 },   -- gregtech:gt.blockmetal1:1
  { -184, 78, 0, "coal", 173, 0 },         -- minecraft:coal_block
  { -192, 78, -1, "redstone", 152, 0 },    -- minecraft:redstone_block
  { -191, 78, -1, "lapis", 22, 0 },        -- minecraft:lapis_block
  { -190, 78, -1, "salt", 2250, 0 },       -- harvestcraft:spamcompressedsaltBlockalt
  { -189, 78, -1, "titanium", 2475, 9 },   -- gregtech:gt.blockmetal7:9
  { -188, 78, -1, "slime", 611, 1 },       -- TConstruct:slime.gel:1 (green)
  { -187, 78, -1, "rubber", 169, 0 },      -- IC2:blockRubWood
  { -185, 78, -1, "order", 474, 4 },       -- Thaumcraft:blockCrystal:4
  { -184, 78, -1, "entropy", 474, 5 },     -- Thaumcraft:blockCrystal:5
}

local place = ... == "place"
for _, c in ipairs(CELLS) do
  local x, y, z, key, id, meta = table.unpack(c)
  local cur, cm = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
  local note = ""
  if place then
    if cur == 0 then
      w.setBlock(x, y, z, id, meta)
      cur, cm = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
      note = (cur == id and cm == meta) and " placed" or " PLACE FAILED"
    elseif cur ~= id or cm ~= meta then
      note = " (not air: left alone)"
    end
  end
  print(string.format("%5d %3d %3d %-10s want %d:%d  now %d:%d%s", x, y, z, key, id, meta, cur, cm, note))
end
