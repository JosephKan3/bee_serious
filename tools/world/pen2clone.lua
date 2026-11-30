-- pen2clone.lua: build test PEN 2 as a copy of pen 1, DZ blocks north.
-- Needs a Debug Card. Usage:  pen2clone      (dry run: prints what changes)
--                             pen2clone go   (build it)
--
-- Pen 1 box (walls included): X -222..-217, Z -16..-9, Y 76..79
-- (y76 GT energy source + cables + OC cable, y77 GT World Accelerators under
-- the apiaries, y78 the pen floor level, y79 the robot's flight level).
--   copied with NBT: GT machines / pipes (mID), Binnie ceramic walls,
--                    Botany flowers, the honeydew drawer
--   placed FRESH (block only): OC blocks (a copied OC block keeps its
--                    network address -> collisions), Apiarist's Chests,
--                    apiaries, the trash can (empty, own inventories)
--   y79 is cleared (no robot is copied: Bob is assembled separately)
-- Then an OC cable runs along X -223, Y 76 from pen 2's cable row to pen 1's
-- (Z -20..-11), so pen 2's Charger gets power from the same converter.
local w = require("component").debug.getWorld()
local GO = ({ ... })[1] == "go"
local DZ = -10
local X1, X2, Z1, Z2, Y1, Y2 = -222, -217, -16, -9, 76, 79
local FRESH = { ["forestry.ApiaristChestNew"] = true, ["forestry.Apiary"] = true, TileEntityTrashCan = true }
local OC_CABLE = 2719

local changed, copiedTE = 0, 0
local function te(x, y, z)
  local ok, t = pcall(w.getTileNBT, x, y, z)
  if ok and t and t.value and t.value.id then return t, tostring(t.value.id.value) end
  return nil, nil
end

print(GO and "== PEN 2 BUILD (live) ==" or "== DRY RUN (pass 'go' to build) ==")
for y = Y1, Y2 do
  for x = X1, X2 do
    for z = Z1, Z2 do
      local dz = z + DZ
      local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
      if y == Y2 then id, meta = 0, 0 end -- flight level: never copy the robot
      local did, dmeta = w.getBlockId(x, y, dz), w.getMetadata(x, y, dz)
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
print(string.format("blocks to change: %d, tile entities copied: %d", changed, copiedTE))

-- the power link: pen 2's OC cable row (Z -20) to pen 1's (Z -10) at X -223
local link = 0
for z = -20, -11 do
  if w.getBlockId(-223, 76, z) ~= OC_CABLE then
    link = link + 1
    if GO then w.setBlock(-223, 76, z, OC_CABLE, 0) end
  end
end
print("power cable blocks to place: " .. link)
print(GO and "pen 2 built" or "dry run done")
