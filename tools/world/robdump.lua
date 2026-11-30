-- robdump x y z: a robot's name, components (item id + drive address), tool
-- slot and cargo, from its tile NBT. Retries while it is moving (empty NBT).
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
local t
for _ = 1, 20 do
  t = w.getTileNBT(x, y, z)
  if t and t.value and next(t.value) then break end
  os.sleep(0.5)
end
local function find(node, key, depth)
  if depth > 14 or type(node) ~= "table" then return nil end
  if type(node.value) == "table" then
    for k, v in pairs(node.value) do
      if k == key then return v end
      local r = find(v, key, depth + 1)
      if r then return r end
    end
  end
end
local function itemline(it)
  local id = it.id and it.id.value
  local dmg = it.Damage and it.Damage.value
  local cnt = it.Count and it.Count.value
  local addr = find(it, "address", 0)
  local name = find(it, "Name", 0)
  return ("id %s dmg %s x%s%s%s"):format(tostring(id), tostring(dmg), tostring(cnt),
    addr and (" addr " .. tostring(addr.value)) or "", name and (" name " .. tostring(name.value)) or "")
end
for k, v in pairs(t.value) do
  if type(v.value) ~= "table" then print(k, tostring(v.value)) end
end
for _, key in ipairs({ "oc:components", "oc:containers", "oc:items" }) do
  local list = find(t, key, 0)
  print("== " .. key .. (list and "" or " (none)"))
  if list and type(list.value) == "table" then
    for i, e in ipairs(list.value) do
      local it = e.value.item and e.value.item.value or e.value
      local slot = e.value.slot and e.value.slot.value or e.value.Slot and e.value.Slot.value or i
      print("  slot " .. tostring(slot) .. ": " .. itemline(it))
    end
  end
end
-- every node address / label / boot address under the components
local function addrs(node, path, depth)
  if depth > 16 or type(node) ~= "table" or type(node.value) ~= "table" then return end
  for k, v in pairs(node.value) do
    if (k == "address" or k == "oc:fs.label" or k == "oc:userdata" or k == "label") and type(v.value) ~= "table" then
      print("  " .. path .. "." .. k .. " = " .. tostring(v.value))
    else
      addrs(v, path .. "." .. tostring(k), depth + 1)
    end
  end
end
print("== addresses")
addrs(find(t, "oc:components", 0), "c", 0)
addrs(find(t, "oc:containers", 0), "k", 0)
