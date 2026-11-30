-- moverobot x y z tx ty tz [go [new name...]]: move a switched-off robot
-- block to (tx,ty,tz) facing WEST with the Debug Card: read its tile NBT,
-- place a copy at the target (x/y/z rewritten, yaw = west), then air the
-- source. Retries the read while the robot is moving (empty NBT).
-- Pen 1 home (-218,79,-11), pen 2 home (-218,79,-21).
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z, tx, ty, tz = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]),
  tonumber(a[4]), tonumber(a[5]), tonumber(a[6])
assert(x and y and z and tx and ty and tz, "usage: moverobot x y z tx ty tz [go]")
local GO = a[7] == "go"
local NAME = #a >= 8 and table.concat(a, " ", 8) or nil
local t
for _ = 1, 20 do
  t = w.getTileNBT(x, y, z)
  if t and t.value and next(t.value) then break end
  os.sleep(0.5)
end
assert(t and t.value and next(t.value), "no tile NBT at source (moving?)")
for k, v in pairs(t.value) do
  if type(v.value) ~= "table" then print(k, tostring(v.value)) end
end
local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
print("block", id, meta, "target now", w.getBlockId(tx, ty, tz))
assert(w.getBlockId(tx, ty, tz) == 0, "target not air")
if not GO then print("dry run"); return end
t.value.x.value, t.value.y.value, t.value.z.value = tx, ty, tz
if t.value["oc:yaw"] then t.value["oc:yaw"].value = 4 end -- ForgeDirection WEST
if NAME and t.value.display and t.value.display.value.Name then
  print("name", t.value.display.value.Name.value, "->", NAME)
  t.value.display.value.Name.value = NAME
end
print("place", tostring(w.setBlock(tx, ty, tz, id, meta)))
print("nbt", tostring(w.setTileNBT(tx, ty, tz, t)))
print("air src", tostring(w.setBlock(x, y, z, "minecraft:air", 0)))
