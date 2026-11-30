local w = require("component").debug.getWorld()
local a = {...}
local t = w.getTileNBT(tonumber(a[1]), tonumber(a[2]), tonumber(a[3]))
local c = t.value["oc:computer"].value
local sv = c.state.value; if type(sv) == "table" then for k, v in pairs(sv) do print("state", k, type(v) == "table" and tostring(v.value) or tostring(v)) end else print("state", sv) end
for i, e in ipairs(c.components.value) do
  local parts = {}
  for k, v in pairs(e.value) do parts[#parts + 1] = k .. "=" .. (type(v.value) == "table" and "{}" or tostring(v.value)) end
  print("comp", i, table.concat(parts, " "))
end
