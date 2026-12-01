-- nbttree x y z [depth] [out]: the KEY TREE of a tile's NBT (Debug Card), to
-- /home/manhat/<out or nbttree.txt>: compounds/lists by key, leaves with
-- their type and a short value. Read-only. Retries while a robot is moving.
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
local maxd = tonumber(a[4]) or 4
local t
for _ = 1, tonumber(os.getenv("NBT_TRIES") or "") or 1200 do
  t = w.getTileNBT(x, y, z)
  if t and t.value and next(t.value) then break end
  os.sleep(0.5)
end
assert(t and t.value and next(t.value), "no tile NBT")
local f = assert(io.open("/home/manhat/" .. (a[5] or "nbttree.txt"), "w"))
local function walk(node, pad, d)
  if type(node) ~= "table" then return end
  local v = node.value
  if type(v) ~= "table" then return end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(p, q) return tostring(p) < tostring(q) end)
  for _, k in ipairs(keys) do
    local e = v[k]
    if type(e) == "table" and type(e.value) == "table" then
      local n = 0
      for _ in pairs(e.value) do n = n + 1 end
      f:write(pad .. tostring(k) .. " {" .. n .. "}\n")
      if d < maxd then walk(e, pad .. "  ", d + 1) end
    else
      local s = type(e) == "table" and tostring(e.value) or tostring(e)
      if #s > 40 then s = s:sub(1, 40) .. "..." end
      f:write(pad .. tostring(k) .. " = " .. s .. "\n")
    end
  end
end
walk(t, "", 0)
f:close()
print("written")
