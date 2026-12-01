-- dislocator.lua: Watson's foundation swaps with the Transvector Dislocator, as
-- a module. foundation/dislocate.lua is the command line; mc/run's world calls
-- ensure() right before it loads the foundation apiary.
--
--   local D = require("foundation.dislocator")
--   local cfg = D.config()          -- dislocate_config.lua + the setpos override, resolved
--   local ops = D.new(cfg, { robot = robot, geo = geolyzer, sides = sides, facing = 3 })
--   ops.ensure("zinc")              -- starts AND ends on cfg.home, facing `facing`
--                                   -- (0 north, 1 east, 2 south, 3 west)
--
-- The layout comes from dislocator_core.resolve: foundation = the cell the
-- dislocator faces, apiary on it, lever on the floor behind it.
--
-- Watson does all the binding himself. Thaumic Tinkerer's binder is single-use
-- (ItemConnector.onItemUse):
--   * binder empty  + use on the dislocator -> binder links to the dislocator
--   * binder linked + use on a block (<=16 away) -> the DISLOCATOR is bound to
--     that block and the binder is empty again
-- The dislocator keeps its binding after a swap; only the binder empties.
--
-- A swap (tested 2026-11-30), every use done with robot.useDown from the cell
-- directly above (NOT robot.use(sides.down): that clicks the block IN FRONT,
-- its "side" argument only picks which face):
--   1. sneak-use the target block: spends a link the binder may still hold
--   2. plain use on the dislocator: binder linked
--   3. sneak-use the target block: dislocator bound to it, binder empty
--   4. from the air cell above the dislocator, facing the lever, flick the
--      lever on (rising edge = swap) and off, so it rests off for next time
-- The old foundation lands in the storage cell. Watson cannot see the
-- foundation (the apiary is on it), so STATE_FILE remembers which block he
-- swapped in last.
local C = require("foundation.dislocator_core")

local M = {}
M.CONFIG_FILE = "/home/foundation/dislocate_config.lua"
M.POS_FILE = "/home/dislocator_pos.txt"
M.STATE_FILE = "/home/foundation_state.txt"
-- a cloned pen: { dx, dy, dz } added to every config coordinate (C.shift)
M.OFFSET_FILE = "/home/foundation_offset.txt"

local function readTable(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = require("serialization").unserialize(f:read("*a"))
  f:close()
  return t
end

local function writeTable(path, t)
  local f = assert(io.open(path, "w"))
  f:write(require("serialization").serialize(t))
  f:close()
end
M.readTable, M.writeTable = readTable, writeTable

function M.config()
  return C.resolve(C.shift(dofile(M.CONFIG_FILE), readTable(M.OFFSET_FILE)), readTable(M.POS_FILE))
end

-- which block (config key) is the foundation now, as far as Watson knows
function M.current()
  local st = readTable(M.STATE_FILE)
  return st and not st.broken and st.key or nil
end

-- set when a check after a swap found the wrong block (e.g. a crystal cluster
-- broke and left the slot empty): foundation work STOPS until the user fixes
-- the slot and runs `dislocate clear` (or `dislocate setpos`)
function M.broken()
  local st = readTable(M.STATE_FILE)
  return st and st.broken or nil
end

-- facing: 0 = north (-z), 1 = east (+x), 2 = south (+z), 3 = west (-x)
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = -1, 0, 1, 0 }

function M.new(cfg, hw)
  local robot, geo, sides = hw.robot, hw.geo, hw.sides
  local startFacing = hw.facing or 3
  local pos = { x = cfg.home[1], y = cfg.home[2], z = cfg.home[3] }
  local facing = startFacing
  local ops = {}

  local function try(fn, what)
    for i = 1, 10 do
      local ok, why = fn()
      if ok then return true end
      print(("  %s blocked (%s), retry %d"):format(what, tostring(why), i))
      os.sleep(1)
    end
    error(what .. " failed at " .. pos.x .. " " .. pos.y .. " " .. pos.z)
  end

  local function face(f)
    while facing ~= f do
      if (f - facing) % 4 == 1 then robot.turnRight(); facing = (facing + 1) % 4
      else robot.turnLeft(); facing = (facing + 3) % 4 end
    end
  end

  local function step(f)
    face(f)
    try(robot.forward, "forward")
    pos.x, pos.z = pos.x + DX[f], pos.z + DZ[f]
  end

  local function vert(ty)
    while pos.y < ty do try(robot.up, "up"); pos.y = pos.y + 1 end
    while pos.y > ty do try(robot.down, "down"); pos.y = pos.y - 1 end
  end

  -- fly at cruise height to (x, z), then drop/climb to y
  local function moveTo(x, y, z)
    if pos.x ~= x or pos.z ~= z then vert(cfg.cruiseY) end
    while pos.x < x do step(1) end
    while pos.x > x do step(3) end
    while pos.z < z do step(2) end
    while pos.z > z do step(0) end
    vert(y)
  end

  local function above(b) moveTo(b[1], b[2] + 1, b[3]) end

  function ops.home()
    moveTo(cfg.home[1], cfg.home[2], cfg.home[3])
    face(startFacing)
  end

  local function below()
    local r = geo.analyze(sides.down)
    if not r or r.name == "minecraft:air" then return "air", 0 end
    return r.name, r.metadata
  end

  local function blockLabel(name, meta)
    if name == "air" then return "air" end
    return C.keyOf(cfg.blocks, name, meta) or (name .. ":" .. tostring(meta))
  end

  -- stand next to block b on the side given by facing f (ends facing it)
  local function beside(b, f)
    moveTo(b[1] - DX[f], b[2], b[3] - DZ[f])
    face(f)
  end

  local function useFront(what, sneaky)
    local ok, why = robot.use(sides.front, sneaky)
    print(("  %s -> %s %s"):format(what, tostring(ok), tostring(why)))
    return ok
  end

  -- the lever is reached from the air cell above the dislocator, facing it
  local function leverSide()
    local l, d = cfg.lever, cfg.dislocator
    local dx, dz = l[1] - d[1], l[3] - d[3]
    if dz < 0 then return 0 elseif dx > 0 then return 1 elseif dz > 0 then return 2 else return 3 end
  end

  local function leverOn()
    local r = geo.analyze(sides.front)
    return r and (r.metadata or 0) >= 8      -- lever meta bit 8 = on
  end

  function ops.restLever()
    beside(cfg.lever, leverSide())
    if leverOn() then useFront("lever was on: off", false); os.sleep(1) end
  end

  function ops.flick()
    ops.restLever()
    useFront("lever on (swap)", false); os.sleep(1)
    useFront("lever off", false); os.sleep(1)
    if leverOn() then error("lever still on after the flick") end
  end

  local function useBelow(what, sneaky)
    local ok, why = robot.useDown(sides.up, sneaky)
    print(("  %s -> %s %s"):format(what, tostring(ok), tostring(why)))
    return ok
  end

  -- look at the foundation from cfg.view (an air cell beside it): name, meta
  function ops.viewFoundation()
    if not cfg.view then return nil end
    local from = { x = pos.x, y = pos.y, z = pos.z }
    moveTo(cfg.view[1], cfg.view[2], cfg.view[3])
    face(C.viewFacing(cfg.view, cfg.foundation))
    local r = geo.analyze(sides.front)
    local n, m = (r and r.name ~= "minecraft:air") and r.name or "air", r and r.metadata or 0
    -- RETRACE the way in (up, z, then x; moveTo went x then z): only cells
    -- Watson has just stood in. The plain x-first path out is not always
    -- open (tested 2026-11-30: (-185,79,6) -> east "impossible move").
    vert(cfg.cruiseY)
    while pos.z < from.z do step(2) end
    while pos.z > from.z do step(0) end
    while pos.x < from.x do step(1) end
    while pos.x > from.x do step(3) end
    vert(from.y)
    return n, m
  end

  -- swap the block at t in; returns the label of what came out
  function ops.dislocate(t)
    local d = cfg.dislocator
    if not C.inReach(d, t) then error("block is more than 16 from the dislocator") end
    above(t)
    local before, bm = below()
    print("block at " .. table.concat(t, " ") .. ": " .. blockLabel(before, bm))
    if before == "air" then error("nothing to move there") end

    useBelow("spend any old link on the block", true)
    above(d)
    useBelow("link binder to dislocator", false)
    above(t)
    useBelow("bind dislocator to block", true)
    ops.flick()
    os.sleep(1)

    above(t)
    local after, am = below()
    print("now at " .. table.concat(t, " ") .. ": " .. blockLabel(after, am))
    if after == before and am == bm then
      error("no swap happened (lever / dislocator facing?)")
    end
    -- CHECK the foundation itself: a crystal cluster that breaks in transit
    -- leaves the slot empty, and the mutation must not be loaded then
    local fn, fm = ops.viewFoundation()
    if fn and (fn ~= before or (fm ~= bm and C.keyOf(cfg.blocks, before, bm) ~= C.keyOf(cfg.blocks, fn, fm))) then
      local why = "foundation check: expected " .. blockLabel(before, bm) .. ", found " .. blockLabel(fn, fm)
      writeTable(M.STATE_FILE, { broken = why })
      error(why)
    end
    writeTable(M.STATE_FILE, { key = C.keyOf(cfg.blocks, before, bm), name = before, meta = bm })
    print(blockLabel(before, bm) .. " is under the apiary" .. (fn and " (checked)" or "") ..
      "; the old foundation (" .. blockLabel(after, am) .. ") is in its cell")
    return blockLabel(after, am)
  end

  function ops.look()
    local seen = {}
    for _, c in ipairs(cfg.storage) do
      above(c)
      local n, m = below()
      seen[#seen + 1] = { pos = c, name = n, meta = m }
      print(table.concat(c, " ") .. ": " .. blockLabel(n, m))
    end
    print("foundation (last swapped in): " .. tostring(M.current() or "unknown"))
    return seen
  end

  -- the swaps that bring `key` in (dislocator_core.plan: a crystal goes
  -- back to its home cell first), done one by one
  function ops.swapIn(key)
    local cells = ops.look()
    local cur = M.current()
    if not cur and cfg.view then          -- unknown: look (a crystal must go home)
      cur = C.keyOf(cfg.blocks, ops.viewFoundation())
    end
    if cur == key then return end
    local steps, why = C.plan(cfg.blocks, cells, cur, key)
    if not steps then error(why) end
    for _, pos in ipairs(steps) do ops.dislocate(pos) end
  end

  -- make `key` the foundation (no trip if it already is). Always ends home.
  -- Returns true, or false + the error (Watson is sent home either way).
  function ops.ensure(key)
    assert(cfg.blocks[key or ""], "unknown block " .. tostring(key))
    local broke = M.broken()
    if broke then return false, "STOPPED (" .. tostring(broke) .. "): fix the slot, then `dislocate clear`" end
    if M.current() == key then return true, "already" end
    local ok, err = pcall(ops.swapIn, key)
    local hok, herr = pcall(ops.home)
    if not ok then return false, err end
    if not hok then return false, "swapped, but not home: " .. tostring(herr) end
    return true, "swapped"
  end

  return ops
end

-- ---- mc/run glue ----------------------------------------------------------
-- The relative (Nav) site position of the foundation apiary. Nav's frame:
-- +z = the way the robot faced at home, +x = to its right; the robot starts
-- on cfg.home facing cfg.homeFacing (west in every pen so far).
local DIRS = { north = 0, east = 1, south = 2, west = 3 }
function M.siteOf(cfg)
  local hf = DIRS[cfg.homeFacing or "west"]
  local fx, fz = DX[hf], DZ[hf]                 -- forward
  local rx, rz = DX[(hf + 1) % 4], DZ[(hf + 1) % 4]  -- right
  local wx, wz = cfg.apiary[1] - cfg.home[1], cfg.apiary[3] - cfg.home[3]
  -- world offset = relZ * forward + relX * right; forward and right are unit
  -- axis vectors at right angles, so project
  return { x = wx * rx + wz * rz, z = wx * fx + wz * fz }
end

-- Nav's facing (1 = the home facing, clockwise) -> this module's 0..3
function M.worldFacing(cfg, navFacing)
  return (DIRS[cfg.homeFacing or "west"] + (navFacing - 1)) % 4
end

return M
