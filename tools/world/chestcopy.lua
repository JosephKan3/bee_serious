-- chestcopy x1 x2 y1 y2 z1 z2 dx dz [go] (Debug Card): copy the CONTENTS of
-- every Apiarist's Chest in a box to the same chest cell at (x+dx, z+dz) --
-- penclone places chests fresh (empty), so a cloned pen gets the source
-- pen's bees with this. One chest at a time (a full chest's NBT is big).
-- Written 2026-12-01 for pen 5 (Timmy's stock, the wiki-method test pen).
local w = require("component").debug.getWorld()
local a = { ... }
local n = {}
for i = 1, 8 do n[i] = assert(tonumber(a[i]), "usage: chestcopy x1 x2 y1 y2 z1 z2 dx dz [go]") end
local X1, X2, Y1, Y2, Z1, Z2, DX, DZ = table.unpack(n)
local GO = a[9] == "go"
local CHEST = "forestry.ApiaristChestNew"

local function emptyInventory(x, y, z)
  local removed, slot = 0, 1
  while true do
    local ok, k = pcall(w.removeItem, x, y, z, slot)
    if not ok or k == nil then break end
    while k and k > 0 do removed = removed + k; k = w.removeItem(x, y, z, slot) end
    slot = slot + 1
  end
  return removed
end

local found = 0
for y = math.min(Y1, Y2), math.max(Y1, Y2) do
  for x = math.min(X1, X2), math.max(X1, X2) do
    for z = math.min(Z1, Z2), math.max(Z1, Z2) do
      local ok, t = pcall(w.getTileNBT, x, y, z)
      if ok and t and t.value and t.value.id and tostring(t.value.id.value) == CHEST then
        found = found + 1
        local tx, tz = x + DX, z + DZ
        local items = t.value.Items and #t.value.Items.value or 0
        local did = w.getBlockId(tx, y, tz)
        if did ~= w.getBlockId(x, y, z) then
          print(string.format("  (%d,%d,%d) %d stacks -> (%d,%d,%d): NOT a chest there (id %d), skipped",
            x, y, z, items, tx, y, tz, did))
        elseif not GO then
          print(string.format("  (%d,%d,%d) %d stacks -> (%d,%d,%d) (dry)", x, y, z, items, tx, y, tz))
        else
          local removed = emptyInventory(tx, y, tz)
          t.value.x.value, t.value.z.value = tx, tz
          local okS, err = w.setTileNBT(tx, y, tz, t)
          print(string.format("  (%d,%d,%d) %d stacks -> (%d,%d,%d): %s (%d removed) %s",
            x, y, z, items, tx, y, tz, tostring(okS), removed, err or ""))
        end
      end
      t = nil
      os.sleep(0)
    end
  end
end
print(found .. " chest(s)" .. (GO and "" or " (dry run: add go)"))
