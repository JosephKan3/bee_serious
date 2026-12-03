--[[
  mc/stage2/layout_core.lua -- pure rules for the STAGE 2 (alveary) pen setup
  scan (user, 2026-12-02). mc/stage2/layout_scan.lua drives the robot with
  these; everything here is testable off-hardware.

  Frame: the legacy nav frame, origin = the robot's cell on its charger.
    z = forward (the way the robot faces on the charger), x = right,
    dy = blocks above the flight layer (0 = flight layer, -1 = the chest /
    stock layer it scans below itself, +1 = where it touches an alveary).
  Directions: 0 = +z (forward), 1 = +x (right), 2 = -z, 3 = -x; turning
  right adds 1. (legacy bee_keeper_nav's internal facing = dir + 1.)

  Layout rules from the user:
    * an alveary is a 3x3x3 block; at the flight layer its ring is
      ExtraBees electrical stimulators, so the robot rises 1 (dy +1) to touch a
      plain Forestry alveary block (inventory access)
    * a specialty alveary has a transvector dislocator BEHIND it (the side
      away from the charger = +z), 2 below the flight layer, under the back
      row's middle column; the lever is on its right as seen from behind
      (facing back toward the charger, -z, right is -x):

          charger side (-z)
          A A A          A = alveary above
          A A A
          A D L          D = dislocator (faces the foundation under the centre)
          . 1 2          1 = Air1 (bind the dislocator), 2 = Air2 (flip the lever)
--]]

local M = {}

M.DX = { [0] = 0, 1, 0, -1 }
M.DZ = { [0] = 1, 0, -1, 0 }

function M.key(x, z, dy) return x .. "," .. z .. "," .. (dy or 0) end
function M.step(x, z, dir) return x + M.DX[dir], z + M.DZ[dir] end
-- direction from (x,z) to the adjacent (tx,tz), or nil
function M.dirTo(x, z, tx, tz)
  for d = 0, 3 do if x + M.DX[d] == tx and z + M.DZ[d] == tz then return d end end
end

-- ------------------------------------------------------------ the scan box
-- box = { minX, maxX, minZ, maxZ } (inclusive). The charger cell is (0,0).
function M.box(forward, left, right)
  return { minX = -(left or 0), maxX = right or 0, minZ = 0, maxZ = forward or 0 }
end
function M.inBox(b, x, z) return x >= b.minX and x <= b.maxX and z >= b.minZ and z <= b.maxZ end

-- boustrophedon sweep: rows along z (forward), stepping x from the charger's
-- column outward (left side first, then right), so the first row is the one
-- above the charger's chest row
function M.sweepOrder(b)
  local cols = {}
  for x = 0, b.minX, -1 do cols[#cols + 1] = x end
  for x = 1, b.maxX do cols[#cols + 1] = x end
  local cells, flip = {}, false
  for _, x in ipairs(cols) do
    if not flip then for z = b.minZ, b.maxZ do cells[#cells + 1] = { x, z } end
    else for z = b.maxZ, b.minZ, -1 do cells[#cells + 1] = { x, z } end end
    flip = not flip
  end
  return cells
end

-- ------------------------------------------------------------ path finding
-- BFS over the flight layer. blocked(x,z) -> true for a known obstacle;
-- unknown cells count as free (the walk finds out). Returns the cell list
-- from the first step to the goal ({} when already there), or nil.
function M.path(b, fx, fz, tx, tz, blocked)
  if fx == tx and fz == tz then return {} end
  local start, goal = M.key(fx, fz), M.key(tx, tz)
  local prev, queue, head = { [start] = false }, { { fx, fz } }, 1
  while queue[head] do
    local c = queue[head]; head = head + 1
    for d = 0, 3 do
      local nx, nz = M.step(c[1], c[2], d)
      local k = M.key(nx, nz)
      if prev[k] == nil and M.inBox(b, nx, nz) and not blocked(nx, nz) then
        prev[k] = c
        if k == goal then
          local out, cur = {}, { nx, nz }
          while cur do
            table.insert(out, 1, cur)
            local p = prev[M.key(cur[1], cur[2])]
            if p and M.key(p[1], p[2]) == start then break end
            cur = p or nil
          end
          return out
        end
        queue[#queue + 1] = { nx, nz }
      end
    end
  end
  return nil
end

-- ------------------------------------------------------------ block names
local function lower(s) return tostring(s or ""):lower() end
function M.isAlveary(name) return lower(name):find("alveary", 1, true) ~= nil end
function M.isDislocator(name) return lower(name):find("dislocator", 1, true) ~= nil end
function M.isLever(name) return lower(name):find("lever", 1, true) ~= nil end
function M.isLamp(name) return lower(name):find("redstone_lamp", 1, true) ~= nil end
function M.isAir(name) local n = lower(name) return n == "" or n == "minecraft:air" end

-- pen furniture that is never a mutation block (flowers, signs, the wall,
-- the glass floor, fluid tanks feeding the hygroregulators, cables, ...)
M.IGNORE = { "flower", "sign", "ceramic", "glass", "grass", "dirt", "fluid", "tank",
  "cable", "charger", "slab", "conduit", "pipe", "torch" }
-- the stone between the stock blocks: a filler, never a target (user 2026-12-02)
M.FILLER = { "minecraft:stone" }

-- what the block below a sweep cell is. invSize: inventory_controller size
-- (nil = no inventory). Returns "inventory" | "trash" | "alveary" | "lever" | "lamp" |
-- "dislocator" | "filler" | "ignore" | "stock" | "air"
function M.classifyBelow(name, invSize, ignore)
  if M.isAir(name) then return "air" end
  if M.isAlveary(name) then return "alveary" end
  -- the charger has a slot (tablets) but is not storage
  if lower(name):find("charger", 1, true) then return "ignore" end
  -- a trash can is an inventory too: never ask its role
  if lower(name):find("trash", 1, true) then return "trash" end
  if invSize and invSize > 0 then return "inventory" end
  if M.isLever(name) then return "lever" end
  if M.isLamp(name) then return "lamp" end
  if M.isDislocator(name) then return "dislocator" end
  local n = lower(name)
  for _, f in ipairs(M.FILLER) do if n == f then return "filler" end end
  for _, p in ipairs(ignore or M.IGNORE) do
    if n:find(p, 1, true) then return "ignore" end
  end
  return "stock"
end

-- ------------------------------------------------------------ alvearies
-- footprint = the bounding box of the alveary cells the trace touched
function M.footprint(cells)
  local f
  for _, c in ipairs(cells) do
    if not f then f = { minX = c[1], maxX = c[1], minZ = c[2], maxZ = c[2] }
    else
      f.minX, f.maxX = math.min(f.minX, c[1]), math.max(f.maxX, c[1])
      f.minZ, f.maxZ = math.min(f.minZ, c[2]), math.max(f.maxZ, c[2])
    end
  end
  if f then
    f.w, f.d = f.maxX - f.minX + 1, f.maxZ - f.minZ + 1
    f.cx, f.cz = math.floor((f.minX + f.maxX) / 2), math.floor((f.minZ + f.maxZ) / 2)
  end
  return f
end
function M.inFootprint(f, x, z) return x >= f.minX and x <= f.maxX and z >= f.minZ and z <= f.maxZ end

-- the flight-layer cells next to the footprint, front (charger side) first:
-- { x, z, dir } with dir = the way to face to touch the alveary
function M.accessCells(f)
  return {
    { f.cx, f.minZ - 1, 0 },  -- front (the charger's side)
    { f.minX - 1, f.cz, 1 },  -- left side
    { f.maxX + 1, f.cz, 3 },  -- right side
    { f.cx, f.maxZ + 1, 2 },  -- back
  }
end

-- the expected dislocator rig behind the alveary (see the header drawing)
function M.backRig(f)
  local x, z = f.cx, f.maxZ
  return {
    dislocator = { x = x, z = z, dy = -2 },
    lever = { x = x - 1, z = z, dy = -2 },
    foundation = { x = x, z = f.cz, dy = -2 },  -- the block the dislocator swaps
    air1 = { x = x, z = z + 1, dy = -2 },
    air2 = { x = x - 1, z = z + 1, dy = -2 },
  }
end

-- chest roles (the same keys as mc/setup; kept here so an older deployed
-- bee_keeper_setup without o/i/m/r can't reject them). nil = re-ask
M.ROLES = { h = "honey", p = "product", s = "storage", b = "bank",
  o = "output", i = "input", m = "menu", r = "request" }
function M.parseRole(line, guess)
  local k = lower(line):gsub("^%s+", ""):gsub("%s+$", "")
  if k == "" then return guess end
  return M.ROLES[k:sub(1, 1)]
end

M.TYPES = { p = "pure", c = "cold", i = "cold", h = "hot", n = "hot", w = "warm", d = "warm" }
M.TYPE_LABEL = { pure = "pure breeder", cold = "icy/cold", hot = "hot/arid/nether", warm = "warm/damp" }
-- the user's answer at an alveary's beep; blank = pure breeder; nil = re-ask
function M.parseType(line)
  local k = lower(line):gsub("^%s+", ""):gsub("%s+$", "")
  if k == "" then return "pure" end
  return M.TYPES[k:sub(1, 1)]
end

-- ------------------------------------------------------------ earlier answers
-- the earlier scan's answers (a stage 2 sites file): reused, not re-asked
function M.prevRole(prev, x, z)
  if not prev then return nil end
  for _, r in ipairs(prev.roles or {}) do
    if r.x == x and r.z == z then return r.role end
  end
  -- an older file without `roles`: read the role back from the positions
  local function at(p) return p and p.x == x and p.z == z end
  local function inList(l) for _, p in ipairs(l or {}) do if at(p) then return true end end end
  if at(prev.requestPos) then return "request" end
  if at(prev.menuPos) then return "menu" end
  if at(prev.outputPos) then return "output" end
  if at(prev.inputPos) then return "input" end
  if at(prev.honeyStoragePos) then return "honey" end
  if inList(prev.productPositions) then return "product" end
  if inList(prev.bankStoragePositions) then return "bank" end
  if inList(prev.storagePositions) then return "storage" end
end
function M.prevType(prev, f)
  for _, a in ipairs(prev and prev.alvearies or {}) do
    local g = a.fp
    if g and g.minX == f.minX and g.maxX == f.maxX and g.minZ == f.minZ and g.maxZ == f.maxZ then
      return a.type
    end
  end
end

-- ------------------------------------------------------------ the saved layout
-- the sites-file fields mc/run and mc/features already read (chest roles,
-- honey, products, lamp lever) plus the stage 2 additions. roles: list of
-- { x, z, role } from the role prompt.
function M.buildSaved(res)
  local saved = { stage = 2, sites = {}, storagePositions = {}, bankStoragePositions = {},
    productPositions = {}, box = res.box, alvearies = res.alvearies or {},
    stock = res.stock or {}, fillers = res.fillers or {}, lampPos = res.lamp,
    lampLeverPos = res.lampLever, trashPos = res.trash, blocked = res.blockedList or {}, roles = res.roles or {} }
  for _, r in ipairs(res.roles or {}) do
    local p = { x = r.x, z = r.z }
    if r.role == "storage" then table.insert(saved.storagePositions, p)
    elseif r.role == "bank" then
      table.insert(saved.storagePositions, p); table.insert(saved.bankStoragePositions, p)
    elseif r.role == "product" then table.insert(saved.productPositions, p)
    elseif r.role == "honey" then saved.honeyStoragePos = saved.honeyStoragePos or p
    elseif r.role == "output" then saved.outputPos = saved.outputPos or p
    elseif r.role == "input" then saved.inputPos = saved.inputPos or p
    elseif r.role == "menu" then saved.menuPos = saved.menuPos or p
    elseif r.role == "request" then saved.requestPos = saved.requestPos or p end
  end
  saved.storagePos = saved.storagePositions[1]
  if #saved.bankStoragePositions == 0 then saved.bankStoragePositions = nil end
  if #saved.productPositions == 0 then saved.productPositions = nil end
  return saved
end

return M
