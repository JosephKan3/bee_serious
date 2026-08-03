--[[
  s2_gather_integration_test.lua — INTEGRATION test: core/nodes/s2_gather_core.lua
  wired into sim/world/fake_world.lua's computeWorkingTrait (q1), driven
  through the full spread loop via Engine.step against the REAL
  fake_world.lua backend. Confirms S2's combine pool is now genuinely
  gathered from real cargo genotypes (closing core/world/interface.md's
  last documented gap), not JUST the hand-seeded world.combinePools table
  every earlier test used.

  Run: lua core/nodes/s2_gather_integration_test.lua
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

local function freshGraph()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.init_scan", "core.nodes.visit", "core.nodes.mode",
                          "core.nodes.s1", "core.nodes.s2" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.init_scan")
  require("core.nodes.visit")
  require("core.nodes.mode")
  require("core.nodes.s1")
  require("core.nodes.s2")
end

local function runToRest(ctx, startName, maxSteps)
  local name = startName
  local lastResult
  for _ = 1, (maxSteps or 30) do
    lastResult = Engine.step(ctx, name)
    if not lastResult.next then break end
    name = lastResult.next
  end
  return lastResult
end

local function genotype(spA, spB, traitVal)
  return {
    species = { active = { name = spA }, inactive = { name = spB } },
    size = { active = traitVal, inactive = traitVal },
  }
end

-- ---- Scenario: with ZERO hand-seeded world.combinePools, a real
--      genotype-carrying cargo stack is still gathered and selected --
--      proves the pool no longer depends on hand-seeding at all. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = {}, -- deliberately empty -- nothing hand-seeded
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  -- A real bred-shaped stack: carries a full raw genotype, exactly what
  -- rawGenotypeToStack now attaches to genuine Enq1/Enq2 offspring.
  local princessStack = {
    name = "forestry:bee_princess", species = "Common", pure = false,
    alleles = { "Common", "Y" }, analyzed = true,
    _genotype = genotype("Common", "Y", "bad"),
  }
  ctx.state.cargo[1] = princessStack
  world._fake.cargo[1] = princessStack

  local result = runToRest(ctx, "Mode", 30)

  check("q1 gathered the real cargo stack into combinePool (no hand-seeding needed)",
    #ctx.state.combinePool >= 1)
  check("gathered entry preserves the real genotype's species alleles",
    ctx.state.combinePool[1].species.active.name == "Common" or ctx.state.combinePool[1].species.inactive.name == "Common")
  check("q2 selected the gathered princess (an X-carrier, xAlleles=1)",
    ctx.state.imprintPrincess ~= nil and ctx.state.imprintPrincess._slot == 1)
end

-- ---- Scenario: hand-seeded pool AND real cargo genotypes are BOTH
--      present -- confirms gathering is ADDITIVE, not a replacement (a
--      test/harness relying on the old hand-seeded-only behavior must
--      keep working exactly as before). ----

do
  freshGraph()
  local seedDrone = { _princess = false, species = { active = "Z", inactive = "W" }, size = { active = "good", inactive = "good" } }
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = { Common = { seedDrone } }, -- hand-seeded donor drone
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  -- Real cargo princess, gathered alongside the hand-seeded drone.
  local princessStack = {
    name = "forestry:bee_princess", species = "Common", pure = false,
    alleles = { "Common", "Y" }, analyzed = true,
    _genotype = genotype("Common", "Y", "bad"),
  }
  ctx.state.cargo[1] = princessStack
  world._fake.cargo[1] = princessStack

  local result = runToRest(ctx, "Mode", 30)

  check("combinePool contains BOTH the hand-seeded drone and the gathered princess",
    #ctx.state.combinePool == 2)
  check("q2 selected the gathered real-cargo princess",
    ctx.state.imprintPrincess ~= nil and ctx.state.imprintPrincess._slot == 1)
  check("q4 (INTRODUCE) selected the hand-seeded donor drone (no carrier has the allele yet)",
    ctx.state.imprintDrone == seedDrone)
  check("real breeding fired: a genuine offspring was bred and deposited",
    world._fake.apiarySlots["0:0"] ~= nil and world._fake.apiarySlots["0:0"].bredOffspring ~= nil)
end

-- ---- Scenario: a plain stack with NO _genotype (e.g. from a job that
--      only tracks species, or an untagged test stack) stays invisible
--      to gathering -- confirms the "no genotype, nothing to gather"
--      contract holds through the real integration path, not just the
--      pure module's own unit tests. ----

do
  freshGraph()
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = {},
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  -- No _genotype field -- an ordinary species-only stack (S1's mutate
  -- path shape, or a raw extracted apiary product).
  local plainStack = { name = "forestry:bee_princess", species = "Common", pure = true, analyzed = true }
  ctx.state.cargo[1] = plainStack
  world._fake.cargo[1] = plainStack

  runToRest(ctx, "Mode", 30)

  check("a genotype-less stack is never gathered into the combine pool", #ctx.state.combinePool == 0)
end

-- ---- Scenario: the loop actually CLOSES -- a real offspring bred by
--      Enq2 (tagged with a genotype by rawGenotypeToStack) is itself
--      gatherable by a LATER q1 pass. Verified directly against the
--      genotype rawGenotypeToStack attaches, without re-running the
--      whole engine a second cycle (Chk2/spreadBanked state would need
--      a full second Sel2 pass to observe this via the graph -- this
--      checks the SAME real contract at the data level instead). ----

do
  freshGraph()
  local Gather = require("core.nodes.s2_gather_core")
  local world = FakeWorld.newBackend({
    reachableSpecies = { "Common" },
    combineTraitOrder = { "size" },
    combineIsGood = function(_, v) return v == "good" end,
    combineSpeciesKey = function(v) return v end,
    combinePools = {
      Common = {
        { _princess = true, species = { active = "Common", inactive = "Y" }, size = { active = "bad", inactive = "bad" } },
        { _princess = false, species = { active = "Z", inactive = "W" }, size = { active = "good", inactive = "good" } },
      },
    },
  })

  local ctx = Context.new(world, {
    cargoSize = world._fake.cargoSize, cargo = {}, honeyCount = 5,
    currentSite = { mode = "traitmax", x = 0, z = 0, output = {} },
    bank = { Common = { purePrincesses = 1, pureDrones = 8 } },
    config = { perfectSpecies = "Common", minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
  })

  runToRest(ctx, "Mode", 30)
  local slot = world._fake.apiarySlots["0:0"]
  check("Enq2 bred a real offspring with a genotype attached",
    slot ~= nil and slot.bredOffspring ~= nil and slot.bredOffspring._genotype ~= nil)

  -- The bred offspring landed in cargo -- confirm gatherFromCargo alone
  -- (the exact function q1 calls) would pick it up on a fresh pass.
  local isPrincessFn = function(stack) return stack.name and stack.name:find("princess") ~= nil end
  local regathered = Gather.gatherFromCargo(ctx.state.cargo, ctx.state.cargoSize, isPrincessFn)
  local foundBred = false
  for _, g in ipairs(regathered) do
    if g._slot and ctx.state.cargo[g._slot] == slot.bredOffspring then foundBred = true end
  end
  check("the real bred offspring is gatherable again on a later pass (loop closes)", foundBred)
end

print()
if failures == 0 then
  print("All S2 gather integration tests passed.")
else
  print(failures .. " S2 gather integration test(s) FAILED.")
  os.exit(1)
end
