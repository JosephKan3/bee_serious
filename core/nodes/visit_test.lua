--[[
  visit_test.lua — unit tests for core/nodes/visit.lua's WIRING (which node
  runs, which child gets picked) using a minimal STUB world (each method
  just returns a fixed string and optionally mutates ctx.state) — NOT the
  real fake_world.lua. That keeps this a unit test of the graph shape, not
  an integration test of fake_world's own logic (see visit_integration_test.lua
  for that).

  Run: lua core/nodes/visit_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local Visit = require("core.nodes.visit")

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
  }
end

local function freshRegistry()
  Registry.reset()
  -- require() caches modules; visit.lua only calls Registry.define at LOAD
  -- time, so after a reset we must evict it from package.loaded to force
  -- those Registry.define calls to run again against the fresh registry.
  package.loaded["core.nodes.visit"] = nil
  require("core.nodes.visit")
end

-- ---- ex: cargo full routes straight to ins, skipping newb ----

do
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = { cargoSize = 2, cargo = { [1] = { name = "a" }, [2] = { name = "b" } }, config = {} },
  }
  local result = Engine.step(ctx, "ex")
  check("ex with full cargo stops at ex, routes to ins", result.node == "ex" and result.next == "ins",
    "node=" .. tostring(result.node) .. " next=" .. tostring(result.next))
end

-- ---- ex: cargo not full routes to newb ----

do
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = { cargoSize = 4, cargo = { [1] = { name = "a" } }, config = {} },
  }
  local result = Engine.step(ctx, "ex")
  check("ex with room routes to newb", result.next == "newb")
end

-- ---- newb: no honey routes to honey (checked before cargo-full/pressure) ----

do
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      cargoSize = 4, cargo = {},
      honeyCount = 0,
      config = {},
    },
  }
  local result = Engine.step(ctx, "newb")
  check("newb with no honey routes to honey", result.next == "honey")
end

-- ---- newb: cargo full (priority 1) routes to ins ----

do
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      cargoSize = 2, cargo = { [1] = { name = "a" }, [2] = { name = "b" } },
      honeyCount = 5,
      config = {},
    },
  }
  local result = Engine.step(ctx, "newb")
  check("newb with full cargo (honey ok) routes to ins", result.next == "ins")
end

-- ---- newb: working pressured (priority 2) routes to disc ----

do
  freshRegistry()
  local calls = {}
  local cargo = {}
  for i = 1, 8 do cargo[i] = { name = "bee" } end -- 10 size, 8 occupied -> 2 free < default 3
  local ctx = {
    world = stubWorld(calls),
    state = {
      cargoSize = 10, cargo = cargo,
      honeyCount = 5,
      config = { minFreeSlotsBeforeDiscard = 3 },
    },
  }
  local result = Engine.step(ctx, "newb")
  check("newb under pressure (not full, honey ok) routes to disc", result.next == "disc")
end

-- ---- newb: room to spare, honey ok -> rests at newb itself (Gap #1 pop) ----

do
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      cargoSize = 10, cargo = { [1] = { name = "bee" } }, -- 9 free, well above threshold
      honeyCount = 5,
      config = { minFreeSlotsBeforeDiscard = 3 },
    },
  }
  local result = Engine.step(ctx, "newb")
  check("newb with room to spare has no next (pops to caller)", result.next == nil)
  check("newb still ran scanNewBees", calls[#calls] == "newb")
end

-- ---- ins / honey / disc are leaves: step reports no `next` ----

for _, leafName in ipairs({ "ins", "honey", "disc" }) do
  freshRegistry()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { cargoSize = 4, cargo = {}, config = {} } }
  local result = Engine.step(ctx, leafName)
  check(leafName .. " is a leaf (no next)", result.next == nil)
  check(leafName .. " ran its own world call", calls[1] == leafName)
end

-- ---- Visit.runToRest: the shared driver Visit1/Visit2 both call ----

do
  -- Room to spare, honey ok -> ex -> newb -> rests (2 internal steps).
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      cargoSize = 10, cargo = {},
      honeyCount = 5,
      config = { minFreeSlotsBeforeDiscard = 3 },
    },
  }
  local steps = Visit.runToRest(ctx, "ex")
  check("runToRest drives ex then newb (2 steps) when there's room and honey", steps == 2,
    "steps=" .. steps)
  check("runToRest actually ran both world calls in order", calls[1] == "ex" and calls[2] == "newb")
end

do
  -- Cargo full -> ex routes straight to ins -> rests (2 internal steps).
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = { cargoSize = 2, cargo = { [1] = { name = "a" }, [2] = { name = "b" } }, config = {} },
  }
  local steps = Visit.runToRest(ctx, "ex")
  check("runToRest drives ex then ins (2 steps) when cargo starts full", steps == 2, "steps=" .. steps)
  check("runToRest ran ex then ins in order", calls[1] == "ex" and calls[2] == "ins")
end

do
  -- No honey -> ex -> newb -> honey -> rests (3 internal steps).
  freshRegistry()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = { cargoSize = 10, cargo = {}, honeyCount = 0, config = { minFreeSlotsBeforeDiscard = 3 } },
  }
  local steps = Visit.runToRest(ctx, "ex")
  check("runToRest drives ex->newb->honey (3 steps) when out of honey", steps == 3, "steps=" .. steps)
  check("runToRest ran all three world calls in order",
    calls[1] == "ex" and calls[2] == "newb" and calls[3] == "honey")
end

print()
if failures == 0 then
  print("All visit wiring tests passed.")
else
  print(failures .. " visit wiring test(s) FAILED.")
  os.exit(1)
end
