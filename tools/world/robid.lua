-- robid x y z: a robot's name strings, drive addresses and cargo count
local w = require("component").debug.getWorld()
local a = {...}
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
local t
for _ = 1, 40 do t = w.getTileNBT(x, y, z); if t and t.value and next(t.value) then break end os.sleep(0.5) end
local seen = {}
local function walk(v, path, d)
  if d > 12 then return end
  if type(v) == "table" then
    for k, c in pairs(v) do walk(c, path .. "." .. tostring(k), d + 1) end
  elseif type(v) == "string" then
    if v:find("B[oi][bl][bl]y") or (v:match("^%x+%-%x+%-%x+%-%x+%-%x+$") and not seen[v]) then
      seen[v] = true; print(path:gsub("%.value", ""), v)
    end
  end
end
walk(t, "", 0)
local n = 0
for _ in ipairs(t.value["oc:items"] and t.value["oc:items"].value or {}) do n = n + 1 end
print("items", n)
