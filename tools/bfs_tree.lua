-- bfs_tree.lua: species list + BFS climb layers from legacy/bee_mutations.dat
-- usage (repo root): lua tools/bfs_tree.lua > docs/bee_species_and_bfs_tree.md
local raw = load("return " .. io.open("legacy/bee_mutations.dat"):read("a"))()
local MG = dofile("core/nodes/mutation_graph_core.lua")
local g = MG.build(raw)
local billy = {}
for s in ("Growing Blue Rocky Thriving Diligent Blooming Common Red Cultivated Unweary Forest Purple Imperial Majestic Industrious Noble Robust Ancient Meadows Machinist Tolerant Resilient"):gmatch("%S+") do billy[s] = true end
local function layers(start)
  local have, out = {}, {}
  for s in pairs(start) do have[s] = 0 end
  local L = 0
  while true do
    L = L + 1
    local new = {}
    for X, list in pairs(g.byResult) do
      if not have[X] then
        local best
        for _, m in ipairs(list) do
          if have[m.princess] and have[m.drone] then
            local sc = (#m.conditions == 0 and 1000 or 0) + (m.chance or 0)
            if not best or sc > best.sc then best = { m = m, sc = sc } end
          end
        end
        if best then new[#new + 1] = { X = X, m = best.m } end
      end
    end
    if #new == 0 then break end
    table.sort(new, function(a, b) return a.X < b.X end)
    out[L] = new
    for _, e in ipairs(new) do have[e.X] = L end
  end
  return out, have
end
local o = {}
local function p(s) o[#o + 1] = s or "" end
local all = {}
for s in pairs(g.allSpecies) do all[#all + 1] = s end
table.sort(all)
local leaves = {}
for s in pairs(g.leaves) do leaves[#leaves + 1] = s end
table.sort(leaves)
local L1, have1 = layers({ Forest = true, Meadows = true, Rocky = true })
local allStart = {}
for _, s in ipairs(leaves) do allStart[s] = true end
local L2, have2 = layers(allStart)
local n1, n2 = 0, 0
for _ in pairs(have1) do n1 = n1 + 1 end
for _ in pairs(have2) do n2 = n2 + 1 end

p("# Bee species and the BFS climb tree")
p()
p("Generated from `legacy/bee_mutations.dat` (the GTNH 2.8.4 mutation list the robots load: " .. #raw .. " mutations, " .. #all .. " species). Regenerate with `lua tools/bfs_tree.lua > docs/bee_species_and_bfs_tree.md`.")
p()
p("## How the BFS climb picks (`PBC.bfsFrontier`, `RW.bfsClimbTarget`)")
p()
p("- A species can **parent** once it has 1 pure princess and 2 or more pure drones.")
p("- The frontier is every species not yet held that has a recipe whose princess and drone species can both parent: one layer out from what is banked.")
p("- Recipe per species: no special condition first, then the highest chance. Recipes with conditions pass only if `gateSpecialConditions` clears them for the pen (biome, foundation block), else the species is deferred.")
p("- Order among frontier species: most carriers already in stock first (keeps the current target stable), then the recipe score, then the name.")
p()
p("The tree below replays that rule layer by layer, as if each layer were fully banked before the next. Mutation direction matters: the first parent is the **princess**, the second the **drone**.")
p()
p("## The tree from Forest + Meadows + Rocky (what both robots start with)")
p()
p("Reaches " .. (n1 - 3) .. " species in " .. #L1 .. " layers. ✅ = Billy holds a traitmax bank (21 in his last saved census plus Resilient). 🔒 = needs a special condition (Billy defers these unless the pen satisfies it).")
p()
p("| Layer | Species | Princess × Drone | Chance | Condition |")
p("|---|---|---|---|---|")
p("| 0 | ✅ Forest, ✅ Meadows, ✅ Rocky | base | | |")
for L, list in ipairs(L1) do
  for _, e in ipairs(list) do
    local c = #e.m.conditions > 0 and ("🔒 " .. table.concat(e.m.conditions, " ")) or ""
    p(string.format("| %d | %s%s | %s × %s | %g%% | %s |", L, billy[e.X] and "✅ " or "", e.X, e.m.princess, e.m.drone, e.m.chance, c))
  end
end
p()
p("Machinist is banked even though its recipe is conditional: the user accepted the GT-machine condition (`mc/accept`).")
p()
p("### Unconditioned core (what the climb can do with no special setup)")
p()
p("```mermaid")
p("flowchart LR")
local id = {}
local function nid(s) if not id[s] then id[s] = "n" .. (function() local c = 0; for _ in pairs(id) do c = c + 1 end; return c end)() end return id[s] end
local edges = {}
for _, list in ipairs(L1) do
  for _, e in ipairs(list) do
    if #e.m.conditions == 0 and have1[e.m.princess] and have1[e.m.drone] then
      local a, b, x = nid(e.m.princess), nid(e.m.drone), nid(e.X)
      edges[#edges + 1] = string.format("  %s -->|P| %s", a, x)
      edges[#edges + 1] = string.format("  %s -.->|D| %s", b, x)
    end
  end
end
local names = {}
for s, i in pairs(id) do names[#names + 1] = { s = s, i = i } end
table.sort(names, function(a, b) return a.s < b.s end)
for _, n in ipairs(names) do p(string.format('  %s["%s%s"]', n.i, billy[n.s] and "✅ " or "", n.s)) end
for _, e in ipairs(edges) do p(e) end
p("```")
p()
p("Solid arrow = princess species, dotted = drone species.")
p()
p("## Base species (" .. #leaves .. ": no mutation makes them)")
p()
p("Layer 0 of every climb: these come from hives (or the starting chest), never from a mutation.")
p()
-- base species aren't in legacy/bee_species.dat (bred species only): same table as tools/bee_graph.py
local BASE = {
  Forest = { "forestry.speciesForest", "Normal", "Normal" }, Meadows = { "forestry.speciesMeadows", "Normal", "Normal" },
  Modest = { "forestry.speciesModest", "Hot", "Arid" }, Tropical = { "forestry.speciesTropical", "Warm", "Damp" },
  Wintry = { "forestry.speciesWintry", "Icy", "Normal" }, Marshy = { "forestry.speciesMarshy", "Normal", "Damp" },
  Steadfast = { "forestry.speciesSteadfast", "Normal", "Normal" }, Valiant = { "forestry.speciesValiant", "Normal", "Normal" },
  Monastic = { "forestry.speciesMonastic", "Normal", "Normal" }, Ender = { "forestry.speciesEnded", "Cold", "Normal" },
  Rocky = { "extrabees.species.rock", "Normal", "Normal" }, Embittered = { "extrabees.species.basalt", "Hellish", "Arid" },
  Attuned = { "magicbees.speciesAttuned", "Normal", "Normal" }, Sorcerous = { "magicbees.speciesSorcerous", "Hot", "Arid" },
  Unusual = { "magicbees.speciesUnusual", "Normal", "Normal" }, Infernal = { "magicbees.speciesInfernal", "Hellish", "Arid" },
  Oblivion = { "magicbees.speciesOblivion", "Cold", "Normal" }, Botanic = { "magicbees.speciesBotBotanic", "Normal", "Normal" },
}
local MODS = { forestry = "Forestry", extrabees = "ExtraBees", magicbees = "MagicBees" }
p("| Bee | Mod | Climate (temp / humidity) | Species uid |")
p("|---|---|---|---|")
for _, s in ipairs(leaves) do
  local d = BASE[s]
  if d then
    p(string.format("| %s | %s | %s / %s | `%s` |", s, MODS[d[1]:match("^(%w+)")], d[2], d[3], d[1]))
  else
    p(string.format("| %s | ? | ? | ? |", s))
  end
end
p()
p("## Reachable only with other base species (" .. (n2 - n1) .. ")")
p()
p("With all " .. #leaves .. " base species banked, the BFS would reach " .. (n2 - #leaves) .. " bred species in " .. #L2 .. " layers. These are the ones that Forest + Meadows + Rocky can't reach, by the layer they'd appear at:")
p()
local byL = {}
for s, L in pairs(have2) do if L > 0 and not have1[s] then byL[L] = byL[L] or {}; table.insert(byL[L], s) end end
for L = 1, #L2 do if byL[L] then table.sort(byL[L]); p(string.format("- **Layer %d:** %s", L, table.concat(byL[L], ", "))) end end
p()
local un = {}
for _, s in ipairs(all) do if not have2[s] then un[#un + 1] = s end end
p("## Never reachable from the mutation list (" .. #un .. ")")
p()
p(#un > 0 and table.concat(un, ", ") or "(none)")
p()
p("## All " .. #all .. " species, A to Z")
p()
local cur, line = nil, {}
for _, s in ipairs(all) do
  local c = s:sub(1, 1):upper()
  if c ~= cur then
    if cur then p("- **" .. cur .. ":** " .. table.concat(line, ", ")) end
    cur, line = c, {}
  end
  line[#line + 1] = s
end
p("- **" .. cur .. ":** " .. table.concat(line, ", "))
io.write(table.concat(o, "\n"), "\n")
