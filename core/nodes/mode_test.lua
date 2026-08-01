--[[
  mode_test.lua — unit tests for core/nodes/mode.lua's WIRING using a
  minimal stub world. Confirms mutually-exclusive mode dispatch, the T11
  gate's two branches, and that Climb/Reach are currently leaves.

  Run: lua core/nodes/mode_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function stubWorld(calls)
  return {
    rainbowCollect = function(ctx) calls[#calls+1] = "R8"; return "rainbow step" end,
    speciesClimb = function(ctx) calls[#calls+1] = "R9"; return "species step" end,
    shortestMutatePathToPerfectAlleles = function(ctx) calls[#calls+1] = "T7"; return "planned" end,
    selectNextParentSpecies = function(ctx) calls[#calls+1] = "Climb"; return "climb step" end,
    getAllReachableSpecies = function(ctx) calls[#calls+1] = "Reach"; return "reached" end,
  }
end

local function freshMode()
  Registry.reset()
  package.loaded["core.nodes.mode"] = nil
  require("core.nodes.mode")
end

-- ---- Mode dispatch: rainbow ----

do
  freshMode()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { currentSite = { mode = "rainbow" }, config = {} } }
  local result = Engine.step(ctx, "Mode")
  check("Mode dispatches rainbow -> R8", result.node == "R8" and calls[1] == "R8")
  check("R8 advances to Climb", result.next == "Climb")
end

-- ---- Mode dispatch: species ----

do
  freshMode()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { currentSite = { mode = "species" }, config = {} } }
  local result = Engine.step(ctx, "Mode")
  check("Mode dispatches species -> R9", result.node == "R9" and calls[1] == "R9")
  check("R9 advances to Climb", result.next == "Climb")
end

-- ---- Mode dispatch: traitmax, perfect NOT banked -> T7 -> Climb ----

do
  freshMode()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = { currentSite = { mode = "traitmax" }, config = { perfectSpecies = "Perfect" }, bank = {} },
  }
  local result = Engine.step(ctx, "Mode")
  check("Mode/T11 with no bank routes through T7", result.node == "T7" and calls[1] == "T7")
  check("T7 advances to Climb", result.next == "Climb")
end

-- ---- Mode dispatch: traitmax, perfect IS banked -> Reach directly (skips T7) ----

do
  freshMode()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      currentSite = { mode = "traitmax" },
      config = { perfectSpecies = "Perfect" },
      bank = { Perfect = { purePrincesses = 1, pureDrones = 8 } },
    },
  }
  local result = Engine.step(ctx, "Mode")
  check("Mode/T11 with perfect banked routes straight to Reach", result.node == "Reach")
  check("T7 was NOT called (guard chose Reach)", calls[1] == "Reach" and #calls == 1)
end

-- ---- Mode with unrecognized mode: rests at Mode itself (Gap #1 leaf) ----

do
  freshMode()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { currentSite = { mode = "unknown" }, config = {} } }
  local result = Engine.step(ctx, "Mode")
  check("Mode rests when no mode guard matches", result.node == "Mode" and result.next == nil)
  check("no world calls made when Mode rests", #calls == 0)
end

-- ---- Climb and Reach are leaves ----

for _, leafName in ipairs({ "Climb", "Reach" }) do
  freshMode()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { config = {} } }
  local result = Engine.step(ctx, leafName)
  check(leafName .. " is currently a leaf (no next)", result.next == nil)
  check(leafName .. " ran its own world call", calls[1] == leafName)
end

print()
if failures == 0 then
  print("All mode wiring tests passed.")
else
  print(failures .. " mode wiring test(s) FAILED.")
  os.exit(1)
end
