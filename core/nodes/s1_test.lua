--[[
  s1_test.lua — unit tests for core/nodes/s1.lua's WIRING using a minimal
  STUB world (not the real fake_world.lua -- see s1_integration_test.lua
  for that). Confirms c0->c2->c3/c4->spec->dir->rescheck->fetch routing for
  each job-type family, and that Visit1 correctly drives a nested VISIT
  sub-traversal.

  Run: lua core/nodes/s1_test.lua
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
    -- VISIT stubs (Visit1 drives these via a nested Engine.step loop)
    extractInputOutputBees = function(ctx) calls[#calls+1] = "ex"; return "extracted" end,
    depositToStorage = function(ctx) calls[#calls+1] = "ins"; return "deposited" end,
    scanNewBees = function(ctx) calls[#calls+1] = "newb"; return "scanned" end,
    refuelFromHoneyBarrel = function(ctx) calls[#calls+1] = "honey"; return "refueled" end,
    discardSurplus = function(ctx) calls[#calls+1] = "disc"; return "discarded" end,
    -- S1 stubs
    buildSchedulerState = function(ctx) calls[#calls+1] = "c0"; return "state built" end,
    fetchJobParents = function(ctx) calls[#calls+1] = "fetchTrip"; ctx.state.parentsReady = true; return "fetched" end,
    enqueueBreedingJob = function(ctx) calls[#calls+1] = "Enq1"; return "enqueued" end,
    targetSpeciesMetBankingReq = function(ctx) calls[#calls+1] = "Chk1check"; return ctx.state.stubMet or false end,
    buildPerfectBeeBank = function(ctx) calls[#calls+1] = "Bank"; return "banked" end,
    -- Reach stub (S1's Bank leads here eventually)
    getAllReachableSpecies = function(ctx) calls[#calls+1] = "Reach"; return "reached" end,
  }
end

local function freshS1()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.visit", "core.nodes.s1" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.visit")
  require("core.nodes.s1")
end

local function baseState(extra)
  local s = {
    cargoSize = 10, cargo = {}, honeyCount = 5,
    config = { minFreeSlotsBeforeDiscard = 3, extractReserve = 3 },
    currentClimbTarget = "Noble",
  }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- ---- Visit1: drives a nested VISIT traversal, then always -> c0 ----

do
  freshS1()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState() }
  local result = Engine.step(ctx, "Visit1")
  check("Visit1 ran ex internally", calls[1] == "ex")
  check("Visit1 advances to c0", result.next == "c0")
end

-- ---- c2: target already reached -> cDone -> spec (nil spec) -> Enq1 ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({ s1 = { banks = { Noble = { purePrincesses = 1, pureDrones = 0 } }, target = "Noble" } }),
  }
  local r1 = Engine.step(ctx, "c0")
  check("c0 runs buildSchedulerState then advances to c2", calls[#calls] == "c0" and r1.next == "c2")

  local r2 = Engine.step(ctx, r1.next)
  check("c2 with target reached -> cDone", r2.node == "cDone")
  check("cDone sets job=done", ctx.state.currentJob.type == "done")
  check("cDone advances to spec", r2.next == "spec")

  local r3 = Engine.step(ctx, r2.next)
  check("spec with a done job produces nil spec", ctx.state.currentJobSpec == nil)
  check("spec routes done straight to Enq1 (no dir/rescheck/fetch)", r3.next == "Enq1")
end

-- ---- c3: base below reserve + carrier -> convert -> spec -> dir -> rescheck ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      s1 = {
        banks = { Forest = { purePrincesses = 0, pureDrones = 5 } },
        convertible = { Forest = 2 },
        convertibleDrones = {},
        steps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
        baseSpecies = { Forest = true },
        target = "Noble",
        minPrincesses = 1, minDrones = 8,
      },
    }),
  }
  Engine.step(ctx, "c0")
  -- c2 is a pure decision node -- Engine.step auto-descends THROUGH it and
  -- stops at the next ACTION node reached in the same decide() call, which
  -- is c3 (c2 itself is never the resting node when its guard matches).
  local r2 = Engine.step(ctx, "c2")
  check("c2 with target NOT reached auto-descends to c3 (rests there)", r2.node == "c3")
  check("c3 computes a convert job for the under-reserve base", ctx.state.s1BaseJob.type == "convert")
  check("c3 advances to c3Route", r2.next == "c3Route")

  local r4 = Engine.step(ctx, r2.next)
  check("c3Route sends a convert job to cConv", r4.node == "cConv")
  check("cConv sets currentJob = the base job", ctx.state.currentJob.type == "convert")

  local r5 = Engine.step(ctx, r4.next) -- spec
  check("spec produces a real spec for convert", ctx.state.currentJobSpec ~= nil)
  check("spec with a real job routes to dir", r5.next == "dir")

  local r6 = Engine.step(ctx, r5.next) -- dir
  check("dir computed a direction", ctx.state.currentJobDirection ~= nil)
  check("dir advances to rescheck", r6.next == "rescheck")
end

-- ---- c3Route: blocked base -> cBlock ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      s1 = {
        banks = { Forest = { purePrincesses = 0, pureDrones = 0 } },
        convertible = {}, convertibleDrones = {},
        steps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
        baseSpecies = { Forest = true },
        target = "Noble", minPrincesses = 1, minDrones = 8,
      },
    }),
  }
  Engine.step(ctx, "c0")
  local r = Engine.step(ctx, "c2") -- rests at c3 (action node)
  local r2 = Engine.step(ctx, r.next) -- c3Route -> cBlock (both rest at cBlock)
  check("c3Route sends a blocked base job to cBlock", r2.node == "cBlock")
  check("cBlock preserves the need string", ctx.state.currentJob.need ~= nil)
end

-- ---- c3Route: bases satisfied -> c4 (Phase 2) ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      s1 = {
        banks = { Forest = { purePrincesses = 3, pureDrones = 12 }, Wintry = { purePrincesses = 3, pureDrones = 12 },
                  Common = { purePrincesses = 0, pureDrones = 0 } },
        convertible = {}, convertibleDrones = {},
        steps = { { result = "Common", princess = "Forest", drone = "Wintry" } },
        baseSpecies = { Forest = true, Wintry = true },
        target = "Noble", minPrincesses = 1, minDrones = 8,
      },
    }),
  }
  Engine.step(ctx, "c0")
  local r = Engine.step(ctx, "c2") -- auto-descends through c2 into c3
  check("c3 finds bases satisfied (nil base job)", ctx.state.s1BaseJob == nil)

  local r2 = Engine.step(ctx, r.next) -- c3Route -> c4 (both action, rests at c4)
  check("c3Route sends satisfied bases to c4", r2.node == "c4")
  check("c4 produces a mutate job for the unmet Common step",
    ctx.state.currentJob.type == "mutate" and ctx.state.currentJob.result == "Common")
  check("c4 advances to spec", r2.next == "spec")
end

-- ---- rescheck -> fetchFree when resident and not pressured ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = { ["P:Forest"] = { { pos = "cargo" } }, ["D:Wintry"] = { { pos = "cargo" } } },
    }),
  }
  local r = Engine.step(ctx, "rescheck")
  check("rescheck routes to fetchFree when resident+unpressured", r.node == "fetchFree")
  check("fetchFree sets parentsReady", ctx.state.parentsReady == true)
  check("fetchFree advances to Enq1", r.next == "Enq1")
end

-- ---- rescheck -> fetchTrip when NOT resident ----

do
  freshS1()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = {},
    }),
  }
  local r = Engine.step(ctx, "rescheck")
  check("rescheck routes to fetchTrip when not resident", r.node == "fetchTrip")
  check("fetchTrip calls ctx.world.fetchJobParents", calls[#calls] == "fetchTrip")
  check("fetchTrip advances to Enq1", r.next == "Enq1")
end

-- ---- rescheck -> fetchTrip when resident but pressured ----

do
  freshS1()
  local calls = {}
  local cargo = {}
  for i = 1, 8 do cargo[i] = { name = "bee" } end -- 10 size, 8 occupied -> 2 free < extractReserve 3
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      cargoSize = 10, cargo = cargo,
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = { ["P:Forest"] = { { pos = "cargo" } }, ["D:Wintry"] = { { pos = "cargo" } } },
    }),
  }
  local r = Engine.step(ctx, "rescheck")
  check("rescheck routes to fetchTrip when pressured even if resident", r.node == "fetchTrip")
end

-- ---- Enq1 -> Chk1 -> leaf when not met, -> Bank -> Reach when met ----

do
  freshS1()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState({ stubMet = false }) }
  local r1 = Engine.step(ctx, "Enq1")
  check("Enq1 calls ctx.world.enqueueBreedingJob", calls[1] == "Enq1")
  check("Enq1 advances to Chk1", r1.next == "Chk1")

  local r2 = Engine.step(ctx, r1.next)
  check("Chk1 rests (leaf) when banking req not met", r2.next == nil)
end

do
  freshS1()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState({ stubMet = true }) }
  Engine.step(ctx, "Enq1")
  local r = Engine.step(ctx, "Chk1")
  check("Chk1 routes to Bank when banking req met", r.node == "Bank")
  check("Bank advances to Reach", r.next == "Reach")
end

print()
if failures == 0 then
  print("All S1 wiring tests passed.")
else
  print(failures .. " S1 wiring test(s) FAILED.")
  os.exit(1)
end
