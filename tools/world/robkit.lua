-- robkit.lua <robot x y z> <chest x y z> <newHddUuid> [go]
-- Put a ROBOT KIT into a chest: a Tier 3 case + a copy of every component /
-- container item of an existing robot (pen 2's Bob = a copy of Billy), ready
-- to be shift-clicked into an Electronics Assembler.
--   * every item's OC network address is DROPPED (OC assigns a fresh one), so
--     the new robot never collides with the old one on a network
--   * the hard drive gets <newHddUuid> as its address = its folder under
--     saves/<world>/opencomputers/<uuid>/ (pre-filled with OpenOS on the host)
--     and loses the copied used-space count
--   * the EEPROM keeps its Lua BIOS code, boot address -> <newHddUuid>
-- Adds the items to the chest (setTileNBT adds; it never deletes).
local w = require("component").debug.getWorld()
local a = { ... }
local rx, ry, rz = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
local cx, cy, cz = tonumber(a[4]), tonumber(a[5]), tonumber(a[6])
local NEW, GO = a[7], a[8] == "go"
assert(NEW and #NEW == 36, "need the new hard drive uuid")
local CASE3 = 2722

local function copy(node)
  if type(node) ~= "table" then return node end
  local o = {}
  for k, v in pairs(node) do o[k] = copy(v) end
  return o
end

local rob = w.getTileNBT(rx, ry, rz)
local kit = {}
local function add(item) kit[#kit + 1] = item end
-- the case
add({ type = 10, value = { id = { type = 2, value = CASE3 }, Damage = { type = 2, value = 0 },
  Count = { type = 1, value = 1 } } })
for _, key in ipairs({ "oc:components", "oc:containers" }) do
  for _, e in ipairs(rob.value[key].value) do
    local it = copy(e)
    it.value.Count = { type = 1, value = 1 }
    local tag = it.value.tag
    local data = tag and tag.value["oc:data"]
    if data and data.value["oc:eeprom"] then
      data.value.node = nil
      if data.value["oc:userdata"] then data.value["oc:userdata"].value = NEW end
    elseif data and data.value["oc:fs.label"] then
      data.value.owners, data.value.fs = nil, nil
      data.value.node.value = { address = { type = 8, value = NEW } }
    elseif tag then
      it.value.tag = nil -- cards / upgrades / screen: fresh address on assembly
    end
    add(it)
  end
end
rob = nil

local chest = w.getTileNBT(cx, cy, cz)
local items = chest.value.Items.value
local used = {}
for _, it in ipairs(items) do used[it.value.Slot.value] = true end
local s = 0
for _, it in ipairs(kit) do
  while used[s] do s = s + 1 end
  it.value.Slot = { type = 1, value = s }
  used[s] = true
  items[#items + 1] = it
  print(string.format("  + slot %d: id %d dmg %d%s", s + 1, it.value.id.value, it.value.Damage.value,
    it.value.tag and " (with data)" or ""))
end
if GO then print("setTileNBT", tostring(w.setTileNBT(cx, cy, cz, chest))) else print("dry run") end
