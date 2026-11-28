-- dumpstate.lua: read-only snapshot of every bee-relevant inventory in the
-- test pen, via the Debug Card, written as JSON to /home/manhat/pen_state.json
-- (host-readable; format it with tools/world/pen_report.py).
--
-- Usage on the Debug Card computer:  dumpstate
-- Never modifies anything.
local component = require("component")
local w = component.debug.getWorld()

local BLOCKS = {
  {name = "chest(0,3)",   x = -221, y = 78, z = -11},
  {name = "chest(1,3)",   x = -221, y = 78, z = -12},
  {name = "site1",        x = -220, y = 78, z = -13},
  {name = "site2",        x = -219, y = 78, z = -15},
  {name = "honeyDrawer",  x = -220, y = 78, z = -11},
  {name = "charger",      x = -218, y = 78, z = -11},
  {name = "fresh(0,3)",   x = -216, y = 78, z = -8},
  {name = "freshSite1",   x = -215, y = 78, z = -10},
  {name = "resetChest",   x = -217, y = 78, z = -4},
}
local ROBOT_ID = 2745

-- typed NBT ({type=,value=}) -> plain Lua value
local function plain(node)
  local t, v = node.type, node.value
  if t == 10 then
    local o = {}
    for k, n in pairs(v) do o[k] = plain(n) end
    return o
  elseif t == 9 then
    local a = {}
    for i, n in ipairs(v) do a[i] = plain(n) end
    return a
  end
  return v
end

-- minimal STREAMING JSON writer: writes straight to the file handle so a
-- robot full of genome-tagged bees never has to fit in memory as one
-- string (that ran the 2 MB computer out of memory).
local function jstr(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end
local function emit(f, v)
  local t = type(v)
  if t == "nil" then f:write("null")
  elseif t == "boolean" then f:write(tostring(v))
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then f:write("0")
    else f:write(string.format("%.17g", v)) end
  elseif t == "string" then f:write(jstr(v))
  elseif t == "table" then
    local n = #v
    if n > 0 or next(v) == nil then
      f:write("[")
      for i = 1, n do if i > 1 then f:write(",") end; emit(f, v[i]) end
      f:write("]")
    else
      f:write("{")
      local first = true
      for k, x in pairs(v) do
        if not first then f:write(",") end
        first = false
        f:write(jstr(tostring(k)), ":")
        emit(f, x)
      end
      f:write("}")
    end
  else f:write("null") end
end

-- Stream every ItemStack-looking compound under a typed NBT node straight to
-- the file. The earlier version built a plain() copy of each block's whole
-- tree, which ran the 2 MB Debug Card computer out of memory once both
-- chests held ~100 genome-tagged stacks.
local function streamItems(f, node, path, first)
  if type(node) ~= "table" then return first end
  if node.type == 10 then
    local v = node.value
    -- OC robot cargo: {slot=<0-based int>, item={...ItemStack}}. The robot
    -- inventory's first 4 internal slots are the tool + 3 container slots,
    -- so main-inventory slot N (what robot.select(N) sees) = internal - 3.
    if v.item and v.item.type == 10 and v.slot then
      local it = plain(v.item)
      it.Slot = v.slot.value
      local s = v.slot.value - 3
      if not first then f:write(",") end
      emit(f, {path = path, item = it, robotSlot = s >= 1 and s or nil,
               equipSlot = s < 1 and v.slot.value or nil})
      return false
    end
    -- vanilla ItemStack (id+Count) or Storage Drawers slot (Item+Count)
    if v.Count and ((v.id and (v.id.type == 2 or v.id.type == 8)) or v.Item) then
      if not first then f:write(",") end
      emit(f, {path = path, item = plain(node)})
      return false
    end
    for k, n in pairs(v) do first = streamItems(f, n, path .. "/" .. k, first) end
  elseif node.type == 9 then
    for i, n in ipairs(node.value) do first = streamItems(f, n, path .. "[" .. i .. "]", first) end
  end
  return first
end

local function snapshot(f, name, x, y, z)
  f:write("{")
  emit(f, "name"); f:write(":"); emit(f, name)
  f:write(string.format(',"x":%d,"y":%d,"z":%d,"blockId":%d,"meta":%d', x, y, z,
    w.getBlockId(x, y, z) or -1, w.getMetadata(x, y, z) or -1))
  local nbt = w.getTileNBT(x, y, z)
  if nbt then
    f:write(',"te":'); emit(f, nbt.value.id and nbt.value.id.value or "?")
    f:write(',"items":[')
    streamItems(f, nbt, "", true)
    f:write("]")
  end
  f:write("}")
  nbt = nil
  os.sleep(0) -- OpenOS has no collectgarbage; yielding lets OC run its GC
end

local f = assert(io.open("/home/manhat/pen_state.json", "w"))
-- robots FIRST: if a huge chest still exhausts memory, the cargo is on disk
f:write('{"time":', tostring(os.time()), ',"robots":[')
-- the robot flies at y79; search well beyond the pen so a robot that has
-- wandered off (dead-reckoning/facing errors) still shows up
local nRobots = 0
for x = -226, -206 do
  for z = -20, -2 do
    if w.getBlockId(x, 79, z) == ROBOT_ID then
      if nRobots > 0 then f:write(",") end
      snapshot(f, "robot", x, 79, z)
      nRobots = nRobots + 1
    end
  end
end
f:write('],"blocks":[')
f:flush()
for i, b in ipairs(BLOCKS) do
  if i > 1 then f:write(",") end
  snapshot(f, b.name, b.x, b.y, b.z)
  f:flush()
end
f:write("]}")
f:close()
print(string.format("pen_state.json written: %d robot(s), %d blocks; free mem %d",
  nRobots, #BLOCKS, require("computer").freeMemory()))
