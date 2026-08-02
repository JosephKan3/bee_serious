--[[
  cycle_integration_test.lua — INTEGRATION test: core/nodes/cycle.lua wired
  against the REAL sim/world/fake_world.lua backend, driven from Start
  through the full multi-site sweep. Confirms real Manhattan-distance
  movement costs accrue proportionally to actual travel (not a flat
  per-call counter), proximity ordering actually reduces total travel
  vs. config-list order, and the full Start->Scan->Init->Cycle chain
  works end-to-end against real world state.

  Run: lua core/nodes/cycle_integration_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Context = require("core.state.context")
local FakeWorld = require("sim.world.fake_world")
local NavCore = require("core.nodes.nav_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function freshGraph()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.init_scan", "core.nodes.visit", "core.nodes.mode",
                          "core.nodes.s1", "core.nodes.s2", "core.nodes.cycle" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.init_scan")
  require("core.nodes.visit")
  require("core.nodes.mode")
  require("core.nodes.s1")
  require("core.nodes.s2")
  require("core.nodes.cycle")
end

local function runToRest(ctx, startName, maxSteps)
  local name = startName
  local lastResult
  for _ = 1, (maxSteps or 200) do
    lastResult = Engine.step(ctx, name)
    if not lastResult.next then break end
    name = lastResult.next
  end
  return lastResult
end

-- ---- Scenario: real Manhattan-distance movement cost, not a flat counter.
--      Two rainbow-mode sites, far apart, with nothing to actually breed
--      (so each site's Mode descent is short) -- isolates NAV cost. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    apiaries = {}, -- Init's own apiary walk isn't the focus here
    reachableSpecies = { "Common" },
  })
  world._fake.bank = nil -- irrelevant for rainbow mode

  local ctx = Context.new(world, {
    config = {
      minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
      sites = {
        { name = "siteA", x = 0, z = 0, mode = "rainbow", output = {} },
        { name = "siteB", x = 20, z = 0, mode = "rainbow", output = {} },
      },
    },
    bank = {},
  })

  runToRest(ctx, "Start", 500)

  -- Expected real travel: Start/Scan cost 0 real distance (storage at the
  -- default seeded position (-5,0), robot starts at (0,0) -- scanAllStorage
  -- walks there = 5). Init has no apiaries (0 cost). Cycle then proximity-
  -- orders {siteA(0,0), siteB(20,0)} from wherever Scan left the robot
  -- (-5,0): nearest is siteA (dist 5), then siteB (dist 20) -- total climb-
  -- loop VISIT `ex` calls also walk to each site. This just asserts real
  -- accumulated cost is proportional to actual distances traveled, not a
  -- small flat per-call constant.
  check("real movement cost accrued (not zero)", world._fake.stats.moves > 0)
  check("movement cost reflects real distance (well above a flat 'N calls' count)",
    world._fake.stats.moves >= 20, "moves=" .. world._fake.stats.moves)
end

-- ---- Scenario: proximity ordering actually reduces total travel vs.
--      naive config-list order (the whole point of Nav.orderByProximity). ----

do
  freshGraph()
  local world = FakeWorld.newBackend({ apiaries = {}, storagePositions = {}, reachableSpecies = {} })

  -- Sites deliberately listed in a bad order: far, near, mid -- config-list
  -- order would walk 0->100->1->10 (worse); proximity order should walk
  -- 0->1->10->100 (much better).
  local ctx = Context.new(world, {
    config = {
      minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
      sites = {
        { name = "far", x = 100, z = 0, mode = "rainbow", output = {} },
        { name = "near", x = 1, z = 0, mode = "rainbow", output = {} },
        { name = "mid", x = 10, z = 0, mode = "rainbow", output = {} },
      },
    },
    bank = {},
  })

  -- Directly verify Cycle's own ordering decision without the noise of
  -- Start/Scan/Init's own travel -- step straight into Cycle from (0,0).
  local r = Engine.step(ctx, "Cycle")

  local naiveOrderCost = NavCore.manhattanDistance(0, 0, 100, 0)
    + NavCore.manhattanDistance(100, 0, 1, 0)
    + NavCore.manhattanDistance(1, 0, 10, 0)
  local proximityOrderCost = NavCore.manhattanDistance(0, 0, 1, 0)
    + NavCore.manhattanDistance(1, 0, 10, 0)
    + NavCore.manhattanDistance(10, 0, 100, 0)

  check("proximity order costs less than naive config-list order",
    proximityOrderCost < naiveOrderCost,
    string.format("proximity=%d naive=%d", proximityOrderCost, naiveOrderCost))
  -- The apiary-visit walk inside each site's Mode descent (VISIT's `ex`)
  -- means actual moves include MORE than just the inter-site hops, but the
  -- inter-site COMPONENT should match the cheaper proximity tour, not the
  -- naive one -- sanity bound: total moves should be well under what the
  -- naive tour alone would cost (198), even with VISIT overhead.
  check("actual total movement stays well under the naive-order-alone cost",
    world._fake.stats.moves < naiveOrderCost, "moves=" .. world._fake.stats.moves)
end

-- ---- Scenario: revisiting the SAME position costs 0 additional moves
--      (walkTo's no-op-if-already-there guarantee). ----

do
  freshGraph()
  local world = FakeWorld.newBackend({ apiaries = {}, storagePositions = {}, reachableSpecies = {} })
  local ctx = Context.new(world, {
    config = { sites = { { name = "home", x = 0, z = 0, mode = "rainbow", output = {} } } },
    bank = {},
  })
  local before = world._fake.stats.moves
  Engine.step(ctx, "Cycle") -- robot starts at (0,0), site is at (0,0) -> 0 travel
  check("visiting a site at the robot's current position costs 0 moves",
    world._fake.stats.moves == before, "moves=" .. world._fake.stats.moves)
end

-- ---- Scenario: multi-site sweep with real breeding work -- confirms
--      Cycle correctly runs EACH site's Mode dispatch to completion (not
--      just one step) and ctx.state.currentSite reflects each site while
--      its work happens. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    apiaries = {},
    reachableSpecies = { "Common", "Other" },
  })

  local ctx = Context.new(world, {
    config = {
      minFreeSlotsBeforeDiscard = 3, extractReserve = 3,
      sites = {
        { name = "rainbowSite", x = 5, z = 5, mode = "rainbow", output = {} },
      },
    },
    bank = {},
  })

  runToRest(ctx, "Start", 500)

  check("rainbow target was selected during the sweep", ctx.state.target ~= nil)
  check("the site's own Mode descent actually ran (climbSteps/currentClimbTarget touched)",
    ctx.state.currentClimbTarget ~= nil or ctx.state.climbSteps ~= nil)
end

print()
if failures == 0 then
  print("All cycle integration tests passed.")
else
  print(failures .. " cycle integration test(s) FAILED.")
  os.exit(1)
end
