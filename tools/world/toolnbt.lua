-- toolnbt x y z itemId: print the NBT tag of every stack with that id in a tile
local w = require("component").debug.getWorld()
local a = { ... }
local t = w.getTileNBT(tonumber(a[1]), tonumber(a[2]), tonumber(a[3]))
local want = tonumber(a[4])
local function show(n, ind)
  for k, v in pairs(n.value) do
    if type(v.value) == "table" then print(ind .. k); show(v, ind .. "  ")
    else print(ind .. k .. " = " .. tostring(v.value)) end
  end
end
local function walk(n, d)
  if d > 20 or type(n) ~= "table" or type(n.value) ~= "table" then return end
  if n.value.id and n.value.id.value == want then print("== stack"); show(n, "  ") end
  for _, v in pairs(n.value) do walk(v, d + 1) end
end
walk(t, 0)
