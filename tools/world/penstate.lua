-- penstate.lua: save / load named STARTING STATES of the bee test pen, so a
-- test can start at any phase (e.g. "donors banked") instead of breeding up
-- from a reset every time. Needs the Debug Card computer (2 MB RAM: a full
-- Apiarist's Chest's NBT does not fit in 768 KB).
--
--   penstate list
--   penstate save <name>    copy both chests + both apiaries into a vault
--   penstate savefresh <name>  save the FRESH reset copies (outside the pen,
--                           the blocks penreset copies from) as a state
--   penstate load <name>    copy a vault back over the pen, clear Billy's
--                           cargo (honey slot kept), top up the honey drawer
--   penstate ... dry        (as 2nd/3rd arg) print what would happen only
--
-- Vault: each state gets its own layer UNDER the pen (y = 60 - index), one
-- block below each pen block's x/z, so states never overlap the pen. Names
-- -> index live in /home/manhat/penstates.txt.
--
-- Billy is NOT deleted or re-placed: `load` expects him idle on the Charger
-- facing west (where every mc/run ends) and only empties his cargo. His
-- tool/upgrade slots are never touched.
local component = require("component")
local serialization = require("serialization")
local w = component.debug.getWorld()
local args = { ... }
local cmd, name = args[1], args[2]
local DRY = (args[2] == "dry" or args[3] == "dry")
if name == "dry" then name = nil end

local BLOCKS = {
  { key = "chest03", x = -221, y = 78, z = -11 },
  { key = "chest13", x = -221, y = 78, z = -12 },
  { key = "site1",   x = -220, y = 78, z = -13 },
  { key = "site2",   x = -219, y = 78, z = -15 },
}
-- the fresh reset copies (penreset's sources), in BLOCKS order
local FRESH = {
  { -216, 78, -8 }, { -216, 78, -9 }, { -215, 78, -10 }, { -214, 78, -12 },
}
local ROBOT = { x = -218, y = 79, z = -11, id = 2745 }
local DRAWER = { -220, 78, -11 }
local INDEX_FILE = "/home/manhat/penstates.txt"
local VAULT_Y0 = 60

local function loadIndex()
  local f = io.open(INDEX_FILE, "r")
  if not f then return {} end
  local t = serialization.unserialize(f:read("*a")) or {}
  f:close()
  return t
end
local function saveIndex(t)
  local f = assert(io.open(INDEX_FILE, "w"))
  f:write(serialization.serialize(t))
  f:close()
end

local function emptyInventory(x, y, z, fromSlot, toSlot)
  local removed, slot = 0, fromSlot or 1
  while not toSlot or slot <= toSlot do
    local ok, n = pcall(w.removeItem, x, y, z, slot)
    if not ok or n == nil then break end
    while n and n > 0 do removed = removed + n; n = w.removeItem(x, y, z, slot) end
    slot = slot + 1
  end
  return removed
end

-- copy one block's tile entity (src -> dst), placing the block if needed
local function copyBlock(sx, sy, sz, dx, dy, dz)
  local sid, smeta = w.getBlockId(sx, sy, sz), w.getMetadata(sx, sy, sz)
  if sid == 0 then return false, "source is air" end
  if DRY then return true, string.format("would copy id %d (%d,%d,%d)->(%d,%d,%d)", sid, sx, sy, sz, dx, dy, dz) end
  if w.getBlockId(dx, dy, dz) ~= sid then w.setBlock(dx, dy, dz, sid, smeta) end
  local removed = emptyInventory(dx, dy, dz)
  local nbt = w.getTileNBT(sx, sy, sz)
  if not nbt then return false, "getTileNBT failed (memory?)" end
  local n = nbt.value.Items and #nbt.value.Items.value or 0
  nbt.value.x.value, nbt.value.y.value, nbt.value.z.value = dx, dy, dz
  local ok, err = w.setTileNBT(dx, dy, dz, nbt)
  nbt = nil
  os.sleep(0) -- let OC collect the big table before the next block
  return ok, string.format("%d stacks (dst had %d items removed) %s", n, removed, err or "")
end

local idx = loadIndex()

if cmd == "list" or not cmd then
  local names = {}
  for k, v in pairs(idx) do names[#names + 1] = string.format("%2d  %s", v, k) end
  table.sort(names)
  print(#names == 0 and "no saved states" or table.concat(names, "\n"))
  print("usage: penstate list | save <name> | savefresh <name> | load <name>   [dry]")
  return
end
assert(name, "penstate " .. cmd .. " <name>")

if cmd == "save" or cmd == "savefresh" then
  local i = idx[name]
  if not i then
    i = 0
    for _, v in pairs(idx) do if v > i then i = v end end
    i = i + 1
  end
  local vy = VAULT_Y0 - i
  print(string.format("== %s '%s' -> vault layer y=%d %s", cmd, name, vy, DRY and "(dry)" or ""))
  for k, b in ipairs(BLOCKS) do
    local src = (cmd == "savefresh") and FRESH[k] or { b.x, b.y, b.z }
    local ok, msg = copyBlock(src[1], src[2], src[3], b.x, vy, b.z)
    print(string.format("  %-8s %s %s", b.key, tostring(ok), msg))
  end
  if not DRY then idx[name] = i; saveIndex(idx) end
  print("saved. Note: Billy's cargo is NOT part of a state (load empties it).")

elseif cmd == "load" then
  local i = assert(idx[name], "no state named '" .. name .. "' (penstate list)")
  local vy = VAULT_Y0 - i
  print(string.format("== load '%s' from vault layer y=%d %s", name, vy, DRY and "(dry)" or ""))
  local rid = w.getBlockId(ROBOT.x, ROBOT.y, ROBOT.z)
  if rid ~= ROBOT.id then
    print(string.format("  !! Billy is not on the Charger (block id %d at %d,%d,%d); not loading", rid,
      ROBOT.x, ROBOT.y, ROBOT.z))
    return
  end
  for _, b in ipairs(BLOCKS) do
    local ok, msg = copyBlock(b.x, vy, b.z, b.x, b.y, b.z)
    print(string.format("  %-8s %s %s", b.key, tostring(ok), msg))
  end
  -- Billy's cargo: IInventory slots are 1-based; slots 1-4 = tool + 3
  -- containers, main slot N = N + 4. Keep main slot 1 (honeydew).
  if DRY then
    print("  robot: would empty main slots 2..32 (IInventory 6..36)")
  else
    local n = emptyInventory(ROBOT.x, ROBOT.y, ROBOT.z, 6, 36)
    print("  robot: removed " .. n .. " items from cargo (honey slot kept)")
    local ok, err = w.insertItem("Forestry:honeydew", 4096, 0, "", DRAWER[1], DRAWER[2], DRAWER[3], 1)
    print("  honey drawer topped up: " .. tostring(ok) .. " " .. (err or ""))
  end
  print("loaded. Billy keeps his position/facing; start mc/run as usual.")
else
  print("unknown command " .. tostring(cmd))
end
