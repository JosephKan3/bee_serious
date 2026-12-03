--[[
  mc/stage2/foundation2.lua -- FOUNDATION swaps in an alveary pen (stage 2,
  user 2026-12-02: "Is transvector dislocation working?" ... "Yes, build it").

  Every specialty alveary the setup scan found a rig for (mc/stage2/
  layout_scan.findRigs) has, two below the flight layer behind it:
    dislocator  (cx, maxZ, -2)  faces the foundation (cx, cz, -2) under the
                                alveary's centre
    lever       (cx-1, maxZ, -2)
    air1        (cx, maxZ+1, -2) -> from here, facing the dislocator, BIND it
    air2        (cx-1, maxZ+1, -2) -> from here, facing the lever, FLICK it
  The blocks to swap in are the pen's STOCK column (the scan's `stock`, one
  below the flight layer), read and bound from the cell above.

  A swap (the Thaumic Tinkerer binder sequence of foundation/dislocator.lua):
    1. above the stock cell: sneak-use it (spends any link the binder holds)
    2. Air1: plain use on the dislocator -> binder linked
    3. above the stock cell: sneak-use it -> dislocator bound to that block
    4. Air2: lever on (the swap), then off, so it rests off
    5. above the stock cell: the old foundation must be there now
  The binder: a transvector binder in cargo is equipped first (into the tool
  slot); with none in cargo the robot uses what it already holds.

  State (/home/foundation2_state.dat): which block sits under each rigged
  alveary (unknown at first = the pen's filler) and what each stock cell holds
  (the scan's stock, updated by every swap).

  Crystal clusters (Thaumcraft blockCrystal) are ordinary stock blocks here:
  the alveary pens were built so they keep a solid block to hang on in the
  stock column and under the alvearies (user 2026-12-02: "The pen WAS built
  for it"), so Watson's homeCell rule does not apply.
--]]
local M = {}

M.STATE_FILE = "/home/foundation2_state.dat"

-- block keys: label = the condition text ("Requires <label> as a
-- foundation."), name/meta = the world block (foundation/dislocate_config.lua)
M.BLOCKS = {
  clay      = { label = "Clay", name = "minecraft:clay" },
  coal      = { label = "Block of Coal", name = "minecraft:coal_block" },
  redstone  = { label = "Block of Redstone", name = "minecraft:redstone_block" },
  lapis     = { label = "Lapis Lazuli Block", name = "minecraft:lapis_block" },
  iron      = { label = "Block of Iron", name = "minecraft:iron_block" },
  copper    = { label = "Copper Block", name = "gregtech:gt.blockmetal2", meta = 7 },
  tin       = { label = "Tin Block", name = "gregtech:gt.blockmetal7", meta = 7 },
  nickel    = { label = "Block of Nickel", name = "gregtech:gt.blockmetal5", meta = 4 },
  zinc      = { label = "Block of Zinc", name = "gregtech:gt.blockmetal8", meta = 6 },
  aluminium = { label = "Block of Aluminum", name = "gregtech:gt.blockmetal1", meta = 1 },
  titanium  = { label = "Block of Titanium", name = "gregtech:gt.blockmetal7", meta = 9 },
  salt      = { label = "Block of Salt", name = "harvestcraft:spamcompressedsaltBlockalt" },
  slime     = { label = "Congealed Green Slime", name = "TConstruct:slime.gel", meta = 1 },
  rubber    = { label = "Rubber Wood", name = "IC2:blockRubWood" },
  order     = { label = "Order Crystal Cluster", name = "Thaumcraft:blockCrystal", meta = 4 },
  entropy   = { label = "Entropy Crystal Cluster", name = "Thaumcraft:blockCrystal", meta = 5 },
}

-- ---- pure rules (the same contract as foundation/dislocator_core) ---------
function M.foundationOf(cond)
  return tostring(cond):match("^Requires (.+) as a foundation%.$")
end

function M.blockFor(blocks, cond)
  local label = M.foundationOf(cond)
  if not label then return nil end
  for key, b in pairs(blocks) do if b.label == label then return key end end
  return nil, label
end

function M.needs(blocks, conds)
  local want, missing = {}, {}
  for _, c in ipairs(conds or {}) do
    local key, label = M.blockFor(blocks, c)
    if key then want[#want + 1] = key elseif label then missing[#missing + 1] = label end
  end
  return want, missing
end

function M.keyOf(blocks, name, meta)
  for key, b in pairs(blocks) do
    if b.name == name and (b.meta == nil or b.meta == meta) then return key end
  end
  return nil
end

-- every alveary with a complete rig: { [id] = { alveary, dislocator, lever, air1, air2 } }
function M.rigs(saved)
  local out = {}
  for _, a in ipairs(saved.alvearies or {}) do
    if a.dislocator and a.lever and a.air1 and a.air2 then
      out[a.id] = { alveary = a, dislocator = a.dislocator, lever = a.lever, air1 = a.air1, air2 = a.air2 }
    end
  end
  return out
end

local function cellKey(x, z) return x .. ":" .. z end
M.cellKey = cellKey

-- the state, seeded from the scan: nothing known under the alvearies, the
-- stock column as scanned
function M.freshState(saved)
  local st = { under = {}, stock = {} }
  for _, s in ipairs(saved.stock or {}) do
    st.stock[cellKey(s.x, s.z)] = { x = s.x, z = s.z, name = s.name, meta = s.meta }
  end
  return st
end

-- the stock cell holding block `key`, or nil
function M.cellWith(state, blocks, key)
  local b = blocks[key]
  if not b then return nil end
  local best
  for _, c in pairs(state.stock) do
    if c.name == b.name and (b.meta == nil or c.meta == b.meta) then
      if not best or c.x > best.x or (c.x == best.x and c.z < best.z) then best = c end
    end
  end
  return best
end

-- the alveary id of a config.sites entry ("alv3-cold") with a rig, or nil
function M.siteId(rigs, site)
  local id = site and tonumber(tostring(site.name or ""):match("^alv(%d+)"))
  return id and rigs[id] and id or nil
end

-- dir (0 +z, 1 +x, 2 -z, 3 -x) from cell a toward b (side by side)
local function dirTo(a, b)
  if b.z > a.z then return 0 elseif b.x > a.x then return 1 elseif b.z < a.z then return 2 else return 3 end
end
M.dirTo = dirTo

-- ---- hardware --------------------------------------------------------------
-- hw = { nav = nav2 instance, robot = robot library, geo = geolyzer,
--        sides = sides, ic = inventory_controller, io = io, log = print,
--        sleep = os.sleep, serialization = serialization }
function M.new(saved, hw)
  local nav, robot, geo, sides = hw.nav, hw.robot, hw.geo, hw.sides
  local log = hw.log or print
  local sleep = hw.sleep or (os and os.sleep) or function() end
  local io_ = hw.io or io
  local ser = hw.serialization or require("serialization")
  local blocks = hw.blocks or M.BLOCKS
  local rigs = M.rigs(saved)
  local F = { rigs = rigs, blocks = blocks }

  local function load()
    local f = io_.open(M.STATE_FILE, "r")
    if f then
      local ok, t = pcall(ser.unserialize, f:read("*a"))
      f:close()
      if ok and type(t) == "table" and t.stock then return t end
    end
    return M.freshState(saved)
  end
  local function save(st)
    local f = io_.open(M.STATE_FILE, "w")
    if f then f:write(ser.serialize(st)); f:close() end
  end
  F.load, F.save = load, save

  local function label(name, meta)
    return M.keyOf(blocks, name, meta) or (tostring(name) .. ":" .. tostring(meta))
  end

  -- the block one below the robot (a stock cell from above)
  local function below()
    local r = geo.analyze(sides.down)
    if not r or r.name == "minecraft:air" then return "air", 0 end
    return r.name, r.metadata or 0
  end

  local function go(x, z)
    local ok, why = nav.gotoXZ(x, z)
    if not ok then error("nav to " .. x .. "," .. z .. ": " .. tostring(why), 0) end
  end

  local function drop(cell, toward)
    local ok, why = nav.dropInto(cell.x, cell.z, -(cell.dy or -2), dirTo(cell, toward))
    if not ok then error("into " .. cell.x .. "," .. cell.z .. ": " .. tostring(why), 0) end
  end

  local function use(what, down, sneaky)
    local ok, why
    if down then ok, why = robot.useDown(sides.up, sneaky) else ok, why = robot.use(sides.front, sneaky) end
    log(string.format("  [foundation] %s -> %s %s", what, tostring(ok), tostring(why or "")))
    return ok
  end

  -- a binder in cargo goes into the tool slot (equip swaps it with the tool)
  function F.equipBinder()
    local ic = hw.ic
    if not (ic and ic.equip and robot.inventorySize) then return "no inventory controller" end
    for slot = 1, robot.inventorySize() do
      local st = ic.getStackInInternalSlot(slot)
      local s = st and (tostring(st.name) .. "|" .. tostring(st.label)) or ""
      if s:find("[Bb]inder") or s:find("[Tt]ransvector") then
        robot.select(slot)
        local ok = ic.equip()
        robot.select(1)
        return ok and ("equipped from slot " .. slot) or "equip failed"
      end
    end
    return "none in cargo (using the tool slot)"
  end

  local function leverOn()
    local r = geo.analyze(sides.front)
    return r ~= nil and (r.metadata or 0) >= 8 -- lever meta bit 8 = on
  end

  -- one swap: the block in stock cell `c` goes under rig `rig`'s alveary
  local function swapIn(rig, c, st)
    go(c.x, c.z)
    local before, bm = below()
    log(string.format("  [foundation] stock (%d,%d): %s", c.x, c.z, label(before, bm)))
    if before == "air" then error("stock cell (" .. c.x .. "," .. c.z .. ") is empty", 0) end
    use("spend any old link", true, true)
    drop(rig.air1, rig.dislocator)
    if not use("link binder to the dislocator", false, false) then
      error("could not link the binder (is a transvector binder in the tool slot?)", 0)
    end
    go(c.x, c.z)
    use("bind the dislocator to the stock block", true, true)
    drop(rig.air2, rig.lever)
    if leverOn() then use("lever was on: off", false, false); sleep(1) end
    use("lever on (swap)", false, false); sleep(1)
    use("lever off", false, false); sleep(1)
    if leverOn() then error("lever still on after the flick", 0) end
    go(c.x, c.z)
    local after, am = below()
    if after == before and am == bm then error("no swap happened (dislocator binding / lever?)", 0) end
    st.stock[cellKey(c.x, c.z)] = { x = c.x, z = c.z, name = after, meta = am }
    return before, bm, after, am
  end

  -- make `key` the foundation of the alveary at `site` (a config.sites entry
  -- or an alveary id). -> true, "already" | true, "swapped" | false, why
  function F.ensure(key, site)
    local id = type(site) == "number" and site or M.siteId(rigs, site)
    local rig = id and rigs[id]
    if not rig then return false, "no dislocator rig at " .. tostring(site and site.name or site) end
    if not blocks[key or ""] then return false, "unknown foundation block " .. tostring(key) end
    local st = load()
    if st.under[id] == key then return true, "already" end
    local c = M.cellWith(st, blocks, key)
    if not c then return false, "no " .. key .. " in the stock column" end
    log("  [foundation] binder: " .. tostring(F.equipBinder()))
    local ok, b, bm, a, am = pcall(swapIn, rig, c, st)
    pcall(nav.toFlight)
    if not ok then save(st); return false, tostring(b) end
    st.under[id] = M.keyOf(blocks, b, bm) or b
    save(st)
    log(string.format("  [foundation] alveary %d: %s under it now, the old foundation (%s) is in (%d,%d)",
      id, label(b, bm), label(a, am), c.x, c.z))
    return true, "swapped"
  end

  -- read every stock cell again (after the user moved blocks)
  function F.look()
    local st = load()
    for k, c in pairs(st.stock) do
      go(c.x, c.z)
      local n, m = below()
      st.stock[k] = { x = c.x, z = c.z, name = n, meta = m }
      log(string.format("  (%d,%d): %s", c.x, c.z, label(n, m)))
    end
    save(st)
    return st
  end

  -- mc/run's world.foundation: robot_world's specialGate / foundationFor /
  -- ensureFoundation talk to this
  function F.forWorld()
    return {
      cfg = { blocks = blocks },
      core = { needs = M.needs, foundationOf = M.foundationOf },
      isSite = function(s) return M.siteId(rigs, s) ~= nil end,
      ensure = function(k, s) return F.ensure(k, s) end,
      site = { x = math.huge, z = math.huge }, -- (stage 1 field; isSite decides here)
    }
  end

  return F
end

return M
