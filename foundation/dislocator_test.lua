-- lua foundation/dislocator_test.lua (from the repo root): the swap flow
-- against a fake world (robot, geolyzer, binder, dislocator, lever).
package.path = "./?.lua;" .. package.path
package.loaded.serialization = {
  serialize = function(t)
    local parts = {}
    for k, v in pairs(t) do parts[#parts + 1] = k .. "=" .. string.format("%q", tostring(v)) end
    return "{" .. table.concat(parts, ",") .. "}"
  end,
  unserialize = function(s) return load("return " .. s)() end,
}
os.sleep = function() end
local D = require("foundation.dislocator")
local tmp = os.tmpname()
D.STATE_FILE = tmp
os.remove(tmp)

local cfgFile = dofile("foundation/dislocate_config.lua")
local cfg = require("foundation.dislocator_core").resolve(cfgFile)

local n = 0
local function check(what, cond, detail)
  n = n + 1
  assert(cond, what .. (detail and (": " .. tostring(detail)) or ""))
end

-- ---- fake world ----
local W = {}
local function k(x, y, z) return x .. "," .. y .. "," .. z end
local function set(p, name, meta) W[k(p[1], p[2], p[3])] = name and { name = name, meta = meta or 0 } or nil end
local function get(x, y, z) return W[k(x, y, z)] end
for _, c in ipairs(cfg.storage) do set(c, "minecraft:dirt") end
local function place(key, cell)
  local b = cfg.blocks[key]
  set(cfg.storage[cell], b.name, b.meta)
end
place("zinc", 3); place("clay", 5)
set(cfg.foundation, "gregtech:accelerator", 0)
set(cfg.dislocator, "ttinkerer:dislocator", 0)
set(cfg.apiary, "forestry:apiary", 0)
set(cfg.lever, "minecraft:lever", 0)
local binder, bound = nil, nil      -- binder link; dislocator binding

local r = { x = cfg.home[1], y = cfg.home[2], z = cfg.home[3], f = 3 }
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = -1, 0, 1, 0 }
local moves = 0
local function free(x, y, z) return get(x, y, z) == nil end
local robot = {
  turnRight = function() r.f = (r.f + 1) % 4 end,
  turnLeft = function() r.f = (r.f + 3) % 4 end,
  forward = function()
    local nx, nz = r.x + DX[r.f], r.z + DZ[r.f]
    if not free(nx, r.y, nz) then return false, "solid" end
    r.x, r.z = nx, nz; moves = moves + 1; return true
  end,
  up = function() if not free(r.x, r.y + 1, r.z) then return false, "solid" end r.y = r.y + 1; return true end,
  down = function() if not free(r.x, r.y - 1, r.z) then return false, "solid" end r.y = r.y - 1; return true end,
  useDown = function(_, sneaky)
    local p = { r.x, r.y - 1, r.z }
    local b = get(p[1], p[2], p[3])
    if not b then return false, "air" end
    if b.name == "ttinkerer:dislocator" and not sneaky then binder = "dislocator"; return true, "item_used" end
    if sneaky then
      if binder == "dislocator" then bound = p end
      binder = nil
      return true, "item_used"
    end
    return false
  end,
  use = function(_, sneaky)
    local p = { r.x + DX[r.f], r.y, r.z + DZ[r.f] }
    local b = get(p[1], p[2], p[3])
    if not (b and b.name == "minecraft:lever") then return false, "not a lever" end
    local wasOn = b.meta >= 8
    b.meta = wasOn and 0 or 8
    if not wasOn and bound then  -- rising edge: swap bound <-> foundation
      local fb, tb = get(table.unpack(cfg.foundation)), get(table.unpack(bound))
      set(cfg.foundation, tb and tb.name, tb and tb.meta)
      set(bound, fb and fb.name, fb and fb.meta)
    end
    return true
  end,
}
local sides = { down = 0, up = 1, front = 3 }
local geo = {
  analyze = function(side)
    local p = side == sides.down and { r.x, r.y - 1, r.z } or { r.x + DX[r.f], r.y, r.z + DZ[r.f] }
    local b = get(p[1], p[2], p[3])
    return b and { name = b.name, metadata = b.meta } or { name = "minecraft:air", metadata = 0 }
  end,
}

-- ---- the tests ----
local ops = D.new(cfg, { robot = robot, geo = geo, sides = sides, facing = 3 })
local ok, why = ops.ensure("zinc")
check("ensure zinc swaps", ok and why == "swapped", why)
local fb = get(table.unpack(cfg.foundation))
check("zinc is under the apiary", fb.name == "gregtech:gt.blockmetal8" and fb.meta == 6, fb.name)
local c3 = get(table.unpack(cfg.storage[3]))
check("the old foundation went to zinc's cell", c3.name == "gregtech:accelerator", c3.name)
check("Watson ends home, facing west", r.x == cfg.home[1] and r.y == cfg.home[2] and r.z == cfg.home[3] and r.f == 3,
  r.x .. " " .. r.y .. " " .. r.z .. " f" .. r.f)
check("lever rests off", get(table.unpack(cfg.lever)).meta == 0)
check("state remembers zinc", D.current() == "zinc")

local m0 = moves
ok, why = ops.ensure("zinc")
check("ensure zinc again: no trip", ok and why == "already" and moves == m0, why)

ok, why = ops.ensure("clay")
check("ensure clay", ok, why)
check("clay under the apiary", get(table.unpack(cfg.foundation)).name == "minecraft:clay")
check("zinc back in clay's old cell", get(table.unpack(cfg.storage[5])).name == "gregtech:gt.blockmetal8")

ok, why = ops.ensure("titanium")
check("a block not in the array fails, Watson still home", not ok and tostring(why):find("no titanium")
  and r.x == cfg.home[1] and r.z == cfg.home[3] and r.f == 3, why)

-- mc/run's Nav frame: the foundation apiary's relative site, Nav facing -> world
local s = D.siteOf(cfg)
check("foundation apiary is Nav site (2,2)", s.x == 2 and s.z == 2, s.x .. "," .. s.z)
check("Nav facing 1 = west, 2 = north", D.worldFacing(cfg, 1) == 3 and D.worldFacing(cfg, 2) == 0)
-- started facing north (Nav facing 2): ends facing north
r.f = 0
local ops2 = D.new(cfg, { robot = robot, geo = geo, sides = sides, facing = 0 })
ok = ops2.ensure("zinc")
check("ends facing the way it started", ok and r.f == 0, r.f)

os.remove(tmp)
print("dislocator_test: " .. n .. " checks passed")
