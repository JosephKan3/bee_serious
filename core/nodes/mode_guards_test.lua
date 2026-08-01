--[[
  mode_guards_test.lua — unit tests for core/nodes/mode_guards.lua ONLY.

  Run: lua core/nodes/mode_guards_test.lua
--]]

package.path = "./?.lua;" .. package.path

local MG = require("core.nodes.mode_guards")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- perfectBeeBanked ----

check("false when config.perfectSpecies missing", (function()
  local ctx = { state = { config = {} } }
  return MG.perfectBeeBanked(ctx) == false
end)())

check("false when config missing entirely", (function()
  local ctx = { state = {} }
  return MG.perfectBeeBanked(ctx) == false
end)())

check("false when species not in bank at all", (function()
  local ctx = { state = { config = { perfectSpecies = "Perfect" }, bank = {} } }
  return MG.perfectBeeBanked(ctx) == false
end)())

check("false when below reserve (default minP=1, minD=8)", (function()
  local ctx = {
    state = {
      config = { perfectSpecies = "Perfect" },
      bank = { Perfect = { purePrincesses = 1, pureDrones = 7 } },
    },
  }
  return MG.perfectBeeBanked(ctx) == false
end)())

check("true when reserve exactly met (default minP=1, minD=8)", (function()
  local ctx = {
    state = {
      config = { perfectSpecies = "Perfect" },
      bank = { Perfect = { purePrincesses = 1, pureDrones = 8 } },
    },
  }
  return MG.perfectBeeBanked(ctx) == true
end)())

check("respects custom minPrincesses/minDrones from config", (function()
  local ctx = {
    state = {
      config = { perfectSpecies = "Perfect", minPrincesses = 2, minDrones = 3 },
      bank = { Perfect = { purePrincesses = 2, pureDrones = 3 } },
    },
  }
  return MG.perfectBeeBanked(ctx) == true
end)())

check("false when custom minPrincesses not yet met", (function()
  local ctx = {
    state = {
      config = { perfectSpecies = "Perfect", minPrincesses = 2, minDrones = 3 },
      bank = { Perfect = { purePrincesses = 1, pureDrones = 3 } },
    },
  }
  return MG.perfectBeeBanked(ctx) == false
end)())

print()
if failures == 0 then
  print("All mode_guards tests passed.")
else
  print(failures .. " mode_guards test(s) FAILED.")
  os.exit(1)
end
