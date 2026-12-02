-- tokcopy fx fy fz tx ty tz [n] (Debug Card): put ONE copy of the first n
-- (default 1) stacks of the Apiarist's Chest at f into the (emptied) chest at
-- t, each stack cut to 1 item. Simulates a user moving menu tokens into the
-- request chest, for testing MVP drone requests (2026-12-01).
local w = require("component").debug.getWorld()
local args, a = { ... }, {}
for i = 1, 6 do a[i] = assert(tonumber(args[i]), "usage: tokcopy fx fy fz tx ty tz [n]") end
local N = tonumber(args[7]) or 1
local t = assert(w.getTileNBT(a[1], a[2], a[3]), "no tile at source")
local items = t.value.Items and t.value.Items.value or {}
local keep = {}
for i = 1, math.min(N, #items) do
  local it = items[i]
  it.value.Count.value = 1
  keep[#keep + 1] = it
end
t.value.Items.value = keep
local slot = 1
while true do
  local ok, k = pcall(w.removeItem, a[4], a[5], a[6], slot)
  if not ok or k == nil then break end
  while k and k > 0 do k = w.removeItem(a[4], a[5], a[6], slot) end
  slot = slot + 1
end
t.value.x.value, t.value.y.value, t.value.z.value = a[4], a[5], a[6]
print("set", w.setTileNBT(a[4], a[5], a[6], t), #keep .. " token(s)")
