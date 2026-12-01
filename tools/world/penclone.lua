-- penclone x1 x2 y1 y2 z1 z2 dx dz [go] (Debug Card): copy a pen box to
-- (x+dx, z+dz), same y. Written 2026-11-30 for Watson's foundation pen
-- (user: "make another watson based pen"); pen2clone / pen3clone did the same
-- for pens 2 and 3 with a fixed DZ.
--   copied with NBT: GT machines / cables (the World Accelerators and the
--     mID 15498 power sources keep their stored EU), Binnie walls, Botany
--     flowers, the honeydew drawer, crystal clusters (orientation), the
--     transvector dislocator (its link xt/yt/zt shifted by the offset)
--   placed FRESH (block only): OC blocks (a copied OC block keeps its network
--     address -> collisions), Apiarist's Chests, apiaries, trash cans
--   SKIPPED: robots (place one with clonebot.lua)
--   TWO PASSES: everything else first, then the blocks that drop when a
--     neighbour changes (crystal clusters, lever, flowers, plants), so a
--     support placed later can't knock them off.
-- Refuses to build (go) unless every target cell is air.
local w = require("component").debug.getWorld()
local a = { ... }
local n = {}
for i = 1, 8 do n[i] = assert(tonumber(a[i]), "usage: penclone x1 x2 y1 y2 z1 z2 dx dz [go]") end
local X1, X2, Y1, Y2, Z1, Z2, DX, DZ = table.unpack(n)
local GO = a[9] == "go"
local FRESH = { ["forestry.ApiaristChestNew"] = true, ["forestry.Apiary"] = true, TileEntityTrashCan = true }
local ROBOT = 2745
local FRAGILE = { [474] = true, [69] = true, [1776] = true, [31] = true, [37] = true, [38] = true, [175] = true }

local function te(x, y, z)
  local ok, t = pcall(w.getTileNBT, x, y, z)
  if ok and t and t.value and t.value.id then return t, tostring(t.value.id.value) end
  return nil, nil
end

local clash, cells = 0, {}
for y = math.min(Y1, Y2), math.max(Y1, Y2) do
  for x = math.min(X1, X2), math.max(X1, X2) do
    for z = math.min(Z1, Z2), math.max(Z1, Z2) do
      local id = w.getBlockId(x, y, z)
      if id ~= 0 and id ~= ROBOT then cells[#cells + 1] = { x, y, z, id, w.getMetadata(x, y, z) } end
      if w.getBlockId(x + DX, y, z + DZ) ~= 0 then
        clash = clash + 1
        if clash <= 5 then print("not air: " .. (x + DX) .. " " .. y .. " " .. (z + DZ)) end
      end
    end
    os.sleep(0)
  end
end
print(#cells .. " block(s) to copy, " .. clash .. " target cell(s) not air")
if not GO then print("dry run (add go)") return end
assert(clash == 0, "target not clear: nothing built")

local placed, copied, fresh = 0, 0, 0
for pass = 1, 2 do
  for _, c in ipairs(cells) do
    local x, y, z, id, meta = c[1], c[2], c[3], c[4], c[5]
    if (FRAGILE[id] and pass == 2) or (not FRAGILE[id] and pass == 1) then
      local tx, tz = x + DX, z + DZ
      w.setBlock(tx, y, tz, id, meta)
      placed = placed + 1
      local t, tid = te(x, y, z)
      if t then
        if tid:find("^oc:") or FRESH[tid] then
          fresh = fresh + 1
        else
          t.value.x.value, t.value.y.value, t.value.z.value = tx, y, tz
          if tid == "ttinkerer:dislocator" and t.value.xt then
            t.value.xt.value, t.value.zt.value = t.value.xt.value + DX, t.value.zt.value + DZ
          end
          w.setTileNBT(tx, y, tz, t)
          copied = copied + 1
        end
      end
      if placed % 64 == 0 then os.sleep(0) end
    end
  end
end
print(("placed %d block(s): %d tile(s) copied with NBT, %d fresh"):format(placed, copied, fresh))
