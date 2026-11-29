--[[
  traitmax_settings_test.lua -- mc/traitmax_settings.lua against the REAL
  mutation graph + templates (+ the GT speed templates) and the real legacy
  traitmax planner.

  Run from the repo root: lua mc/traitmax_settings_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path
package.loaded["sides"] = { down = 0 }
package.loaded["component"] = setmetatable({}, { __index = function() return {} end })

local TS = require("mc.traitmax_settings")
local L = require("bee_keeper_manager")
local TM = require("bee_traitmax")
local MG = require("bee_mutation_graph")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function fresh(traitmax)
  package.loaded["bee_trait_config"] = nil
  local Cfg = require("bee_trait_config")
  local config = { traitmax = traitmax }
  assert(L.loadMutationGraph(config, "legacy/bee_mutations.dat"))
  assert(L.loadTemplates(config, "legacy/bee_templates.dat"))
  local gt = assert(loadfile("legacy/bee_templates_gt.dat"))()
  local msg = TS.apply(config, Cfg, gt)
  local plan = TM.plan(config.mutationGraph, { Forest = true, Meadows = true }, config.templates,
    Cfg.activeTraits(), Cfg.isGoodValue, {})
  return plan, Cfg, msg, config
end

-- defaults: production on, fastest, Machinist
local plan, Cfg, msg, config = fresh(nil)
print("   " .. msg)
check("default: speed is a target (>= 1.7)", Cfg.targets.speed.kind == "atLeast" and Cfg.targets.speed.target == 1.7)
check("default: speed is covered by MACHINIST", plan.perTrait.speed == "Machinist", tostring(plan.perTrait.speed))
check("...so Machinist is a donor the climb will bank", plan.donorSet.Machinist == true)

-- Machinist's mutation needs a running GT machine: accepted -> met
local st = MG.planBreedingTree(config.mutationGraph, { Forest = true, Meadows = true }, "Machinist")
local last = st.steps[#st.steps]
check("Machinist's step carries the GT-machine condition", last.result == "Machinist"
  and last.conditions and last.conditions[1] and last.conditions[1]:find("running GT Machine", 1, true) ~= nil,
  last.conditions and last.conditions[1] or "none")
check("accepted gt_machine -> that condition counts as met", TS.allAccepted(last.conditions, { gt_machine = true }))
check("not accepted -> deferred", not TS.allAccepted(last.conditions, {}))
check("other conditions are never auto-accepted",
  not TS.allAccepted({ "Requires Clay as a foundation." }, { gt_machine = true }))

-- no preferred donor: the planner picks (it chose Apatite before)
plan = fresh({ speedDonor = false })
check("speedDonor = false: the planner chooses the speed donor itself", plan.perTrait.speed ~= nil
  and plan.perTrait.speed ~= "Machinist", tostring(plan.perTrait.speed))

-- blinding tier: every Blinding bee needs hive species the pen doesn't own
plan, Cfg, msg, config = fresh({ speedTier = "blinding", speedDonor = false })
local unc = table.concat(plan.uncoverable or {}, ",")
check("speedTier = blinding from Forest + Meadows: speed is uncoverable (needs other hives)",
  Cfg.targets.speed.target == 2.0 and unc:find("speed", 1, true) ~= nil, unc)
local all = {}
for sp in pairs(config.mutationGraph.leaves) do all[sp] = true end
local planAll = TM.plan(config.mutationGraph, all, config.templates, Cfg.activeTraits(), Cfg.isGoodValue, {})
local blind = { Enderium = true, Stardust = true, Trinium = true }
check("...with every base hive species owned, a Blinding GT bee covers speed",
  blind[planAll.perTrait.speed or ""] == true, tostring(planAll.perTrait.speed))

-- production off
plan, Cfg, msg = fresh({ prioritizeProduction = false })
check("prioritizeProduction = false: speed is not a target", Cfg.targets.speed.kind == "any", msg)
check("...and Machinist isn't a donor", not plan.donorSet.Machinist)

package.loaded["bee_trait_config"] = nil
print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
