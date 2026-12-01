-- clonebot sx sy sz tx ty tz <newHddUuid> [go [name...]] (Debug Card): place a
-- NEW, switched-off robot at (tx,ty,tz) facing west, built from the robot at
-- (sx,sy,sz) -- same case tier, parts, upgrades and TOOL (e.g. Watson's
-- dislocator binder) -- without disturbing the source robot:
--   * every OC address is dropped (OC assigns fresh ones: no network clash),
--     except the HARD DRIVE, which gets <newHddUuid> (its folder under
--     saves/<world>/opencomputers/<uuid>/ must exist: copy one first), and
--     the EEPROM's boot address (oc:userdata) -> <newHddUuid>
--   * oc:computer is reset to a switched-off machine (no saved Lua state,
--     no signals / components): the clone never resumes the source's run
--   * the cargo is emptied (oc:items keeps slot 0 = the tool, 1-3 = containers)
-- The source may be running: its NBT is read (retrying while it moves) and
-- never written. Power the clone on from its GUI afterwards.
local w = require("component").debug.getWorld()
local a = { ... }
local sx, sy, sz, tx, ty, tz = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]),
  tonumber(a[4]), tonumber(a[5]), tonumber(a[6])
local NEW, GO = a[7], a[8] == "go"
local NAME = #a >= 9 and table.concat(a, " ", 9) or nil
assert(sx and sy and sz and tx and ty and tz, "usage: clonebot sx sy sz tx ty tz <uuid> [go [name]]")
assert(NEW and #NEW == 36, "need the new hard drive uuid")

local t
for _ = 1, 1200 do
  t = w.getTileNBT(sx, sy, sz)
  if t and t.value and t.value["oc:components"] then break end
  os.sleep(0.5)
end
assert(t and t.value and t.value["oc:components"], "no robot NBT at source (moving?)")
local id, meta = w.getBlockId(sx, sy, sz), w.getMetadata(sx, sy, sz)
assert(w.getBlockId(tx, ty, tz) == 0, "target not air")

local function strip(node, depth)
  depth = depth or 0
  if depth > 16 or type(node) ~= "table" or type(node.value) ~= "table" then return end
  for k, v in pairs(node.value) do
    if k == "address" and type(v.value) ~= "table" then node.value[k] = nil
    else strip(v, depth + 1) end
  end
end

-- components: HDD -> NEW, EEPROM boot -> NEW, every other address dropped
for _, e in ipairs(t.value["oc:components"].value) do
  local tag = e.value.tag
  local d = tag and tag.value["oc:data"]
  if d and d.value["oc:fs.label"] and d.value.node then
    print("hdd", tostring(d.value.node.value.address and d.value.node.value.address.value), "->", NEW)
    d.value.node.value.address = { type = 8, value = NEW }
    d.value.owners, d.value.fs = nil, nil
  else
    strip(e)
    if d and d.value["oc:eeprom"] and d.value["oc:userdata"] then
      print("eeprom boot", d.value["oc:userdata"].value, "->", NEW)
      d.value["oc:userdata"].value = NEW
    end
  end
end
-- the robot's own node + ROM (oc:robot), its machine node, its containers
for _, key in ipairs({ "oc:containers", "oc:node", "oc:robot" }) do if t.value[key] then strip(t.value[key]) end end
-- a mid-move snapshot: no animation
for _, key in ipairs({ "oc:animationTicksLeft", "oc:animationTicksTotal", "oc:moveFromX", "oc:moveFromY",
                       "oc:moveFromZ", "oc:swingingTool", "oc:turnAxis" }) do t.value[key] = nil end
-- a switched-off machine
local c = t.value["oc:computer"]
if c then
  local keep = {}
  keep.dimension = c.value.dimension
  keep.chunkX = { type = 3, value = math.floor(tx / 16) }   -- the TARGET's chunk
  keep.chunkZ = { type = 3, value = math.floor(tz / 16) }
  keep.signals = { type = 9, value = {} }
  keep.components = { type = 9, value = {} }
  keep.cpuTime = { type = 4, value = 0 }
  keep.remainingPause = { type = 3, value = 0 }
  local dropped = {}
  for k in pairs(c.value) do if not keep[k] then dropped[#dropped + 1] = k end end
  print("oc:computer dropped: " .. (#dropped > 0 and table.concat(dropped, ",") or "(nothing)"))
  c.value = keep
end
-- cargo out: slot 0 = the tool, 1-3 = the container slots (upgrades) stay
local items = t.value["oc:items"]
if items then
  local out = {}
  for _, e in ipairs(items.value) do
    local s = e.value.slot and e.value.slot.value or e.value.Slot and e.value.Slot.value
    if s and s <= 3 then out[#out + 1] = e end
  end
  print("cargo stacks dropped: " .. (#items.value - #out) .. ", tool/container slots kept: " .. #out)
  items.value = out
end
t.value.x.value, t.value.y.value, t.value.z.value = tx, ty, tz
if t.value["oc:yaw"] then t.value["oc:yaw"].value = 4 end -- WEST
if NAME and t.value.display and t.value.display.value.Name then
  print("name", t.value.display.value.Name.value, "->", NAME)
  t.value.display.value.Name.value = NAME
end
if not GO then print("dry run") return end
print("place", tostring(w.setBlock(tx, ty, tz, id, meta)))
print("nbt", tostring(w.setTileNBT(tx, ty, tz, t)))
