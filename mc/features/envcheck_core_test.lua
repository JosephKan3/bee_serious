--[[
  envcheck_core_test.lua -- mc/features/envcheck_core.lua against the REAL
  data (legacy/bee_mutations.dat, bee_species.dat, bee_templates.dat and
  mc/plains_targets.lua), plus mc/features/envcheck.lua's hardware steps
  against a fake world. Run from the repo root:
      lua mc/features/envcheck_core_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path

local C = require("mc.features.envcheck_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end
local function has(list, x) for _, v in ipairs(list or {}) do if v == x then return true end end return false end
local function idx(list, x) for i, v in ipairs(list or {}) do if v == x then return i end end return nil end

local function readAll(p) local f = assert(io.open(p, "r")); local s = f:read("*a"); f:close(); return s end

-- real data ---------------------------------------------------------------
local muts = load("return " .. readAll("legacy/bee_mutations.dat"))()
local byResult = {}
for _, m in ipairs(muts) do
  byResult[m.result] = byResult[m.result] or {}
  table.insert(byResult[m.result], { princess = m.allele1, drone = m.allele2, chance = m.chance,
    conditions = m.specialConditions or {} })
end
local climate = {}
for line in io.lines("legacy/bee_species.dat") do
  local n, t, h = line:match('name="(.-)"'), line:match('temperature="(%a+)"'), line:match('humidity="(%a+)"')
  if n and t and h and not climate[n] then climate[n] = { t, h } end
end
local templates = load(readAll("legacy/bee_templates.dat"))()
local function canon(s) return (tostring(s):upper():gsub("[^A-Z0-9]", "")) end
local tol = {}
for k, t in pairs(templates) do
  local tr = t.traits or {}
  if tr.temperatureTolerance or tr.humidityTolerance then tol[canon(k)] = { tr.temperatureTolerance, tr.humidityTolerance } end
end
local data = { climate = function(sp) return climate[sp] end, tol = function(sp) return tol[canon(sp)] end }
local plains = dofile("mc/plains_targets.lua")

local FOUND = {}
for _, l in ipairs(plains.foundations) do FOUND[l] = true end
local PEN = { temp = "Normal", hum = "Normal", biomes = { plains = true }, foundations = FOUND, gtMachine = true }
local STAGE2_PEN = {
  climates = { { "Normal", "Normal" }, { "Icy", "Normal" }, { "Hellish", "Arid" }, { "Warm", "Damp" } },
  biomes = { plains = true }, foundations = FOUND, gtMachine = true,
}

-- conditions --------------------------------------------------------------
do
  local ok, p = C.condition("Occurs within a nether biome.", PEN)
  check("nether biome is never met here", not ok and p.kind == "biome" and p.where == "in the Nether", p and p.where)
  check("plains biome met in a plains pen", C.condition("Occurs within a plains biome.", PEN))
  check("plains biome NOT met without the tag", not C.condition("Occurs within a plains biome.", { biomes = {} }))
  check("foundation in the array: met", C.condition("Requires Clay as a foundation.", PEN))
  ok, p = C.condition("Requires Block of Manganese as a foundation.", PEN)
  check("foundation not in the array: unmet, says the block", not ok and p.kind == "foundation"
    and p.text:find("Manganese", 1, true) ~= nil)
  check("moon bonus text counts as met",
    C.condition("Better success between the Waxing Crescent and Waxing Gibbous.", PEN))
  ok, p = C.condition("Required Dimension Callisto", PEN)
  check("other dimension: never", not ok and p.kind == "dimension")
  ok, p = C.condition("Occurs between December 21 and December 27.", PEN)
  check("calendar window: never", not ok and p.kind == "date")
  check("GT machine: met only when accepted", C.condition("Needs a running GT Machine below", PEN)
    and not C.condition("Needs a running GT Machine below", { biomes = {} }))
  check("Hellish temperature: unmet in Normal", not C.condition("Requires Hellish temperature.", PEN))
end

-- climate -----------------------------------------------------------------
check("Sinister can't work in Normal/Normal", not C.works("Sinister", PEN, data))
check("Clay can't work in Normal/Normal (Damp)", not C.works("Clay", PEN, data))
check("Meadows works (hive default)", C.works("Meadows", PEN, data))
check("Cultivated works", C.works("Cultivated", PEN, data))
check("Clay works in a swamp", C.works("Clay", { temp = "Normal", hum = "Damp" }, data))
check("diagnostic report includes the result's required climate",
  C.reportText({ { keep = "where it is Normal/Damp" } })
    == "result must be kept where it is Normal/Damp")
check("diagnostic report includes recipe and result constraints",
  C.reportText({ { where = "in the Nether" }, { keep = "where it is Warm/Arid" } })
    == "in the Nether; result must be kept where it is Warm/Arid")

-- the plains pen ------------------------------------------------------------
local listed = {}
for _, st in ipairs(plains.steps) do listed[st.result] = { st } end
local function recipesOf(X) return listed[X] or byResult[X] or {} end
local stage2Salt = C.analyze({ wanted = { "Salt" }, recipesOf = recipesOf, pen = STAGE2_PEN, data = data })
check("Stage 2 sites cannot work Clay's Normal/Damp climate",
  not C.works("Clay", STAGE2_PEN, data))
check("Stage 2 sites cannot work Salt's Warm/Arid climate",
  not C.works("Salt", STAGE2_PEN, data))
check("Salt report shows both its blocked Clay parent and its own climate",
  stage2Salt.blocked.Salt ~= nil
    and C.reportText(stage2Salt.blocked.Salt.problems)
      == "where it is Normal/Damp; result must be kept where it is Warm/Arid")
local saltMutationText = C.blockedMutationText("Salt", stage2Salt.blocked.Salt)
check("Salt diagnostic names the blocked mutation and its climate reasons",
  saltMutationText:find("Clay princess x Aluminium drone -> Salt", 1, true) ~= nil
    and saltMutationText:find("Normal/Damp", 1, true) ~= nil
    and saltMutationText:find("Warm/Arid", 1, true) ~= nil, saltMutationText)
local wanted = {}
do
  local seen = {}
  local function add(s) if not seen[s] then seen[s] = true; wanted[#wanted + 1] = s end end
  for _, st in ipairs(plains.steps) do add(st.princess); add(st.drone); add(st.result) end
  for _, t in ipairs(plains.targets) do add(t.species) end
  for _, s in ipairs(plains.imports) do add(s) end
end
local res = C.analyze({ wanted = wanted, recipesOf = recipesOf, pen = PEN, data = data })
local b = res.blocked
for _, sp in ipairs({ "Sinister", "Fiendish", "Demonic", "Clay" }) do
  check("blocked: " .. sp, b[sp] ~= nil)
end
check("chain order Sinister -> Fiendish -> Demonic", (idx(res.order, "Sinister") or 99) < (idx(res.order, "Fiendish") or 0)
  and (idx(res.order, "Fiendish") or 99) < (idx(res.order, "Demonic") or 0), table.concat(res.order, ","))
check("Tin blocked: its princess parent Clay can't work here", b.Tin ~= nil)
check("Lapis blocked: its princess parent Demonic can't work here", b.Lapis ~= nil)
check("Clay listed before Tin", (idx(res.order, "Clay") or 99) < (idx(res.order, "Tin") or 0))
for _, sp in ipairs({ "Rural", "Cultivated", "Common", "Peat", "Redstone", "Arcane", "Essentia", "Industrious" }) do
  check("not blocked: " .. sp, b[sp] == nil)
end
check("Sinister's pair is Cultivated x (a hive drone)", b.Sinister.recipe.princess == "Cultivated", b.Sinister.recipe.drone)
check("Fiendish's blocked parent is Sinister", has(b.Fiendish.parentsBlocked, "Sinister"))
check("Demonic needed for Redstone", has(res.neededBy.Demonic, "Redstone"), table.concat(res.neededBy.Demonic or {}, ","))
check("Fiendish needed for Demonic", has(res.neededBy.Fiendish, "Demonic"))
check("leaves never blocked (Modest, Meadows)", b.Modest == nil and b.Meadows == nil)

-- the user overrides / growable stock
do
  local r2 = C.analyze({ wanted = { "Clay" }, recipesOf = recipesOf, pen = PEN, data = data, allow = { Clay = true } })
  check("config allow unblocks", r2.blocked.Clay == nil)
  local r2b = C.analyze({ wanted = { "Common" }, recipesOf = recipesOf, pen = PEN, data = data, block = { Common = true },
    have = function() return { P = 5, D = 30 } end })
  check("config block forces a species manual (even growable)", r2b.blocked.Common ~= nil
    and r2b.blocked.Common.recipe.princess == "Forest")
  check("forced block says why", C.notice("Common", r2b.blocked.Common, {}, nil, false).text:find("config.envcheck.block", 1, true) ~= nil)
  -- a nether-only mutation whose result DOES work here: growable once the pen holds P + D
  local fake = { X = { { princess = "Meadows", drone = "Forest", conditions = { "Occurs within a nether biome." } } } }
  local function rf(s) return fake[s] or {} end
  local r3 = C.analyze({ wanted = { "X" }, recipesOf = rf, pen = PEN, data = data })
  check("nether-only X blocked with no stock", r3.blocked.X ~= nil)
  local r4 = C.analyze({ wanted = { "X" }, recipesOf = rf, pen = PEN, data = data,
    have = function(s) return s == "X" and { P = 1, D = 3 } or { P = 0, D = 0 } end })
  check("X with pure P + D in the pen: growable, not blocked", r4.blocked.X == nil)
  local r5 = C.analyze({ wanted = { "Sinister" }, recipesOf = recipesOf, pen = PEN, data = data,
    have = function(s) return s == "Sinister" and { P = 1, D = 3 } or { P = 0, D = 0 } end })
  check("Sinister stock doesn't help: it can't work here", r5.blocked.Sinister ~= nil)
  -- a cycle in the recipes doesn't loop forever
  local cyc = { A = { { princess = "B", drone = "B", conditions = { "Required Dimension End" } } },
                B = { { princess = "A", drone = "A", conditions = { "Required Dimension End" } } } }
  local r6 = C.analyze({ wanted = { "A" }, recipesOf = function(s) return cyc[s] or {} end, pen = PEN, data = data })
  check("recipe cycle terminates", r6.blocked.A ~= nil)
end

-- notices -----------------------------------------------------------------
do
  local n = C.notice("Sinister", b.Sinister, res.neededBy, nil, false)
  check("notice key/kind", n.key == "mutation:Sinister" and n.kind == "mutation_manual")
  check("notice says where", n.todo:find("in the Nether", 1, true) ~= nil, n.todo)
  check("notice names the princess parent", n.todo:find("Cultivated princess", 1, true) ~= nil, n.todo)
  check("notice: not delivered yet", n.todo:find("once it has a spare one", 1, true) ~= nil, n.todo)
  n = C.notice("Sinister", b.Sinister, res.neededBy, { princess = true, drone = 4 }, false)
  check("notice: delivered pair is in the output chest", n.todo:find("Cultivated princess in the output chest", 1, true) ~= nil, n.todo)
  n = C.notice("Fiendish", b.Fiendish, res.neededBy, nil, false)
  check("notice: blocked parent -> breed it first", n.todo:find("breed Sinister first", 1, true) ~= nil, n.todo)
  check("blocked mutation identifies blocked parent",
    C.blockedMutationText("Fiendish", b.Fiendish):find("parent Sinister is also blocked", 1, true) ~= nil)
  n = C.notice("Clay", b.Clay, res.neededBy, nil, true)
  check("Clay notice says Damp", n.todo:find("Damp", 1, true) ~= nil and n.text:find("Damp", 1, true) ~= nil, n.text)
  check("no output chest: says set one up", n.todo:find("setup role 'o'", 1, true) ~= nil, n.todo)
  print("     e.g. " .. n.text .. " | " .. n.todo)
end

-- delivery plan: surplus only ---------------------------------------------------
do
  local reserve = { P = 1, D = 16 }
  local stock = {}
  local function have(s) return stock[s] or { P = 0, D = 0 } end
  local sin = b.Sinister.recipe
  stock[sin.princess] = { P = 1, D = 16 }
  stock[sin.drone] = { P = 0, D = 16 }
  local plan = C.deliveryPlan(res, have, reserve, {}, 4)
  local any = false
  for _, it in ipairs(plan) do if it.parent == sin.princess or it.parent == sin.drone then any = true end end
  check("at reserve: nothing delivered", not any)
  stock[sin.princess] = { P = 2, D = 30 }
  stock[sin.drone] = { P = 0, D = 18 }
  plan = C.deliveryPlan(res, have, reserve, {}, 4)
  local p, d
  for _, it in ipairs(plan) do
    if it.species == "Sinister" and it.role == "princess" then p = it end
    if it.species == "Sinister" and it.role == "drone" then d = it end
  end
  check("1 surplus princess delivered", p and p.count == 1 and p.parent == sin.princess)
  check("drones capped at the surplus (18 - 16 = 2)", d and d.count == 2, d and tostring(d.count))
  local parents = {}
  for _, it in ipairs(plan) do parents[#parents + 1] = it.parent end
  check("never a blocked parent", not has(parents, "Sinister") and not has(parents, "Demonic")
    and not has(parents, "Clay"), table.concat(parents, ","))
  local cult = 0
  for _, it in ipairs(plan) do if it.parent == "Cultivated" and it.role == "princess" then cult = cult + it.count end end
  check("a shared parent isn't spent twice (Cultivated princess surplus 1)", cult <= 1, tostring(cult))
  plan = C.deliveryPlan(res, have, reserve, { Sinister = { princess = true, drone = 2 } }, 4)
  local again = false
  for _, it in ipairs(plan) do if it.species == "Sinister" then again = true end end
  check("already delivered: not again", not again)
end

-- input chest helpers -------------------------------------------------------
check("inputRole princess", C.inputRole({ label = "Sinister Princess", name = "Forestry:beePrincessGE" }) == "princess")
check("inputRole drone", C.inputRole({ label = "Forest Drone", name = "Forestry:beeDroneGE" }) == "drone")
check("inputRole queen", C.inputRole({ label = "Forest Queen", name = "Forestry:beeQueenGE" }) == "queen")
check("inputRole other", C.inputRole({ label = "Dirt", name = "minecraft:dirt" }) == nil)
check("inputSummary", C.inputSummary({ { label = "Sinister Princess", size = 1 } }, { { label = "Dirt", size = 3, why = "not a bee" } })
  == "Input chest: took Sinister Princess x1; left in the chest: Dirt x3 (not a bee)")

-- ===========================================================================
-- mc/features/envcheck.lua against a fake world
-- ===========================================================================
package.loaded["serialization"] = {
  serialize = function(t)
    local function s(v)
      if type(v) == "table" then
        local parts = {}
        for k, x in pairs(v) do parts[#parts + 1] = "[" .. s(k) .. "]=" .. s(x) end
        return "{" .. table.concat(parts, ",") .. "}"
      elseif type(v) == "string" then return string.format("%q", v) end
      return tostring(v)
    end
    return s(t)
  end,
  unserialize = function(str) return load("return " .. str)() end,
}

-- chests: [x..","..z] = { size, slots = {} }; robot cargo = 16 slots
local function bee(sp, role, n)
  local R = role == "princess" and "Princess" or "Drone"
  return { name = "Forestry:bee" .. R .. "GE", label = sp .. " " .. R, size = n, sp = sp, role = role }
end
local function newWorld()
  local W = { pos = { x = 0, z = 0 }, sel = 1, cargo = {}, chests = {} }
  W.chests["5,5"] = { size = 4, slots = {} }  -- output
  W.chests["6,6"] = { size = 4, slots = {} }  -- input
  W.chests["1,1"] = { size = 125, slots = {} } -- working store (slots >= 100 play the bank)
  local function here() return W.chests[W.pos.x .. "," .. W.pos.z] end
  W.nav = { gotoXZ = function(x, z) W.pos = { x = x, z = z }; return true end }
  W.ic = {
    getStackInInternalSlot = function(s) return W.cargo[s] end,
    getInventorySize = function() local c = here(); return c and c.size or 0 end,
    getStackInSlot = function(_, s) local c = here(); return c and c.slots[s] end,
    suckFromSlot = function(_, s, n)
      local c = here(); local st = c.slots[s]; if not st then return false end
      local k = math.min(n, st.size)
      local cur = W.cargo[W.sel]
      if cur then cur.size = cur.size + k else W.cargo[W.sel] = bee(st.sp, st.role, k) end
      st.size = st.size - k; if st.size == 0 then c.slots[s] = nil end
      return true
    end,
  }
  W.robotLib = {
    inventorySize = function() return 16 end,
    select = function(s) W.sel = s end,
    dropDown = function(n)
      local st = W.cargo[W.sel]; local c = here(); if not (st and c) then return false end
      for s = 1, c.size do
        if not c.slots[s] then
          local k = math.min(n or st.size, st.size)
          c.slots[s] = bee(st.sp, st.role, k)
          st.size = st.size - k; if st.size == 0 then W.cargo[W.sel] = nil end
          return true
        end
      end
      return false
    end,
  }
  return W
end

local W = newWorld()
-- fake robot_world: census from cargo + the working store; storage cache withdraw/deposit
local function census()
  local sum, keys = {}, {}
  local function count(st, where)
    local r = sum[st.sp] or { purePrincesses = 0, pureDrones = 0 }
    if st.role == "princess" then r.purePrincesses = r.purePrincesses + st.size else r.pureDrones = r.pureDrones + st.size end
    sum[st.sp] = r
    if where then
      local k = (st.role == "princess" and "P:" or "D:") .. st.sp
      keys[k] = keys[k] or {}
      table.insert(keys[k], where)
    end
  end
  for _, st in pairs(W.cargo) do count(st) end
  for s, st in pairs(W.chests["1,1"].slots) do count(st, { pos = 1, slot = s, bank = s >= 100 }) end
  return { summary = sum, storageKeys = keys }
end
local store = {
  stores = { { x = 1, z = 1 } },
  isBank = function() return false end,
  classify = function(st) return st.sp and { species = st.sp, role = st.role, pure = true } or nil end,
  withdraw = function(_, i, s, n, cslot)
    W.pos = { x = 1, z = 1 }; W.sel = cslot
    local st = W.chests["1,1"].slots[s]; local k = math.min(n or st.size, st.size)
    W.ic.suckFromSlot(0, s, k)
    return k
  end,
  deposit = function(_, cslot)
    W.pos = { x = 1, z = 1 }; W.sel = cslot
    return W.robotLib.dropDown() and 1 or 0
  end,
}
local ctx = { state = {} }
package.loaded["mc.world.robot_world"] = {
  readCargo = function(c) c.state.cargo = W.cargo end,
  refreshCensus = function(c) local cen = census(); c.state.census = cen; return cen end,
  _storage = function() return store end,
}
local files = {}
local fakeIo = { open = function(path, mode)
  if mode == "r" then
    local d = files[path]; if not d then return nil end
    return { read = function() return d end, close = function() end,
      lines = function() return d:gmatch("[^\n]+") end }
  end
  local buf = {}
  return { write = function(_, s) buf[#buf + 1] = s end, close = function() files[path] = table.concat(buf) end }
end }
files["/home/bee_species.dat"] = readAll("legacy/bee_species.dat")
local realIo = io
io = setmetatable({ open = fakeIo.open }, { __index = realIo }) -- envcheck's files go to the fake
files["/home/mc_accepted.txt"] = "gt_machine\nplains_biome\n"

local E = require("mc.features.envcheck")
local said = {}
local f = {
  config = { climbListData = plains, mutationGraph = { byResult = byResult }, templates = templates,
    genebank = { minPrincesses = 1, minDrones = 16 }, outputPos = { x = 5, z = 5 }, inputPos = { x = 6, z = 6 },
    honeySlot = 1, envcheck = { drones = 4 } },
  world = { foundation = { cfg = { blocks = { clay = { label = "Clay" } } } }, ic = W.ic, robotLib = W.robotLib,
    analyzePending = function() return nil end },
  ctx = ctx, nav = W.nav, sides = { down = 0 },
  out = { say = function(fmt, ...) said[#said + 1] = string.format(fmt, ...) end, dbg = function() end },
  notices = require("mc.notices").new(), cmds = {},
}

E.startup(f)
check("startup: Sinister blocked for the scheduler", ctx.state.envBlocked and ctx.state.envBlocked.Sinister)
check("startup: Cultivated not blocked", not ctx.state.envBlocked.Cultivated)
local startupOutput = table.concat(said, "\n")
check("startup reports blocked mutation and reason instead of a chain",
  startupOutput:find("[envcheck] blocked mutation:", 1, true) ~= nil
    and startupOutput:find("Sinister", 1, true) ~= nil
    and startupOutput:find("needs the Nether", 1, true) ~= nil
    and startupOutput:find("can't breed here (skipped, see notices)", 1, true) == nil,
  startupOutput)

-- the pen: Cultivated 2P (1 surplus) + Modest drones 20 (4 surplus) in the working store
local sinR = nil
E.roundEnd(f, 1) -- no stock yet: notices, nothing delivered
for _, n in ipairs(f.notices.list) do if n.key == "mutation:Sinister" then sinR = n end end
check("roundEnd raises mutation:Sinister", sinR ~= nil)
check("nothing in the output chest yet", next(W.chests["5,5"].slots) == nil)

-- which drone does the Sinister recipe use? stock exactly that
local res2 = E.check(f, census())
local dr = res2.blocked.Sinister.recipe.drone
W.chests["1,1"].slots[1] = bee("Cultivated", "princess", 1)
W.chests["1,1"].slots[2] = bee("Cultivated", "princess", 1)
W.chests["1,1"].slots[100] = bee(dr, "drone", 20) -- a bank slot: the sync stacks surplus in with the reserve
E.roundEnd(f, 2)
local out = W.chests["5,5"].slots
local gotP, gotD = 0, 0
for _, st in pairs(out) do
  if st.sp == "Cultivated" and st.role == "princess" then gotP = gotP + st.size end
  if st.sp == dr and st.role == "drone" then gotD = gotD + st.size end
end
check("output chest: 1 Cultivated princess", gotP == 1, tostring(gotP))
check("output chest: 4 " .. dr .. " drones (surplus, capped)", gotD == 4, tostring(gotD))
local left = 0
for _, st in pairs(W.chests["1,1"].slots) do if st.sp == "Cultivated" then left = left + st.size end end
check("Cultivated reserve (1 princess) untouched", left == 1, tostring(left))
check("bank drone stack keeps its reserve of 16", W.chests["1,1"].slots[100].size == 16, tostring(W.chests["1,1"].slots[100].size))
for _, n in ipairs(f.notices.list) do if n.key == "mutation:Sinister" then sinR = n end end
check("notice now says the pair is in the output chest", sinR.todo:find("in the output chest", 1, true) ~= nil, sinR.todo)
E.roundEnd(f, 3)
local cnt = 0
for _ in pairs(out) do cnt = cnt + 1 end
check("delivered once only", cnt == 2, tostring(cnt))

-- output full: a fresh blocked species to deliver, chest jammed
for s = 1, 4 do out[s] = out[s] or { sp = "Dirt", size = 1, label = "Dirt", name = "minecraft:dirt" } end
f.config.envcheck.allow = nil
files["/home/envcheck.dat"] = nil -- forget the deliveries -> wants to deliver again
W.chests["1,1"].slots[4] = bee("Cultivated", "princess", 1)
E.roundEnd(f, 4)
local full = false
for _, n in ipairs(f.notices.list) do if n.kind == "output_full" then full = true end end
check("output_full raised when the pair doesn't fit", full)

-- input chest scan
W.chests["6,6"].slots[1] = bee("Sinister", "princess", 1)
W.chests["6,6"].slots[2] = bee("Sinister", "drone", 5)
W.chests["6,6"].slots[3] = { name = "Forestry:beeQueenGE", label = "Forest Queen", size = 1 }
-- path blocked (a player in the flight layer): the scan stays queued
do
  local realGoto = W.nav.gotoXZ
  W.nav.gotoXZ = function(x, z)
    if x == f.config.inputPos.x and z == f.config.inputPos.z then return false, "impossible move" end
    return realGoto(x, z)
  end
  require("mc.user_cmds").push(f.cmds, "scan_input")
  E.scanInput(f)
  W.nav.gotoXZ = realGoto
  check("blocked input chest: scan_input kept queued", #f.cmds == 1 and f.cmds[1] == "scan_input")
  check("blocked input chest: bees left in place", W.chests["6,6"].slots[1] ~= nil)
  for i = #f.cmds, 1, -1 do f.cmds[i] = nil end
end
require("mc.user_cmds").push(f.cmds, "scan_input")
require("mc.user_cmds").push(f.cmds, "shutdown")
E.roundEnd(f, 5)
check("scan_input taken, other commands left", #f.cmds == 1 and f.cmds[1] == "shutdown")
local scanned
for _, n in ipairs(f.notices.list) do if n.kind == "input_scanned" then scanned = n end end
check("input_scanned raised", scanned ~= nil and scanned.text:find("Sinister Princess x1", 1, true) ~= nil
  and scanned.text:find("Forest Queen x1 (queen)", 1, true) ~= nil, scanned and scanned.text)
local inStore = 0
for _, st in pairs(W.chests["1,1"].slots) do if st.sp == "Sinister" then inStore = inStore + st.size end end
check("scanned bees went into storage", inStore == 6, tostring(inStore))
check("queen left in the input chest", W.chests["6,6"].slots[3] ~= nil)

-- LOAD GUARD: the refuser robot_world asks before every princess load
local refuse = f.world.envRefuse
check("startup set the load guard", type(refuse) == "function")
check("guard: Sinister princess refused (Hellish/Arid)", refuse and tostring(refuse("Sinister")):find("Hellish/Arid", 1, true) ~= nil,
  refuse and tostring(refuse("Sinister")))
check("guard: Marshy princess refused (Damp)", refuse and refuse("Marshy") ~= nil)
check("guard: Forest / Cultivated princesses load", refuse and refuse("Forest") == nil and refuse("Cultivated") == nil)
f.config.envcheck.allow = { "Marshy" }
check("guard: allow list overrides", E.refuser(f)("Marshy") == nil)
f.config.envcheck.allow = nil
check("beeOf parses labels", (C.beeOf({ label = "Sinister Queen" })) == "Sinister"
  and select(2, C.beeOf({ label = "Forest Princess" })) == "princess" and C.beeOf({ label = "Dirt" }) == nil)

-- queens already in apiaries: first round sweeps every apiary
f.config.sites = { { name = "site1", x = 8, z = 8 }, { name = "site2", x = 9, z = 9 } }
W.chests["8,8"] = { size = 12, slots = { { name = "Forestry:beeQueenGE", label = "Sinister Queen", size = 1 } } }
W.chests["9,9"] = { size = 12, slots = { { name = "Forestry:beeQueenGE", label = "Forest Queen", size = 1 } } }
f.envQueensSwept = nil
E.roundEnd(f, 6)
local q1, q2
for _, n in ipairs(f.notices.list) do
  if n.key == "queen:site1" then q1 = n elseif n.key == "queen:site2" then q2 = n end
end
check("stuck Sinister queen gets a notice", q1 ~= nil and q1.todo:find("Take the Sinister queen out", 1, true) ~= nil,
  q1 and q1.text)
check("a Forest queen (works here) gets none", q2 == nil)
check("the stuck queen is left in place", W.chests["8,8"].slots[1] ~= nil)
-- the user took her out: the notice clears on the next round
W.chests["8,8"].slots[1] = nil
E.roundEnd(f, 7)
q1 = nil
for _, n in ipairs(f.notices.list) do if n.key == "queen:site1" then q1 = n end end
check("stuck-queen notice clears once she is gone", q1 == nil)
io = realIo

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
