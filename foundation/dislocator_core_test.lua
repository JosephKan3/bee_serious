-- lua foundation/dislocator_core_test.lua (from the repo root)
package.path = "./?.lua;" .. package.path
local C = require("foundation.dislocator_core")
local cfg = dofile("foundation/dislocate_config.lua")

local n = 0
local function flat(t)
  if type(t) ~= "table" then return tostring(t) end
  local out = {}
  for i, v in ipairs(t) do out[i] = type(v) == "table" and "{" .. flat(v) .. "}" or tostring(v) end
  return table.concat(out, ",")
end
local function eq(a, b, what)
  n = n + 1
  local sa, sb = flat(a), flat(b)
  assert(sa == sb, what .. ": got " .. sa .. ", want " .. sb)
end

-- Watson's new pen: dislocator (-185,77,4) facing south (NBT orientation 3)
local r = C.resolve(cfg)
eq(r.foundation, { -185, 77, 5 }, "foundation in front")
eq(r.apiary, { -185, 78, 5 }, "apiary on the foundation")
eq(r.lever, { -185, 78, 3 }, "lever behind (the one in the world)")

-- the old pen's layout comes out the same way
local old = C.resolve({ dislocator = { -193, 77, -16 }, facing = 3 })
eq(old.foundation, { -193, 77, -15 }, "old foundation")
eq(old.lever, { -193, 78, -17 }, "old lever")

-- setpos override re-derives everything; explicit values win otherwise
local o = C.resolve(cfg, { dislocator = { 0, 70, 0 }, facing = "east" })
eq(o.foundation, { 1, 70, 0 }, "override foundation")
eq(o.lever, { -1, 71, 0 }, "override lever")
local ex = C.resolve({ dislocator = { 0, 70, 0 }, facing = "west", lever = { 5, 5, 5 } })
eq(ex.lever, { 5, 5, 5 }, "explicit lever kept")
assert(not pcall(C.resolve, { facing = "south" }), "no dislocator must error")

-- every array cell is within the dislocator's reach, and distinct
local seen = {}
for _, c in ipairs(cfg.storage) do
  eq(C.inReach(cfg.dislocator, c), true, "cell in reach " .. table.concat(c, ","))
  local k = table.concat(c, ",")
  assert(not seen[k], "duplicate cell " .. k)
  seen[k] = true
end
local nb = 0
for _ in pairs(cfg.blocks) do nb = nb + 1 end
assert(nb <= #cfg.storage, "more blocks than cells")

-- conditions -> blocks
eq(C.foundationOf("Requires Block of Zinc as a foundation."), "Block of Zinc", "label")
eq(C.foundationOf("Occurs within a plains biome."), nil, "not a foundation")
eq(C.blockFor(cfg.blocks, "Requires Block of Zinc as a foundation."), "zinc", "zinc")
eq(C.blockFor(cfg.blocks, "Requires Entropy Crystal Cluster as a foundation."), "entropy", "entropy")
local want, missing = C.needs(cfg.blocks, { "Requires Clay as a foundation.", "Requires Block of Unobtainium as a foundation.",
  "Occurs within a plains biome." })
eq(want, { "clay" }, "needs")
eq(missing, { "Block of Unobtainium" }, "missing")

-- world block -> key (meta matters for GT/Thaumcraft, not for vanilla/any-meta)
eq(C.keyOf(cfg.blocks, "gregtech:gt.blockmetal7", 9), "titanium", "titanium meta 9")
eq(C.keyOf(cfg.blocks, "gregtech:gt.blockmetal7", 7), "tin", "tin meta 7")
eq(C.keyOf(cfg.blocks, "IC2:blockRubWood", 3), "rubber", "rubber any meta")
eq(C.keyOf(cfg.blocks, "minecraft:dirt", 0), nil, "not ours")
local cells = { { pos = { 1, 1, 1 }, name = "Thaumcraft:blockCrystal", meta = 4 },
  { pos = { 2, 1, 1 }, name = "Thaumcraft:blockCrystal", meta = 5 } }
eq(C.cellWith(cfg.blocks, cells, "entropy").pos, { 2, 1, 1 }, "cellWith")
eq(C.cellWith(cfg.blocks, cells, "clay"), nil, "cellWith none")

-- the Debug Card spawner (tools/world/foundations.lua) fills exactly the
-- config's cells, each block once, with the config's metadata
local f = assert(io.open("tools/world/foundations.lua"))
local src = f:read("*a")
f:close()
local placed, cellsSeen = {}, {}
for x, y, z, key, _, meta in src:gmatch('{ (%-?%d+), (%d+), (%-?%d+), "(%w+)", (%d+), (%d+) }') do
  local b = cfg.blocks[key]
  assert(b, "spawner places unknown block " .. key)
  assert(not placed[key], "spawner places " .. key .. " twice")
  placed[key] = true
  eq(tonumber(meta), b.meta or 0, "spawner meta " .. key)
  cellsSeen[x .. "," .. y .. "," .. z] = true
end
for key in pairs(cfg.blocks) do assert(placed[key], "spawner misses " .. key) end
for _, c in ipairs(cfg.storage) do
  assert(cellsSeen[table.concat(c, ",")], "spawner skips cell " .. table.concat(c, ","))
end

-- crystals: the spawner puts each one in its home cell
for x, y, z, key in src:gmatch('{ (%-?%d+), (%d+), (%-?%d+), "(%w+)", %d+, %d+') do
  local h = cfg.blocks[key].homeCell
  if h then eq({ tonumber(x), tonumber(y), tonumber(z) }, h, "spawner puts " .. key .. " in its home cell") end
end

-- plan: the swaps, in order
local function cellsOf(list)   -- { {pos, key}, ... } -> cells as Watson sees them
  local out = {}
  for _, e in ipairs(list) do
    local b = e[2] and cfg.blocks[e[2]]
    out[#out + 1] = { pos = e[1], name = b and b.name or "minecraft:dirt", meta = b and b.meta or 0 }
  end
  return out
end
local OH, EH = cfg.blocks.order.homeCell, cfg.blocks.entropy.homeCell
local arr = cellsOf({ { { 1, 78, 1 }, "clay" }, { { 2, 78, 1 }, "zinc" }, { OH, "order" }, { EH, "entropy" } })
eq(C.plan(cfg.blocks, arr, "clay", "clay"), {}, "plan: already")
eq(C.plan(cfg.blocks, arr, "clay", "zinc"), { { 2, 78, 1 } }, "plan: ordinary block")
eq(C.plan(cfg.blocks, arr, nil, "order"), { OH }, "plan: crystal from its home cell")
-- order is the foundation; its home cell holds what it displaced (clay)
local arr2 = cellsOf({ { { 1, 78, 1 }, "zinc" }, { OH, "clay" }, { EH, "entropy" } })
eq(C.plan(cfg.blocks, arr2, "order", "zinc"), { OH, { 1, 78, 1 } }, "plan: crystal goes home first")
eq(C.plan(cfg.blocks, arr2, "order", "clay"), { OH }, "plan: going home brings back the wanted block")
eq(C.plan(cfg.blocks, arr2, "order", "entropy"), { OH, EH }, "plan: crystal to crystal")
local s0, why0 = C.plan(cfg.blocks, arr, "clay", "titanium")
eq(s0, nil, "plan: not in the array"); assert(tostring(why0):find("no titanium"), why0)
local arr3 = cellsOf({ { { 1, 78, 1 }, "zinc" }, { OH, "clay" } })
local s1, why1 = C.plan(cfg.blocks, arr3, nil, "entropy")
eq(s1, nil, "plan: crystal not home"); assert(tostring(why1):find("home cell"), why1)
eq(C.viewFacing(cfg.view, C.resolve(cfg).foundation), 0, "view cell south of the foundation: face north")

-- the generated Plains plan needs only foundations the array has
local plan = dofile("mc/plains_targets.lua")
for _, label in ipairs(plan.foundations) do
  local key = C.blockFor(cfg.blocks, "Requires " .. label .. " as a foundation.")
  assert(key, "no array block for the plan's foundation " .. label)
end

-- a cloned pen: C.shift moves every config coordinate by the offset
do
  local base = dofile("foundation/dislocate_config.lua")
  local off = { 40, 0, -3 }
  local s = C.resolve(C.shift(base, off))
  local b = C.resolve(base)
  for _, k in ipairs({ "dislocator", "home", "view", "foundation", "apiary", "lever" }) do
    assert(s[k][1] == b[k][1] + 40 and s[k][2] == b[k][2] and s[k][3] == b[k][3] - 3, "shift " .. k)
    n = n + 1
  end
  assert(#s.storage == #b.storage and s.storage[1][1] == b.storage[1][1] + 40, "shift storage")
  assert(s.blocks.order.homeCell[3] == b.blocks.order.homeCell[3] - 3, "shift homeCell")
  assert(s.blocks.clay.name == "minecraft:clay" and base.dislocator[1] == b.dislocator[1], "shift copies, never edits")
  assert(C.shift(base, nil) == base, "no offset file = the config as is")
  n = n + 4
end

print("dislocator_core_test: " .. n .. " checks passed")
