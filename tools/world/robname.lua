-- robname x y z (Debug Card): a robot's display name, running flag and boot drive (read-only)
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
local t
for _ = 1, 40 do t = w.getTileNBT(x, y, z); if t and t.value and next(t.value) then break end os.sleep(0.5) end
local function walk(v, path, d)
  if d > 14 then return end
  if type(v) == "table" then
    for k, c in pairs(v) do walk(c, path .. "." .. tostring(k), d + 1) end
  else
    local p = path:gsub("%.value", "")
    local low = p:lower()
    if (low:find("name") and not low:find("address")) or low:find("running") or low:find("userdata") then
      print(p, tostring(v))
    end
  end
end
walk(t, "", 0)
