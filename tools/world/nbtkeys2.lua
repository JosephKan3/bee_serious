-- nbtkeys2 x y z [path]: keys (and scalar values) of a tile's NBT, 3 levels
local w = require("component").debug.getWorld()
local a = {...}
local t = w.getTileNBT(tonumber(a[1]), tonumber(a[2]), tonumber(a[3]))
local function show(v, pre, d)
  if type(v) ~= "table" or d > 3 then return end
  for k, c in pairs(v.value or {}) do
    local val = type(c) == "table" and c.value
    if type(val) ~= "table" then print(pre .. tostring(k) .. " = " .. tostring(val)) else
      local n = 0; for _ in pairs(val) do n = n + 1 end
      print(pre .. tostring(k) .. " {" .. n .. "}")
      if not tostring(k):find("components") and not tostring(k):find("items") then show(c, pre .. "  ", d + 1) end
    end
  end
end
show(t, "", 0)
