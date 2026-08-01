--[[
  mode_integration_test.lua — INTEGRATION test: core/nodes/mode.lua wired
  against the REAL sim/world/fake_world.lua backend, driven through
  Engine.step. Exercises rainbow/species/traitmax dispatch end-to-end and
  checks fake_world's own state (ctx.state.target, climbSteps, reachable)
  responded correctly.

  Run: lua core/nodes/mode_integration_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function freshMode()
  Registry.reset()
  package.loaded["core.nodes.mode"] = nil
  require("core.nodes.mode")
end

-- ---- Rainbow mode: picks the lowest unbanked reachable species, then
--      Climb pops it as the current climb target. ----

do
  freshMode()
  local world = FakeWorld.newBackend({ reachableSpecies = { "Meadows", "Forest", "Common" } })
  local ctx = Context.new(world, {
    currentSite = { mode = "rainbow" },
    bank = { Forest = { purePrincesses = 1, pureDrones = 8 } }, -- Forest already banked
    config = {},
  })

  local r1 = Engine.step(ctx, "Mode")
  check("rainbow: dispatches to R8", r1.node == "R8")
  check("rainbow: picks lexicographically-lowest unbanked species", ctx.state.target == "Common",
    "target=" .. tostring(ctx.state.target))
  check("rainbow: R8 advances to Climb", r1.next == "Climb")

  local r2 = Engine.step(ctx, r1.next)
  check("rainbow->Climb: pops the seeded step as currentClimbTarget",
    ctx.state.currentClimbTarget == "Common", tostring(ctx.state.currentClimbTarget))
  -- Climb's next child (Visit1/S1) isn't registered in this mode-only test
  -- (see s1_integration_test.lua for that) -- just confirm the guard WOULD
  -- fire (a step was popped) without stepping into the unregistered node.
  check("rainbow->Climb: reports a step was selected", r2.next == "Visit1")
end

-- ---- Rainbow mode: all reachable species already banked -> complete. ----

do
  freshMode()
  local world = FakeWorld.newBackend({ reachableSpecies = { "Forest" } })
  local ctx = Context.new(world, {
    currentSite = { mode = "rainbow" },
    bank = { Forest = { purePrincesses = 1, pureDrones = 8 } },
    config = {},
  })
  local r = Engine.step(ctx, "Mode")
  check("rainbow complete when everything reachable is banked", r.status == "rainbow_complete")
  check("target cleared on completion", ctx.state.target == nil)
end

-- ---- Species mode: fixed target from config, not a candidate search. ----

do
  freshMode()
  local world = FakeWorld.newBackend()
  local ctx = Context.new(world, {
    currentSite = { mode = "species" },
    bank = {},
    config = { targetSpecies = "Meadows" },
  })
  local r = Engine.step(ctx, "Mode")
  check("species: dispatches to R9", r.node == "R9")
  check("species: target set from config, not a search", ctx.state.target == "Meadows")
end

-- ---- Traitmax mode: not banked -> T7 plans -> Climb pops the planned step. ----

do
  freshMode()
  local world = FakeWorld.newBackend()
  local ctx = Context.new(world, {
    currentSite = { mode = "traitmax" },
    bank = {},
    config = { perfectSpecies = "Perfect" },
  })

  local r1 = Engine.step(ctx, "Mode")
  check("traitmax not banked: routes through T7", r1.node == "T7")
  check("T7 seeded climbSteps with the perfect target", ctx.state.climbSteps[1] == "Perfect")
  check("T7 advances to Climb", r1.next == "Climb")

  local r2 = Engine.step(ctx, r1.next)
  check("Climb popped the seeded step as currentClimbTarget", ctx.state.currentClimbTarget == "Perfect")
  check("Climb consumed the step (list now empty)", #ctx.state.climbSteps == 0)
end

-- ---- Traitmax mode: already banked -> Reach populates ctx.state.reachable. ----

do
  freshMode()
  local world = FakeWorld.newBackend({ reachableSpecies = { "Forest", "Common" } })
  local ctx = Context.new(world, {
    currentSite = { mode = "traitmax" },
    bank = { Perfect = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Perfect" },
  })

  local r = Engine.step(ctx, "Mode")
  check("traitmax banked: routes straight to Reach (T7 skipped)", r.node == "Reach")
  check("Reach populated ctx.state.reachable", ctx.state.reachable.Forest == true and ctx.state.reachable.Common == true)
end

print()
if failures == 0 then
  print("All mode integration tests passed.")
else
  print(failures .. " mode integration test(s) FAILED.")
  os.exit(1)
end
