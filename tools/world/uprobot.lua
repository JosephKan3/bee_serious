-- uprobot x y z tx ty tz [go] (Debug Card): rebuild the SWITCHED-OFF robot at
-- (x,y,z) with the case tier and components of the template robot at
-- (tx,ty,tz) -- e.g. Watson (1 MiB, 16 slots) -> Billy's build (2 MiB, 32 slots).
-- The robot keeps everything of its own it already has: each template part is
-- matched by item id + damage to one of the robot's parts (its addresses stay);
-- its BOOT DRIVE (the EEPROM's oc:userdata) replaces the template's boot drive;
-- other new parts are template copies with their OC addresses dropped (OC
-- assigns fresh ones). Tool slot, cargo, containers, name, yaw are untouched.
-- The old NBT is kept in /home/manhat/uprobot_<x>_<y>_<z>.bak (serialized).
-- Without `go`: prints the plan only. The robot must be powered on afterwards.
local w = require("component").debug.getWorld()
local serialization = require("serialization")
local a = { ... }
local x, y, z, tx, ty, tz = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]),
  tonumber(a[4]), tonumber(a[5]), tonumber(a[6])
assert(x and y and z and tx and ty and tz, "usage: uprobot x y z tx ty tz [go]")
local GO = a[7] == "go"

local function nbt(px, py, pz)
  for _ = 1, 20 do
    local t = w.getTileNBT(px, py, pz)
    if t and t.value and next(t.value) then return t end
    os.sleep(0.5)
  end
  error("no tile NBT at " .. px .. " " .. py .. " " .. pz .. " (moving?)")
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, e in pairs(v) do c[k] = copy(e) end
  return c
end

local function find(node, key, depth)
  depth = depth or 0
  if depth > 14 or type(node) ~= "table" then return nil end
  if type(node.value) == "table" then
    for k, v in pairs(node.value) do
      if k == key then return v end
      local r = find(v, key, depth + 1)
      if r then return r end
    end
  end
end

-- drop every OC node address under an item (OC gives the part a new one)
local function stripAddresses(node, depth)
  depth = depth or 0
  if depth > 16 or type(node) ~= "table" or type(node.value) ~= "table" then return end
  for k, v in pairs(node.value) do
    if k == "address" and type(v.value) ~= "table" then node.value[k] = nil
    else stripAddresses(v, depth + 1) end
  end
end

local function itemOf(e) return e.value.item or e end   -- entry -> item compound
local function key(e)
  local it = itemOf(e).value
  return tostring(it.id and it.id.value) .. ":" .. tostring(it.Damage and it.Damage.value)
end
local function addressOf(e)
  local ad = find(itemOf(e), "address")
  return ad and ad.value
end
local function bootOf(list)
  for _, e in ipairs(list) do
    local u = find(itemOf(e), "oc:userdata")
    if u then return u.value end
  end
end

local t, b = nbt(x, y, z), nbt(tx, ty, tz)
local tl, bl = find(t, "oc:components"), find(b, "oc:components")
assert(tl and bl, "no oc:components")
local tBoot, bBoot = bootOf(tl.value), bootOf(bl.value)
print("robot boot drive " .. tostring(tBoot) .. ", template boot drive " .. tostring(bBoot))

local used, out = {}, {}
for i, be in ipairs(bl.value) do
  local ne = copy(be)
  local pick
  if bBoot and addressOf(be) == bBoot then
    for j, te in ipairs(tl.value) do
      if not used[j] and addressOf(te) == tBoot then pick = j end
    end
    assert(pick, "the robot's boot drive was not found")
  else
    for j, te in ipairs(tl.value) do
      if not pick and not used[j] and key(te) == key(be) then pick = j end
    end
  end
  local how
  if pick then
    used[pick] = true
    local item = copy(itemOf(tl.value[pick]))
    if ne.value.item then ne.value.item = item else ne = item end
    how = "own " .. key(tl.value[pick]) .. " " .. tostring(addressOf(tl.value[pick]))
  else
    stripAddresses(ne)
    how = "NEW (template copy)"
  end
  out[i] = ne
  print(("  part %d: %s <- %s"):format(i, key(be), how))
end
for j, te in ipairs(tl.value) do
  if not used[j] then print("  dropped: " .. key(te) .. " " .. tostring(addressOf(te))) end
end
print("case tier " .. tostring(t.value["oc:tier"].value) .. " -> " .. tostring(b.value["oc:tier"].value))
if not GO then print("dry run"); return end

local f = assert(io.open(("/home/manhat/uprobot_%d_%d_%d.bak"):format(x, y, z), "w"))
f:write(serialization.serialize(t))
f:close()
local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
tl.value = out
t.value["oc:tier"].value = b.value["oc:tier"].value
print("air", tostring(w.setBlock(x, y, z, "minecraft:air", 0)))
print("place", tostring(w.setBlock(x, y, z, id, meta)))
print("nbt", tostring(w.setTileNBT(x, y, z, t)))
