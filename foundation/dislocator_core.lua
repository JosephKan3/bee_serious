-- dislocator_core.lua: the pure (no hardware) half of Watson's foundation
-- swaps. Works out the pen layout from the dislocator's position and facing,
-- maps a mutation's "Requires X as a foundation." condition to a block in
-- the storage array, and picks the storage cell to swap in.
--
-- Layout (the old pen and Watson's new pen are built the same way):
--   dislocator           the Transvector Dislocator, at the user's position
--   foundation = dislocator + facing      the cell it swaps (under the apiary)
--   apiary     = foundation + up          the foundation apiary
--   lever      = dislocator + up - facing the floor lever behind it; it powers
--                                         the block under it, next to the dislocator
-- Any of foundation / apiary / lever given in the config wins over the
-- derived value.
local M = {}

-- facing name -> {dx, dz}; also accepts the dislocator's NBT orientation
-- number (ForgeDirection: 2 = north, 3 = south, 4 = west, 5 = east)
M.FACING = {
  north = { 0, -1 }, south = { 0, 1 }, west = { -1, 0 }, east = { 1, 0 },
  [2] = { 0, -1 }, [3] = { 0, 1 }, [4] = { -1, 0 }, [5] = { 1, 0 },
}

local function add(p, dx, dy, dz) return { p[1] + dx, p[2] + dy, p[3] + dz } end

-- cfg.dislocator = {x, y, z}, cfg.facing = "south" (or 2..5). An override
-- table (from `dislocate setpos`) replaces both. Returns a new table with
-- foundation / apiary / lever filled in.
-- a CLONED pen (same build, moved): every world coordinate of the config
-- shifted by off = { dx, dy, dz } (/home/foundation_offset.txt), so all
-- foundation pens share one dislocate_config.lua
function M.shift(cfg, off)
  if not off then return cfg end
  local dx, dy, dz = off[1] or 0, off[2] or 0, off[3] or 0
  local function sh(p) return p and { p[1] + dx, p[2] + dy, p[3] + dz } or nil end
  local out = {}
  for k, v in pairs(cfg) do out[k] = v end
  for _, k in ipairs({ "dislocator", "home", "view", "foundation", "apiary", "lever" }) do out[k] = sh(cfg[k]) end
  if cfg.cruiseY then out.cruiseY = cfg.cruiseY + dy end
  out.storage = {}
  for i, c in ipairs(cfg.storage or {}) do out.storage[i] = sh(c) end
  out.blocks = {}
  for key, b in pairs(cfg.blocks or {}) do
    local nb = {}
    for k, v in pairs(b) do nb[k] = v end
    nb.homeCell = sh(b.homeCell)
    out.blocks[key] = nb
  end
  return out
end

function M.resolve(cfg, override)
  local out = {}
  for k, v in pairs(cfg) do out[k] = v end
  if override and override.dislocator then
    out.dislocator, out.facing = override.dislocator, override.facing or out.facing
    out.foundation, out.apiary, out.lever = nil, nil, nil  -- re-derive for the new spot
  end
  local d = out.dislocator
  assert(type(d) == "table" and #d == 3, "dislocator position {x, y, z} missing from the config")
  local f = M.FACING[out.facing or "south"]
  assert(f, "unknown dislocator facing: " .. tostring(out.facing))
  out.foundation = out.foundation or add(d, f[1], 0, f[2])
  out.apiary = out.apiary or add(out.foundation, 0, 1, 0)
  out.lever = out.lever or add(d, -f[1], 1, -f[2])
  -- a crystal's home cell must be one of the array cells
  for key, b in pairs(out.blocks or {}) do
    if b.homeCell then
      local ok = false
      for _, c in ipairs(out.storage or {}) do
        if c[1] == b.homeCell[1] and c[2] == b.homeCell[2] and c[3] == b.homeCell[3] then ok = true end
      end
      assert(ok, key .. ".homeCell is not one of the storage cells")
    end
  end
  return out
end

-- every storage cell must be in the dislocator's reach (16 on each axis)
function M.inReach(d, p)
  for i = 1, 3 do
    if math.abs(p[i] - d[i]) > 16 then return false end
  end
  return true
end

-- "Requires Block of Zinc as a foundation." -> "Block of Zinc"
function M.foundationOf(cond)
  return tostring(cond):match("^Requires (.+) as a foundation%.$")
end

-- the block key in cfg.blocks whose label is the condition's block, or nil
function M.blockFor(blocks, cond)
  local label = M.foundationOf(cond)
  if not label then return nil end
  for key, b in pairs(blocks) do
    if b.label == label then return key end
  end
  return nil, label
end

-- the foundation block keys a mutation's conditions need ({} = none)
-- and any foundation the array has no block for
function M.needs(blocks, conds)
  local want, missing = {}, {}
  for _, c in ipairs(conds or {}) do
    local key, label = M.blockFor(blocks, c)
    if key then want[#want + 1] = key elseif label then missing[#missing + 1] = label end
  end
  return want, missing
end

-- which key a world block (geolyzer name + metadata) is; nil = not ours
function M.keyOf(blocks, name, meta)
  for key, b in pairs(blocks) do
    if b.name == name and (b.meta == nil or b.meta == meta) then return key end
  end
  return nil
end

-- cells = { {pos=, name=, meta=}, ... } as Watson saw them. The cell
-- holding block `key`, or nil.
function M.cellWith(blocks, cells, key)
  local b = blocks[key]
  for _, c in ipairs(cells) do
    if c.name == b.name and (b.meta == nil or c.meta == b.meta) then return c end
  end
  return nil
end

local function samePos(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] end

-- The swaps (array cell positions, in order) that make `want` the foundation
-- when `current` is (nil = unknown: treated as an ordinary block).
-- CRYSTAL RULE: a block with a homeCell (a crystal cluster) only ever sits in
-- its home cell or in the foundation. Leaving the foundation it goes HOME
-- first (that swap brings back whatever was parked there); coming in, it is
-- taken from its home cell. So it is never moved next to a block that moves.
-- Returns the list, or nil + why.
function M.plan(blocks, cells, current, want)
  if not blocks[want or ""] then return nil, "unknown block " .. tostring(want) end
  if current == want then return {} end
  local view = {}
  for i, c in ipairs(cells) do view[i] = { pos = c.pos, name = c.name, meta = c.meta } end
  local function at(pos)
    for _, c in ipairs(view) do if samePos(c.pos, pos) then return c end end
  end
  local steps = {}
  local cur = current and blocks[current]
  if cur and cur.homeCell then
    local h = at(cur.homeCell)
    if not h then return nil, current .. "'s home cell is not an array cell" end
    if h.name == "air" then return nil, current .. "'s home cell is empty" end
    steps[#steps + 1] = cur.homeCell
    local parked = M.keyOf(blocks, h.name, h.meta)
    h.name, h.meta = cur.name, cur.meta          -- the crystal is home again
    if parked == want then return steps end
  end
  local w = blocks[want]
  local src
  if w.homeCell then
    src = at(w.homeCell)
    if not (src and src.name == w.name and (w.meta == nil or src.meta == w.meta)) then
      return nil, want .. " is not in its home cell " .. table.concat(w.homeCell, " ")
    end
  else
    src = M.cellWith(blocks, view, want)
    if not src then return nil, "no " .. want .. " in any array cell" end
  end
  steps[#steps + 1] = src.pos
  return steps
end

-- the facing (0 N, 1 E, 2 S, 3 W) from the view cell toward the foundation
function M.viewFacing(view, foundation)
  local dx, dz = foundation[1] - view[1], foundation[3] - view[3]
  assert(math.abs(dx) + math.abs(dz) == 1 and view[2] == foundation[2], "view must be beside the foundation")
  if dz < 0 then return 0 elseif dx > 0 then return 1 elseif dz > 0 then return 2 else return 3 end
end

return M
