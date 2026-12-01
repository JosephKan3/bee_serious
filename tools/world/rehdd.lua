-- rehdd x y z <newHddUuid> [sx sy sz] [go] (Debug Card): give a SWITCHED-OFF
-- robot at (x,y,z) its own hard drive address. Written 2026-11-30 for Sherlock:
-- an HDD item copied in creative keeps its address, so the copy and the
-- original (Billy's b92dcee9) read and write ONE folder under
-- saves/<world>/opencomputers/. Sets the HDD's node address -> <newHddUuid>
-- (drops its owners / open-handle state) and the EEPROM boot address
-- (oc:userdata) -> <newHddUuid>. The folder for <newHddUuid> must exist
-- (copy one first). With sx sy sz, also copies the TOOL (oc:items slot 0) of
-- the robot there (e.g. Watson's dislocator binder), retrying while it moves.
-- Dry run unless the last arg is go. A live robot tile ignores a component
-- reload (setTileNBT returns true, nothing changes), so go REPLACES the block:
-- air, the robot block again, then the edited NBT (a fresh tile reads its
-- components from it). Power the robot on from its GUI after.
local w = require("component").debug.getWorld()
local a = { ... }
local GO = a[#a] == "go"
if GO then a[#a] = nil end
local x, y, z, NEW = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), a[4]
local sx, sy, sz = tonumber(a[5]), tonumber(a[6]), tonumber(a[7])
assert(x and y and z and NEW and #NEW == 36, "usage: rehdd x y z <uuid> [sx sy sz] [go]")

local function robotNbt(px, py, pz, tries)
  for _ = 1, tries do
    local t = w.getTileNBT(px, py, pz)
    if t and t.value and t.value["oc:components"] then return t end
    os.sleep(0.5)
  end
end

local t = assert(robotNbt(x, y, z, 20), "no robot NBT at target")
local hdd, boot = 0, 0
for _, e in ipairs(t.value["oc:components"].value) do
  local d = e.value.tag and e.value.tag.value["oc:data"]
  if d and d.value["oc:fs.label"] and d.value.node then
    print("hdd", tostring(d.value.node.value.address and d.value.node.value.address.value), "->", NEW)
    d.value.node.value.address = { type = 8, value = NEW }
    d.value.owners, d.value.fs = nil, nil
    hdd = hdd + 1
  elseif d and d.value["oc:eeprom"] and d.value["oc:userdata"] then
    print("eeprom boot", d.value["oc:userdata"].value, "->", NEW)
    d.value["oc:userdata"].value = NEW
    boot = boot + 1
  end
end
assert(hdd == 1, "expected exactly one hard drive, found " .. hdd)

if sx then
  local s = assert(robotNbt(sx, sy, sz, 1200), "no robot NBT at tool source (moving?)")
  local tool
  for _, e in ipairs((s.value["oc:items"] or { value = {} }).value) do
    local slot = e.value.slot and e.value.slot.value or e.value.Slot and e.value.Slot.value
    if slot == 0 then tool = e end
  end
  assert(tool, "tool source holds no tool")
  local items = t.value["oc:items"]
  local keep = {}
  for _, e in ipairs(items.value) do
    local slot = e.value.slot and e.value.slot.value or e.value.Slot and e.value.Slot.value
    if slot ~= 0 then keep[#keep + 1] = e end
  end
  keep[#keep + 1] = tool
  items.value = keep
  local it = tool.value.item and tool.value.item.value or tool.value
  print("tool copied: id " .. tostring(it.id and it.id.value))
end

if not GO then print("dry run (add go)") return end
local id, meta = w.getBlockId(x, y, z), w.getMetadata(x, y, z)
print("clear", tostring(w.setBlock(x, y, z, 0, 0)))
print("place", tostring(w.setBlock(x, y, z, id, meta)))
print("nbt", tostring(w.setTileNBT(x, y, z, t)))
local r = robotNbt(x, y, z, 20)
for _, e in ipairs(r and r.value["oc:components"].value or {}) do
  local d = e.value.tag and e.value.tag.value["oc:data"]
  if d and d.value["oc:fs.label"] and d.value.node then print("now hdd", d.value.node.value.address.value) end
end
