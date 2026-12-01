-- penwipe.lua <pen> [go]: Debug Card. Empty a pen's bee chests and apiaries
-- (a pen reset; then restock with mkbee). Apiaries keep their FRAMES (slots
-- 9+ hold nothing else: 0 queen, 1 drone, 2..8 output). Dry run without go.
-- One tile NBT in memory at a time (the Debug PC ran out of memory on two).
-- Deletes with removeItem (1-based slot), NOT a setTileNBT rewrite: Forestry
-- keeps slots missing from a written Items list.
local w = require("component").debug.getWorld()
local PENS = {
  -- Watson: nav (x,z) -> world (-183 - z, 78, 7 - x); his sites.dat
  watson = {
    chests = { { -190, 78, 7 }, { -190, 78, 6 }, { -190, 78, 5 }, { -190, 78, 4 }, { -190, 78, 8 } },
    apiaries = { { -188, 78, 8 }, { -189, 78, 5 }, { -185, 78, 5 }, { -188, 78, 3 }, { -184, 78, 3 } },
  },
}
local a = { ... }
local pen = assert(PENS[a[1] or ""], "usage: penwipe <pen> [go]  (pens: watson)")
local GO = a[2] == "go"
local function wipe(p, keepFrom)
  local t = w.getTileNBT(p[1], p[2], p[3])
  assert(t and t.value and t.value.Items, "no inventory at " .. table.concat(p, " "))
  local items, keep, gone = t.value.Items.value, {}, 0
  for _, it in ipairs(items) do
    local s = it.value.Slot.value
    if keepFrom and s >= keepFrom then keep[#keep + 1] = it else gone = gone + (it.value.Count.value or 1) end
  end
  local del = {}
  for _, it in ipairs(items) do
    local s = it.value.Slot.value
    if not (keepFrom and s >= keepFrom) then del[#del + 1] = { s + 1, it.value.Count.value or 1 } end
  end
  print(string.format("%s %s: %d stack(s), removing %d item(s), keeping %d stack(s)",
    tostring(t.value.id and t.value.id.value), table.concat(p, " "), #items, gone, #keep))
  t, items = nil, nil
  if GO then
    for _, d in ipairs(del) do w.removeItem(p[1], p[2], p[3], d[1], d[2]) end
  end
  for _ = 1, 3 do os.sleep(0.05) end
end
for _, p in ipairs(pen.chests) do wipe(p) end
for _, p in ipairs(pen.apiaries) do wipe(p, 9) end
print(GO and "wiped" or "dry run (add go)")
