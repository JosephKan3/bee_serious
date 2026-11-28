-- penreset.lua: reset the bee-breeding test pen from the fresh copies.
-- Needs a Debug Card. Usage:  penreset     (dry run, changes nothing)
--                             penreset go  (actually do it)
-- (not named "reset": OpenOS already has a reset command)
local component = require("component")
local dbg = component.debug
local w = dbg.getWorld()
local args = {...}
local GO = args[1] == "go"

-- fresh copy -> pen block (offset -5, 0, -3)
local PAIRS = {
  {src = {-216, 78, -8},  dst = {-221, 78, -11}, what = "apiarist chest (storage 0,3)"},
  {src = {-216, 78, -9},  dst = {-221, 78, -12}, what = "apiarist chest (1,3)"},
  {src = {-215, 78, -10}, dst = {-220, 78, -13}, what = "apiary site1"},
  {src = {-214, 78, -12}, dst = {-219, 78, -15}, what = "apiary site2"},
}
-- robot flight level inside the pen (deleted to remove the robot)
local CLEAR = {x1 = -221, x2 = -218, y = 79, z1 = -15, z2 = -10}

local function p(...) print(...) end
local function countItems(x, y, z)
  local t = w.getTileNBT(x, y, z)
  if not t or not t.value.Items then return "-" end
  return #t.value.Items.value
end

p(GO and "== RESET (live) ==" or "== DRY RUN (pass 'go' to apply) ==")

-- 1. clear the robot level
p("-- clearing y=" .. CLEAR.y .. " in the pen:")
for x = CLEAR.x1, CLEAR.x2 do
  for z = CLEAR.z1, CLEAR.z2 do
    local id = w.getBlockId(x, CLEAR.y, z)
    if id ~= 0 then p(string.format("  %d %d %d: block id %d", x, CLEAR.y, z, id)) end
  end
end
if GO then
  w.setBlocks(CLEAR.x1, CLEAR.y, CLEAR.z1, CLEAR.x2, CLEAR.y, CLEAR.z2, "minecraft:air", 0)
  p("  cleared")
end

-- 2. copy each fresh block onto its pen position
for _, pr in ipairs(PAIRS) do
  local s, d = pr.src, pr.dst
  local sid, smeta = w.getBlockId(s[1], s[2], s[3]), w.getMetadata(s[1], s[2], s[3])
  local did = w.getBlockId(d[1], d[2], d[3])
  p(string.format("-- %s: src id %d:%d items=%s -> dst id %d items=%s",
    pr.what, sid, smeta, countItems(s[1], s[2], s[3]), did, countItems(d[1], d[2], d[3])))
  if GO then
    if did ~= sid then
      -- missing or wrong block (e.g. broken apiary): place a fresh one
      w.setBlock(d[1], d[2], d[3], sid, smeta)
    end
    -- empty the target inventory so no stale bees survive readFromNBT
    local removed, slot = 0, 1
    while true do
      local ok, n = pcall(w.removeItem, d[1], d[2], d[3], slot)
      if not ok or n == nil then break end
      while n and n > 0 do removed = removed + n; n = w.removeItem(d[1], d[2], d[3], slot) end
      slot = slot + 1
    end
    local nbt = w.getTileNBT(s[1], s[2], s[3])
    nbt.value.x.value, nbt.value.y.value, nbt.value.z.value = d[1], d[2], d[3]
    local ok, err = w.setTileNBT(d[1], d[2], d[3], nbt)
    p(string.format("   emptied %d items, setTileNBT=%s %s -> now items=%s",
      removed, tostring(ok), err or "", countItems(d[1], d[2], d[3])))
  end
end
-- 3. top up the honeydew drawer (robot's analyze fuel, honeyStoragePos 0,2)
local DRAWER = {-220, 78, -11}
p("-- honeydew drawer at " .. table.concat(DRAWER, " "))
if GO then
  -- insert far more than fits; insertItem keeps going until the drawer is full
  local ok, err = w.insertItem("Forestry:honeydew", 4096, 0, "", DRAWER[1], DRAWER[2], DRAWER[3], 1)
  p("   topped up: " .. tostring(ok) .. " " .. (err or ""))
end
p("done")
