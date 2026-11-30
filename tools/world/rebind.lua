-- rebind x y z <newHddUuid> [go]: give a (switched-off) cloned robot its own
-- hard drive folder: HDD node address + EEPROM boot address -> new uuid,
-- then re-place the robot block so OC builds the drive from the new data.
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z, NEW, GO = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), a[4], a[5] == "go"
assert(NEW and #NEW == 36, "uuid")
local t = w.getTileNBT(x, y, z)
for _, e in ipairs(t.value["oc:components"].value) do
  local tag = e.value.tag
  local d = tag and tag.value["oc:data"]
  if d and d.value["oc:fs.label"] and d.value.node then
    print("hdd", d.value.node.value.address.value, "->", NEW)
    d.value.node.value.address.value = NEW
    d.value.owners, d.value.fs = nil, nil
  elseif d and d.value["oc:eeprom"] and d.value["oc:userdata"] then
    print("eeprom boot", d.value["oc:userdata"].value, "->", NEW)
    d.value["oc:userdata"].value = NEW
  end
end
local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
print("block", id, meta)
if not GO then print("dry run"); return end
print("air", tostring(w.setBlock(x, y, z, "minecraft:air", 0)))
print("place", tostring(w.setBlock(x, y, z, id, meta)))
print("nbt", tostring(w.setTileNBT(x, y, z, t)))
