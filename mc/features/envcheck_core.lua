--[[
  mc/features/envcheck_core.lua -- PURE logic of the envcheck feature (MVP,
  2026-12-01; owned by the envcheck session). No hardware, no files: the
  feature (mc/features/envcheck.lua) feeds it data and does the moving.

  "Which mutations can't this pen breed, and what does the user do instead?"

  The model is tools/pen_conditions.py's, as the robot sees it at run time:
    - a recipe (princess x drone -> result) is FEASIBLE here when every special
      condition is met by the pen (climate, biome, a foundation block the
      dislocator array has, an accepted setup such as the GT machine), its
      princess parent can WORK in the pen's climate (a queen that can't work
      never breeds) and the result can work here (a result that can't work
      can't be grown or banked)
    - moon / day / night / "better success" text counts as met (it recurs);
      the Nether / End biome, other dimensions and calendar windows never are
    - a species is BLOCKED (manual) when it has recipes but none is feasible
      here, and the pen can't just grow it (pure princess + pure drone that
      can work here). Leaves (hive species) are never blocked: they aren't
      mutations.
    - BLOCKED MUTATIONS: each blocked result is reported with its selected
      princess x drone recipe and the reasons that recipe cannot run here.
      A blocked parent is analysed separately and reported before its child.
--]]
local M = {}

M.TEMPS = { "Icy", "Cold", "Normal", "Warm", "Hot", "Hellish" }
M.HUMS = { "Arid", "Normal", "Damp" }

-- hive species are missing from bee_species.dat (tools/pen_conditions.py)
M.HIVE_CLIMATE = {
  Forest = { "Normal", "Normal" }, Meadows = { "Normal", "Normal" }, Common = { "Normal", "Normal" },
  Cultivated = { "Normal", "Normal" }, Modest = { "Warm", "Arid" }, Tropical = { "Warm", "Damp" },
  Wintry = { "Icy", "Normal" }, Marshy = { "Normal", "Damp" }, Rocky = { "Normal", "Normal" },
  Ended = { "Cold", "Normal" }, Steadfast = { "Normal", "Normal" }, Valiant = { "Normal", "Normal" },
  Water = { "Normal", "Damp" }, Embittered = { "Hellish", "Arid" }, Unusual = { "Normal", "Normal" },
  Mystical = { "Normal", "Normal" }, Sorcerous = { "Normal", "Normal" }, Attuned = { "Normal", "Normal" },
}

-- where a biome condition can be met, for the user's todo
local BIOME_PLACE = { nether = "the Nether", ["end"] = "the End", hell = "the Nether" }

local function indexOf(list, v)
  for i, x in ipairs(list) do if x == v then return i end end
  return nil
end

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
  "September", "October", "November", "December" }

--[[ one special condition against the pen.
  pen = { temp = "Normal", hum = "Normal", biomes = { plains = true },
          foundations = { ["Clay"] = true }, gtMachine = bool }
  -> ok, problem   (problem = { kind, text, where } when not ok)
    kind: "biome" | "dimension" | "date" | "foundation" | "climate" | "setup"
--]]
-- a pen is one climate (temp, hum) or, an alveary pen (stage 2), several:
-- pen.climates = { { temp, hum }, ... }; a climate condition is met when ANY
-- of them meets it (the recipe is then bred in that housing)
local function climates(pen)
  if pen.climates and #pen.climates > 0 then return pen.climates end
  return { { pen.temp or "Normal", pen.hum or "Normal" } }
end
M.climates = climates

function M.condition(c, pen)
  if pen.climates and #pen.climates > 0 and not pen._one then
    local first, problem = nil, nil
    for _, cl in ipairs(pen.climates) do
      local one = setmetatable({ temp = cl[1], hum = cl[2], climates = false, _one = true }, { __index = pen })
      local ok, pr = M.condition(c, one)
      if ok then return true end
      first = first or false; problem = problem or pr
    end
    return false, problem
  end
  c = tostring(c)
  local biomes = pen.biomes or {}
  local label = c:match("^Requires (.+) as a foundation%.?$")
  if label then
    if (pen.foundations or {})[label] then return true end
    return false, { kind = "foundation", text = "needs a " .. label .. " block under the apiary",
      where = "on a " .. label .. " block" }
  end
  local t = c:match("^Requires (%a+) temperature")
  if t and indexOf(M.TEMPS, t) then
    if pen.temp == t then return true end
    return false, { kind = "climate", text = "needs " .. t .. " temperature", where = "where it is " .. t }
  end
  local lo, hi = c:match("^Requires temperature between (%a+) and (%a+)")
  if lo and indexOf(M.TEMPS, lo) and indexOf(M.TEMPS, hi) then
    local i = indexOf(M.TEMPS, pen.temp or "Normal")
    if i >= indexOf(M.TEMPS, lo) and i <= indexOf(M.TEMPS, hi) then return true end
    return false, { kind = "climate", text = "needs " .. lo .. " to " .. hi .. " temperature",
      where = "where it is " .. lo .. " to " .. hi }
  end
  local h = c:match("^Requires (%a+) humidity")
  if h and indexOf(M.HUMS, h) then
    if pen.hum == h then return true end
    return false, { kind = "climate", text = "needs " .. h .. " humidity", where = "where it is " .. h }
  end
  local b = c:match("^Occurs within an? (.+) biome") or c:match("^Required Biome (.+)$")
  if b then
    local key = b:lower():gsub("%s+biome$", "")
    if biomes[key] then return true end
    local place = BIOME_PLACE[key] or ("a " .. b .. " biome")
    return false, { kind = "biome", text = "needs " .. (BIOME_PLACE[key] or ("a " .. b .. " biome")),
      where = "in " .. place }
  end
  local like = c:match("^Occurs within biomes like: %[(.*)%]")
  if like then
    local all = true
    for x in like:gmatch("[^,]+") do
      if not biomes[(x:gsub("^%s+", ""):gsub("%s+$", "")):lower()] then all = false end
    end
    if all then return true end
    return false, { kind = "biome", text = "needs a biome like " .. like, where = "in a biome like " .. like }
  end
  if c:find("GT Machine", 1, true) then
    if pen.gtMachine then return true end
    return false, { kind = "setup", text = "needs a running GT machine under the apiary",
      where = "on a running GT machine" }
  end
  local dim = c:match("^Required Dimension (.+)$")
  if dim or c:find("Dimension", 1, true) then
    dim = dim or c
    return false, { kind = "dimension", text = "needs the " .. dim .. " dimension", where = "in the " .. dim }
  end
  if c:find("^Occurs between") then
    for _, m in ipairs(MONTHS) do
      if c:find(m, 1, true) then
        return false, { kind = "date", text = "only " .. c:gsub("^Occurs ", ""):gsub("%.$", ""),
          where = c:gsub("^Occurs ", ""):gsub("%.$", "") }
      end
    end
  end
  return true -- moon / day / night / "better success" text: recurs on its own
end

-- climate range a species can work in: its climate widened by its tolerance
-- tol = "both2" / "up1" / "down3" / nil
local function widen(base, scale, tol)
  local i = indexOf(scale, base) or indexOf(scale, "Normal")
  local lo, hi = i, i
  if tol then
    local kind, n = tostring(tol):lower():match("^(%a+)(%d)")
    n = tonumber(n)
    if n and (kind == "both" or kind == "up") then hi = math.min(#scale, i + n) end
    if n and (kind == "both" or kind == "down") then lo = math.max(1, i - n) end
  end
  return lo, hi
end

-- data = { climate = fn(sp) -> {temp, hum} | nil, tol = fn(sp) -> {tempTol, humTol} | nil }
function M.climateOf(data, sp)
  return (data.climate and data.climate(sp)) or M.HIVE_CLIMATE[sp] or { "Normal", "Normal" }
end

-- can species sp WORK (breed) in the pen's climate? -> ok, needs ("Hellish/Arid")
function M.works(sp, pen, data)
  local c = M.climateOf(data, sp)
  local tol = (data.tol and data.tol(sp)) or {}
  local lo, hi = widen(c[1], M.TEMPS, tol[1])
  local hlo, hhi = widen(c[2], M.HUMS, tol[2])
  for _, cl in ipairs(climates(pen)) do
    local ti = indexOf(M.TEMPS, cl[1] or "Normal") or 3
    local hi_ = indexOf(M.HUMS, cl[2] or "Normal") or 2
    if ti >= lo and ti <= hi and hi_ >= hlo and hi_ <= hhi then return true, c[1] .. "/" .. c[2] end
  end
  return false, c[1] .. "/" .. c[2]
end

-- everything that stops recipe r (for result X) here; {} = feasible
function M.recipeProblems(r, X, pen, data)
  local probs = {}
  for _, c in ipairs(r.conditions or {}) do
    local ok, p = M.condition(c, pen)
    if not ok then probs[#probs + 1] = p end
  end
  local ok, need = M.works(r.princess, pen, data)
  if not ok then
    probs[#probs + 1] = { kind = "climate", text = "its princess parent " .. r.princess
      .. " can't work in this pen's climate (" .. need .. ")", where = "where it is " .. need }
  end
  ok, need = M.works(X, pen, data)
  if not ok then
    -- the mutation itself may still happen here; the RESULT can't work, so
    -- it must be kept (and grown) somewhere else: "keep", not "where"
    probs[#probs + 1] = { kind = "live", text = X .. " can't live in this pen's climate (needs "
      .. need .. ")", keep = "where it is " .. need }
  end
  return probs
end

--[[ analyze(opts)
  opts.wanted     list of species the robot is after (targets, steps, imports ...)
  opts.recipesOf  fn(X) -> { { princess, drone, chance, conditions }, ... }
  opts.pen, opts.data   see condition / works
  opts.have       fn(sp) -> { P = pure princesses, D = pure drones } (pen census)
  opts.allow      set: never block these (user override)
  opts.block      set: always block these (user override: "this one fails here")
  -> { blocked = { [X] = { recipe, problems, parentsBlocked = {sp...} } },
       order = { X, ... } (parents first), neededBy = { [X] = { sp, ... } } }
--]]
function M.analyze(opts)
  local pen, data = opts.pen, opts.data
  local have = opts.have or function() return { P = 0, D = 0 } end
  local allow = opts.allow or {}
  local block = opts.block or {}
  local USER = { kind = "user", text = "marked manual in config.envcheck.block", where = "where it can be bred" }
  local status, blocked, order, neededBy = {}, {}, {}, {}

  local function addNeed(parent, child)
    local l = neededBy[parent] or {}
    for _, x in ipairs(l) do if x == child then return end end
    l[#l + 1] = child
    neededBy[parent] = l
  end

  local eval
  -- recipe rank: fewest blocked parents, then most parents in stock, then
  -- fewest problems, then the best chance
  local function rank(r, X)
    local nb, stock = 0, 0
    for _, p in ipairs({ r.princess, r.drone }) do
      if p ~= X then
        if eval(p) then nb = nb + 1 end
        local h = have(p) or {}
        if (h.P or 0) > 0 or (h.D or 0) > 0 then stock = stock + 1 end
      end
    end
    return nb, stock
  end

  eval = function(X)
    if status[X] ~= nil then return status[X] == "blocked" end
    status[X] = "visiting" -- cycle guard: a species on the current path counts as not blocked
    local recipes = opts.recipesOf(X) or {}
    local h = have(X) or {}
    local growable = (h.P or 0) > 0 and (h.D or 0) > 0 and M.works(X, pen, data)
    local isBlocked = false
    if #recipes > 0 and block[X] then
      isBlocked = true
    elseif #recipes > 0 and not allow[X] and not growable then
      isBlocked = true
      for _, r in ipairs(recipes) do
        if #M.recipeProblems(r, X, pen, data) == 0 then isBlocked = false; break end
      end
    end
    if not isBlocked then status[X] = "ok"; return false end
    -- pick the recipe the user should use
    local best, bnb, bstock, bprobs
    for _, r in ipairs(recipes) do
      local probs = M.recipeProblems(r, X, pen, data)
      if block[X] then probs[#probs + 1] = USER end
      local nb, stock = rank(r, X)
      local better = not best or nb < bnb or (nb == bnb and stock > bstock)
        or (nb == bnb and stock == bstock and #probs < #bprobs)
        or (nb == bnb and stock == bstock and #probs == #bprobs and (r.chance or 0) > (best.chance or 0))
      if better then best, bnb, bstock, bprobs = r, nb, stock, probs end
    end
    local pb = {}
    for _, p in ipairs({ best.princess, best.drone }) do
      if p ~= X and eval(p) then
        pb[#pb + 1] = p
        addNeed(p, X)
      end
    end
    status[X] = "blocked"
    blocked[X] = { recipe = best, problems = bprobs, parentsBlocked = pb }
    order[#order + 1] = X -- after its blocked parents (post-order)
    return true
  end

  for _, X in ipairs(opts.wanted or {}) do eval(X) end
  -- what the robot's own climb needs each blocked species for
  for _, X in ipairs(opts.wanted or {}) do
    if not blocked[X] then
      for _, r in ipairs(opts.recipesOf(X) or {}) do
        for _, p in ipairs({ r.princess, r.drone }) do
          if blocked[p] and #(opts.recipesOf(X) or {}) == 1 then addNeed(p, X) end
        end
      end
    end
  end
  for _, l in pairs(neededBy) do table.sort(l) end
  return { blocked = blocked, order = order, neededBy = neededBy }
end

-- the set to hand the scheduler (mc/world/robot_world _busyElsewhere)
function M.blockedSet(res)
  local s = {}
  for X in pairs(res.blocked) do s[X] = true end
  return s
end

-- "in the Nether" / "on a Clay block, where it is Normal/Damp" ...
local function whereText(probs)
  local parts, seen = {}, {}
  for _, p in ipairs(probs) do
    if p.where and not seen[p.where] then seen[p.where] = true; parts[#parts + 1] = p.where end
  end
  return table.concat(parts, ", ")
end
M.whereText = whereText

local function reportText(probs)
  local parts, seen = {}, {}
  local function add(text)
    if text and not seen[text] then seen[text] = true; parts[#parts + 1] = text end
  end
  for _, p in ipairs(probs) do
    add(p.where)
    if p.keep then add("result must be kept " .. p.keep) end
  end
  return table.concat(parts, "; ")
end
M.reportText = reportText

local function reasonText(probs)
  local parts = {}
  for _, p in ipairs(probs) do parts[#parts + 1] = p.text end
  return table.concat(parts, "; ")
end

function M.blockedMutationText(X, info)
  local r = info.recipe
  local reasons = {}
  local reason = reasonText(info.problems)
  if reason ~= "" then reasons[#reasons + 1] = reason end
  for _, parent in ipairs(info.parentsBlocked or {}) do
    reasons[#reasons + 1] = "parent " .. parent .. " is also blocked (see its mutation line)"
  end
  if #reasons == 0 then reasons[1] = "no feasible recipe in this pen" end
  return string.format("%s princess x %s drone -> %s: %s",
    r.princess, r.drone, X, table.concat(reasons, "; "))
end

--[[ the notice for blocked species X.
  delivered = { princess = true, drone = n } -- what is in the output chest
  noOutput  = true when no output chest is set up
--]]
local function an(word) return (tostring(word):match("^[AEIOUaeiou]") and "an " or "a ") .. word end

function M.notice(X, info, neededBy, delivered, noOutput)
  local r = info.recipe
  delivered = delivered or {}
  -- where to breed it: what fails here, plus the blocks it needs wherever
  -- it is bred (a met foundation here is still needed there)
  local probs = {}
  for _, p in ipairs(info.problems) do probs[#probs + 1] = p end
  for _, c in ipairs(r.conditions or {}) do
    local label = tostring(c):match("^Requires (.+) as a foundation%.?$")
    if label then
      probs[#probs + 1] = { where = "on " .. an(label) .. (label:lower():find("block", 1, true) and "" or " block") }
    end
  end
  local keep
  for _, p in ipairs(info.problems) do if p.keep then keep = p.keep end end
  local where = whereText(probs)
  local pblocked = {}
  for _, p in ipairs(info.parentsBlocked or {}) do pblocked[p] = true end
  local function part(sp, role, got)
    if pblocked[sp] then return string.format("%s %s (breed %s first: see its notice)", an(sp), role, sp) end
    if got then return string.format("the %s %s in the output chest", sp, role) end
    if noOutput then return string.format("%s %s (no output chest set up: setup role 'o')", an(sp), role) end
    return string.format("%s %s (the robot puts one in the output chest once it has a spare one)", an(sp), role)
  end
  local todo = string.format("Breed %s%s from %s + %s%s. Then put the new bees in the input chest and pick 'scan input'.",
    X, where ~= "" and (" " .. where .. ",") or "", part(r.princess, "princess", delivered.princess),
    part(r.drone, "drone", delivered.drone),
    keep and (", and keep it " .. keep .. " (it can't live in this pen)") or "")
  local text = string.format("%s can't be bred in this pen: %s", X, reasonText(info.problems))
  local nb = neededBy and neededBy[X]
  if nb and #nb > 0 then text = text .. " (needed for " .. table.concat(nb, ", ") .. ")" end
  return { key = "mutation:" .. X, kind = "mutation_manual", text = text, todo = todo }
end

--[[ deliveryPlan: which parent bees to put in the output chest now.
  Only SURPLUS (above the bank reserve) is ever spent, never a blocked parent,
  never twice (delivered[X][role]). One princess + up to `drones` drones per
  blocked species.
  have(sp) -> { P, D }; reserve = { P = minPrincesses, D = minDrones }
  -> { { species = X, role = "princess"|"drone", parent = sp, count = n }, ... }
--]]
function M.deliveryPlan(res, have, reserve, delivered, drones)
  drones = drones or 4
  delivered = delivered or {}
  local spent = {}
  local function left(sp, k)
    local h = have(sp) or {}
    local s = spent[sp] or { P = 0, D = 0 }
    return (h[k] or 0) - s[k] - (reserve[k] or 0)
  end
  local function spend(sp, k, n)
    spent[sp] = spent[sp] or { P = 0, D = 0 }
    spent[sp][k] = spent[sp][k] + n
  end
  local plan = {}
  for _, X in ipairs(res.order) do
    local info = res.blocked[X]
    local r, d = info.recipe, delivered[X] or {}
    if not d.princess and not res.blocked[r.princess] and left(r.princess, "P") >= 1 then
      spend(r.princess, "P", 1)
      plan[#plan + 1] = { species = X, role = "princess", parent = r.princess, count = 1 }
    end
    if not d.drone and not res.blocked[r.drone] then
      local n = math.min(drones, left(r.drone, "D"))
      if n >= 1 then
        spend(r.drone, "D", n)
        plan[#plan + 1] = { species = X, role = "drone", parent = r.drone, count = n }
      end
    end
  end
  return plan
end

--[[ input chest: classify what the scan found (labels as OC reports them,
  "Sinister Princess" / "Forest Drone" / "Meadows Queen").
  stacks = { { label, size, name } ... } -> take (bool per stack), summary text
--]]
function M.inputRole(stack)
  local n = ((stack.name or "") .. " " .. (stack.label or "")):lower()
  if n:find("princess") then return "princess" end
  if n:find("drone") then return "drone" end
  if n:find("queen") then return "queen" end
  return nil
end

function M.inputSummary(found, left)
  local parts = {}
  for _, e in ipairs(found) do parts[#parts + 1] = string.format("%s x%d", e.label, e.size) end
  local text
  if #parts == 0 then text = "Input chest: no princesses or drones found"
  else text = "Input chest: took " .. table.concat(parts, ", ") end
  if left and #left > 0 then
    local l = {}
    for _, e in ipairs(left) do l[#l + 1] = string.format("%s x%d (%s)", e.label, e.size, e.why) end
    text = text .. "; left in the chest: " .. table.concat(l, ", ")
  end
  return text
end

--[[ LOAD GUARD (user, 2026-12-01: "Martin put a Sinister queen into the
  apiary instead of instructing the user"). A princess of a species that
  can't WORK in this pen's climate never goes into an apiary: the queen
  would sit there for good, making nothing and holding the apiary (Martin:
  Sinister, Fiendish, Demonic and two Marshy queens, 5 of 5 apiaries).
  allow = { [sp] = true } overrides (config.envcheck.allow).
  -> nil (fine) | "can't work in this pen's climate (needs Hellish/Arid)"
--]]
function M.refuseLoad(sp, pen, data, allow)
  if not sp or (allow and allow[sp]) then return nil end
  local ok, need = M.works(sp, pen, data)
  if ok then return nil end
  return "can't work in this pen's climate (needs " .. need .. ")"
end

-- the tolerance alleles a bee ACTUALLY works with (her analyzed genome's
-- active temperature/humidity tolerance, as "both1"/"none"), nil when the
-- stack isn't analyzed. Molly 2026-12-02: a Rocky/Forest princess went into
-- the Warm/Damp alveary because Rocky's TEMPLATE tolerates +-1; her active
-- tolerance allele was Forest's NONE, so the queen wanted exactly Normal
-- and sat there for good.
function M.ownTolerance(stack)
  local ind = type(stack) == "table" and stack.individual
  local a = type(ind) == "table" and ind.active
  if type(a) ~= "table" or ind.isAnalyzed == false then return nil end
  local function norm(v)
    if v == nil then return nil end
    return (tostring(v):gsub("_", "")):lower()
  end
  local t, h = norm(a.temperatureTolerance), norm(a.humidityTolerance)
  if t == nil and h == nil then return nil end
  return { t or "none", h or "none" }
end

-- species of a bee stack from its label ("Sinister Queen" -> "Sinister", role)
function M.beeOf(stack)
  local label = stack and tostring(stack.label or "") or ""
  for _, role in ipairs({ "Queen", "Princess", "Drone" }) do
    local sp = label:match("^(.-) " .. role .. "$")
    if sp and sp ~= "" then return sp, role:lower() end
  end
  return nil
end

-- the notice for a queen already in an apiary that can't work here
-- (loaded before the guard, or put in by hand); where = "at -160 78 2"
function M.stuckQueenNotice(siteName, where, sp, why)
  return {
    key = "queen:" .. tostring(siteName), kind = "mutation_manual", reopen = true,
    text = string.format("Apiary %s%s holds %s queen that %s: she makes nothing and blocks the apiary",
      tostring(siteName), where and (" (" .. where .. ")") or "", an(sp), why),
    todo = string.format("Take the %s queen out of apiary %s by hand (the robot can't take queens out). "
      .. "Breed %s where its climate is met, or put it on the allow list if it does work here.",
      sp, tostring(siteName), sp),
  }
end

return M
