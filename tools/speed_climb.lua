--[[
  speed_climb.lua -- offline: how far up the mutation tree are the fast
  (production speed) species, i.e. how much would a speed target add to the
  climb before traitmaxxing can start?

    lua tools/speed_climb.lua [minSpeed]      (default 1.4 = "faster")

  Species templates (legacy/bee_templates.dat, Java-enum keyed like TC_AIR)
  are matched to live species through their UID (legacy/bee_species.dat:
  magicbees.speciesTCAir = "Aer"), which avoids the display-name collisions
  of bee_templates.canonical (TC_AIR and AM_AIR both fold to "AIR"). Steps
  come from legacy bee_mutation_graph.planBreedingTree, the planner the
  climb uses.
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path
package.loaded["sides"] = { down = 0 }
package.loaded["component"] = setmetatable({}, { __index = function() return {} end })

local L = require("bee_keeper_manager")
local MG = require("bee_mutation_graph")
local values = require("bee_allele_values")
local minSpeed = tonumber(arg[1] or "") or 1.4

local config = {}
assert(L.loadMutationGraph(config, "legacy/bee_mutations.dat"), "graph")
local graph = config.mutationGraph
local templates = assert(loadfile("legacy/bee_templates.dat"))()
local species
do -- bee_species.dat is a bare table literal (no "return")
  local f = assert(io.open("legacy/bee_species.dat", "r"))
  species = assert(load("return " .. f:read("*a")))()
  f:close()
end

local function canon(s) return (tostring(s):upper():gsub("[^A-Z0-9]", "")) end
-- template key -> entry, by canonical key (TC_AIR -> TCAIR)
local tByKey = {}
for key, e in pairs(templates) do tByKey[canon(key)] = { key = key, entry = e } end

-- live display name -> raw template via the UID suffix
local rows = {}
for _, sp in ipairs(species) do
  local suffix = sp.uid and (sp.uid:match("[Ss]pecies%.?(.+)$") or sp.uid:match("%.([^%.]+)$"))
  local t = suffix and tByKey[canon(suffix)]
  if t and t.entry.traits and t.entry.traits.speed then
    local raw = values.templateToRaw(t.entry.traits)
    rows[#rows + 1] = { name = sp.name, uid = sp.uid, key = t.key, speed = raw.speed, word = t.entry.traits.speed }
  end
end
table.sort(rows, function(a, b) if a.speed ~= b.speed then return a.speed > b.speed end return a.name < b.name end)

local function steps(owned, target)
  if owned[target] then return 0, {} end
  local ok, plan = pcall(MG.planBreedingTree, graph, owned, target)
  if not ok or not plan or not plan.steps or #plan.steps == 0 then return nil end
  return #plan.steps, plan.steps
end

local pen = { Forest = true, Meadows = true }
local allLeaves = {}
for sp in pairs(graph.leaves or {}) do allLeaves[sp] = true end

print(string.format("species with production speed >= %.1f (template -> live name via UID):", minSpeed))
print(string.format("%-14s %-6s %-8s %-22s %14s %16s", "species", "speed", "word", "template", "from pen(F+M)", "from 18 bases"))
for _, r in ipairs(rows) do
  if r.speed >= minSpeed then
    local inGraph = graph.allSpecies and graph.allSpecies[r.name]
    local a = inGraph and steps(pen, r.name)
    local b = inGraph and steps(allLeaves, r.name)
    print(string.format("%-14s %-6.1f %-8s %-22s %14s %16s", r.name, r.speed, r.word, r.key,
      inGraph and (a and (a .. " steps") or "unreachable") or "not in graph",
      inGraph and (b and (b .. " steps") or "unreachable") or "not in graph"))
  end
end

-- every fast species' path from the pen (base species the pen doesn't own
-- yet are marked: they have to come from hives first)
for _, r in ipairs(rows) do
  if r.speed >= minSpeed and graph.allSpecies and graph.allSpecies[r.name] then
    local n, st = steps(pen, r.name)
    if n then
      local need = {}
      for _, s in ipairs(st) do
        for _, p in ipairs({ s.princess, s.drone }) do
          if (graph.leaves or {})[p] and not pen[p] then need[p] = true end
        end
      end
      local nl = {}
      for p in pairs(need) do nl[#nl + 1] = p end
      table.sort(nl)
      print(string.format("\n%s (speed %.1f, %s): %d steps; base species needed from hives: %s", r.name, r.speed,
        r.word, n, #nl > 0 and table.concat(nl, ", ") or "none"))
      for i, s in ipairs(st) do
        print(string.format("  %2d. %s = %s x %s%s", i, s.result, s.princess, s.drone,
          (s.conditions and #s.conditions > 0) and ("   [needs: " .. table.concat(s.conditions, "; ") .. "]") or ""))
      end
    end
  end
end

-- the cheapest fast species from the pen, with its path
local best, bestN, bestSteps
for _, r in ipairs(rows) do
  if r.speed >= minSpeed and graph.allSpecies and graph.allSpecies[r.name] then
    local n, st = steps(pen, r.name)
    if n and (not bestN or n < bestN) then best, bestN, bestSteps = r, n, st end
  end
end
if best then
  print(string.format("\ncheapest from the pen: %s (speed %.1f), %d steps:", best.name, best.speed, bestN))
  for i, s in ipairs(bestSteps) do
    print(string.format("  %2d. %s = %s x %s%s", i, s.result, s.princess, s.drone,
      (s.conditions and #s.conditions > 0) and ("   [needs: " .. table.concat(s.conditions, "; ") .. "]") or ""))
  end
end
