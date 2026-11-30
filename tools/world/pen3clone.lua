-- pen3clone.lua: build test PEN 3 (Timmy's) as a copy of pen 2's layout
-- (the user's re-laid-out pen 2, 5 apiaries), DZ blocks north.
-- Needs a Debug Card. Usage:  pen3clone      (dry run: prints what changes)
--                             pen3clone go   (build it)
--
-- Pen 2 box (walls included): X -226..-217, Z -26..-19, Y 76..79
-- (y76 GT cables + OC cable, y77 floor + GT World Accelerators under the
-- apiaries, y78 the pen level, y79 the robot's flight level).
--   copied with NBT: GT machines / pipes (mID), Binnie ceramic walls,
--                    Botany flowers, the honeydew drawer
--   placed FRESH (block only): OC blocks (a copied OC block keeps its
--                    network address -> collisions), Apiarist's Chests,
--                    apiaries, the trash cans (empty, own inventories)
--   y79 is cleared (no robot is copied: Timmy is placed separately)
-- Power: OC cable at Y 75 under X -222 from pen 2's cable row (Z -20) to
-- pen 3's (Z -30). Y 75 because pen 2's GT cable row at Y 76 Z -23 is in
-- the way of a Y 76 run.
local w = require("component").debug.getWorld()
local GO = ({ ... })[1] == "go"
local DZ = -10
local X1, X2, Z1, Z2, Y1, Y2 = -226, -217, -26, -19, 76, 79
local FRESH = { ["forestry.ApiaristChestNew"] = true, ["forestry.Apiary"] = true, TileEntityTrashCan = true }
local OC_CABLE = 2719

local changed, copiedTE, clash = 0, 0, 0
local function te(x, y, z)
  local ok, t = pcall(w.getTileNBT, x, y, z)
  if ok and t and t.value and t.value.id then return t, tostring(t.value.id.value) end
  return nil, nil
end

print(GO and "== PEN 3 BUILD (live) ==" or "== DRY RUN (pass 'go' to build) ==")
for y = Y1, Y2 do
  for x = X1, X2 do
    for z = Z1, Z2 do
      local dz = z + DZ
      local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
      if y == Y2 then id, meta = 0, 0 end -- flight level: never copy a robot
      local did, dmeta = w.getBlockId(x, y, dz), w.getMetadata(x, y, dz)
      if did ~= 0 and did ~= id then clash = clash + 1 end
      if did ~= id or dmeta ~= meta then
        changed = changed + 1
        if GO then
          if id == 0 then w.setBlock(x, y, dz, "minecraft:air", 0) else w.setBlock(x, y, dz, id, meta) end
        end
      end
      if id ~= 0 then
        local t, tid = te(x, y, z)
        if t and not tid:find("^oc:") and not FRESH[tid] then
          copiedTE = copiedTE + 1
          if GO then
            t.value.x.value, t.value.y.value, t.value.z.value = x, y, dz
            w.setTileNBT(x, y, dz, t)
          end
        end
        t = nil
      end
    end
    os.sleep(0)
  end
end
print(string.format("blocks to change: %d (over non-air: %d), tile entities copied: %d", changed, clash, copiedTE))

local link = 0
for z = -30, -20 do
  if w.getBlockId(-222, 75, z) ~= OC_CABLE then
    link = link + 1
    if GO then w.setBlock(-222, 75, z, OC_CABLE, 0) end
  end
end
print("power cable blocks to place: " .. link)
print(GO and "pen 3 built" or "dry run done")
