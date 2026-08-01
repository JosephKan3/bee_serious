--[[
  s2_test.lua — unit tests for core/nodes/s2.lua's WIRING using a minimal
  STUB world (not real fake_world.lua -- see s2_integration_test.lua for
  that). Confirms Sel2->Visit2->q1->q2->q3->{q4|q5}->Enq2->Chk2->{Cross2|leaf}
  routing.

  Run: lua core/nodes/s2_test.lua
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
    extractInputOutputBees = function(ctx) calls[#calls+1] = "ex"; return "extracted" end,
    depositToStorage = function(ctx) calls[#calls+1] = "ins"; return "deposited" end,
    scanNewBees = function(ctx) calls[#calls+1] = "newb"; return "scanned" end,
    refuelFromHoneyBarrel = function(ctx) calls[#calls+1] = "honey"; return "refueled" end,
    discardSurplus = function(ctx) calls[#calls+1] = "disc"; return "discarded" end,
    selectNextTargetSpecies = function(ctx) calls[#calls+1] = "Sel2"; return "selected" end,
    computeWorkingTrait = function(ctx) calls[#calls+1] = "q1"; return "trait computed" end,
    selectImprintPrincess = function(ctx) calls[#calls+1] = "q2"; return "princess selected" end,
    selectIntroduceDrone = function(ctx) calls[#calls+1] = "q4"; return "introduce drone" end,
    selectHomozygizeDrone = function(ctx) calls[#calls+1] = "q5"; return "homozygize drone" end,
    enqueueBreedingJob = function(ctx) calls[#calls+1] = "Enq2"; return "enqueued" end,
    targetSpeciesBanked = function(ctx) calls[#calls+1] = "Chk2check"; return ctx.state.stubBanked or false end,
    crossbreedPerfectOntoTarget = function(ctx) calls[#calls+1] = "Cross2"; return "crossbred" end,
  }
end

local function freshS2()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.visit", "core.nodes.s2" }) do
    package.loaded[mod] = nil
  end
  require("core.nodes.visit")
  require("core.nodes.s2")
end

local function baseState(extra)
  local s = {
    cargoSize = 10, cargo = {}, honeyCount = 5,
    config = { minFreeSlotsBeforeDiscard = 3 },
    currentSpreadTarget = "Common",
    combinePool = {},
    combineOpts = { target = "Common", traitOrder = {}, isGood = function() return false end, speciesKey = function(v) return v end },
    workingTrait = "size",
  }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- ---- Sel2: no target selected -> rests as a leaf ----

do
  freshS2()
  local calls = {}
  local state = baseState()
  state.currentSpreadTarget = nil -- pairs() skips nil-valued merge keys, so set directly
  local ctx = { world = stubWorld(calls), state = state }
  local r = Engine.step(ctx, "Sel2")
  check("Sel2 rests when no target was selected", r.next == nil)
  check("Sel2 still ran its world call", calls[1] == "Sel2")
end

-- ---- Sel2 -> Visit2 when a target IS selected ----

do
  freshS2()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState() }
  local r = Engine.step(ctx, "Sel2")
  check("Sel2 advances to Visit2 when currentSpreadTarget is set", r.next == "Visit2")
end

-- ---- Visit2: drives a nested VISIT traversal, then always -> q1 ----

do
  freshS2()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState() }
  local r = Engine.step(ctx, "Visit2")
  check("Visit2 ran ex internally", calls[1] == "ex")
  check("Visit2 advances to q1", r.next == "q1")
end

-- ---- q1 -> q2 -> q3 -> q5 (HOMOZYGIZE) when a carrier already has the allele ----

do
  freshS2()
  local calls = {}
  local carrierWithAllele = { _princess = false, species = { active = "Common", inactive = "Y" },
    size = { active = "good", inactive = "bad" } }
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      combinePool = { carrierWithAllele },
      combineOpts = {
        target = "Common", traitOrder = { "size" },
        isGood = function(_, v) return v == "good" end,
        speciesKey = function(v) return v end,
      },
      workingTrait = "size",
    }),
  }
  -- q1 is an action node -- step to it, then continue. q2 is ALSO an
  -- action node, so a step starting AT q2 rests there immediately (an
  -- action node is always a stopping point, even as the start node) --
  -- need one more step from q2's `next` (q3, auto-descended into q5/q4)
  -- to actually reach the drone-selection action node.
  local r1 = Engine.step(ctx, "q1")
  check("q1 computes and advances to q2", r1.node == "q1" and r1.next == "q2")

  local r2 = Engine.step(ctx, r1.next) -- rests at q2 itself
  check("q2 ran and reports q3 as next", r2.node == "q2" and r2.next == "q3")

  local r3 = Engine.step(ctx, r2.next) -- q3 (decision) auto-descends to q5
  check("q2->q3 routes to q5 (homozygize) when a carrier has the allele", r3.node == "q5")
end

-- ---- q1 -> q2 -> q3 -> q4 (INTRODUCE) when no carrier has the allele ----

do
  freshS2()
  local calls = {}
  local carrierNoAllele = { _princess = false, species = { active = "Common", inactive = "Y" },
    size = { active = "bad", inactive = "bad" } }
  local ctx = {
    world = stubWorld(calls),
    state = baseState({
      combinePool = { carrierNoAllele },
      combineOpts = {
        target = "Common", traitOrder = { "size" },
        isGood = function(_, v) return v == "good" end,
        speciesKey = function(v) return v end,
      },
      workingTrait = "size",
    }),
  }
  local r1 = Engine.step(ctx, "q1")
  local r2 = Engine.step(ctx, r1.next) -- rests at q2
  local r3 = Engine.step(ctx, r2.next) -- q3 auto-descends to q4
  check("q2->q3 routes to q4 (introduce) when no carrier has the allele yet", r3.node == "q4")
end

-- ---- q1: already-done pool short-circuits straight to Enq2 (skips q2/q3) ----

do
  freshS2()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = baseState({ workingTrait = "size" }), -- baseState pre-seeds workingTrait; q1 stub doesn't touch it
  }
  ctx.world.computeWorkingTrait = function(c) calls[#calls+1] = "q1"; c.state.workingTrait = nil; return "done" end
  local r = Engine.step(ctx, "q1")
  check("q1 with a done pool reports Enq2 as next (skips q2/q3)", r.node == "q1" and r.next == "Enq2")
  check("q2/q3/q4/q5 never ran (only q1 in the call trace)", #calls == 1 and calls[1] == "q1")
end

-- ---- q4/q5 -> Enq2 -> Chk2 -> leaf when not banked, -> Cross2 when banked ----

do
  freshS2()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState({ stubBanked = false }) }
  local r1 = Engine.step(ctx, "Enq2")
  check("Enq2 calls ctx.world.enqueueBreedingJob", calls[1] == "Enq2")
  check("Enq2 advances to Chk2", r1.next == "Chk2")

  local r2 = Engine.step(ctx, r1.next)
  check("Chk2 rests (leaf) when target not yet banked", r2.next == nil)
end

do
  freshS2()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = baseState({ stubBanked = true }) }
  Engine.step(ctx, "Enq2")
  local r = Engine.step(ctx, "Chk2")
  check("Chk2 routes to Cross2 when target is banked", r.node == "Cross2")
  check("Cross2 is a leaf (no next)", r.next == nil)
end

print()
if failures == 0 then
  print("All S2 wiring tests passed.")
else
  print(failures .. " S2 wiring test(s) FAILED.")
  os.exit(1)
end
