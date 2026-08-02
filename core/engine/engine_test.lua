--[[
  engine_test.lua -- unit tests for the node-graph engine (registry.lua +
  engine.lua), independent of any real node/world. Registers a few tiny
  synthetic nodes to prove the mechanics documented in registry.lua's and
  engine.lua's headers: priority-first-match, decision auto-descent,
  action-node stopping, and leaf/no-match resting.

  Run: lua core/engine/engine_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")
local G = require("core.engine.guards")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- Registry basics ----

Registry.reset()

check("define requires a name", (function()
  local ok = pcall(Registry.define, { run = function() end })
  return not ok
end)())

check("define requires run or children", (function()
  local ok = pcall(Registry.define, { name = "Empty" })
  return not ok
end)())

Registry.define({ name = "Dup", run = function() end })
check("define rejects duplicate name", (function()
  local ok = pcall(Registry.define, { name = "Dup", run = function() end })
  return not ok
end)())

Registry.reset()

-- ---- Engine.decide: priority-first-match across a decision chain ----

Registry.define({
  name = "Root",
  children = {
    { to = "BranchA", guard = G.eq("state.x", 1) },
    { to = "BranchB", guard = G.always }, -- catch-all, lower priority
  },
})
Registry.define({ name = "BranchA", run = function() return "A ran" end })
Registry.define({ name = "BranchB", run = function() return "B ran" end })

do
  local ctx = { state = { x = 1 } }
  local path, node = Engine.decide(ctx, "Root")
  check("decide takes first matching guard (BranchA)", node.name == "BranchA",
    "got " .. tostring(node.name))
  check("decide path includes Root then BranchA",
    path[1] == "Root" and path[2] == "BranchA", table.concat(path, ","))
end

do
  local ctx = { state = { x = 2 } }
  local _, node = Engine.decide(ctx, "Root")
  check("decide falls through to catch-all (BranchB)", node.name == "BranchB",
    "got " .. tostring(node.name))
end

-- ---- Engine.decide: auto-descends through a CHAIN of pure decisions ----

Registry.define({
  name = "D1",
  children = { { to = "D2", guard = G.always } },
})
Registry.define({
  name = "D2",
  children = { { to = "ActionLeaf", guard = G.always } },
})
Registry.define({ name = "ActionLeaf", run = function() return "leaf ran" end })

do
  local ctx = { state = {} }
  local path, node = Engine.decide(ctx, "D1")
  check("decide auto-descends D1->D2->ActionLeaf",
    path[1] == "D1" and path[2] == "D2" and path[3] == "ActionLeaf",
    table.concat(path, ","))
  check("decide stops AT the action node without running it", node.name == "ActionLeaf")
end

-- ---- Engine.decide: resting leaf when no child guard matches ----

Registry.define({
  name = "Picky",
  children = { { to = "BranchA", guard = G.eq("state.never", "matches") } },
})

do
  local ctx = { state = {} }
  local path, node = Engine.decide(ctx, "Picky")
  check("decide rests at a decision node with no matching guard", node.name == "Picky")
  check("decide's path for a resting leaf is just itself", #path == 1 and path[1] == "Picky")
end

-- ---- Engine.decide: unregistered node errors loudly ----

check("decide errors on an unregistered node", (function()
  local ok = pcall(Engine.decide, { state = {} }, "DoesNotExist")
  return not ok
end)())

-- ---- Engine.decide: cycle guard (MAX_DEPTH) ----

Registry.define({ name = "CycleA", children = { { to = "CycleB", guard = G.always } } })
Registry.define({ name = "CycleB", children = { { to = "CycleA", guard = G.always } } })

check("decide errors instead of looping forever on a children cycle", (function()
  local ok = pcall(Engine.decide, { state = {} }, "CycleA")
  return not ok
end)())

-- ---- Engine.step: runs the resting action node exactly once, reports `next` ----

Registry.define({
  name = "Runner",
  run = function(ctx) ctx.state.ran = (ctx.state.ran or 0) + 1; return "ok" end,
  children = { { to = "AfterRunner", guard = G.always } },
})
Registry.define({ name = "AfterRunner", children = {} })

do
  local ctx = { state = {} }
  local result = Engine.step(ctx, "Runner")
  check("step runs the action node's run()", ctx.state.ran == 1)
  check("step reports the status run() returned", result.status == "ok")
  check("step reports next via the action node's OWN children",
    result.next == "AfterRunner")

  local result2 = Engine.step(ctx, result.next)
  check("step on a childless decision leaf runs nothing", result2.status == nil)
  check("step reports no next past a childless leaf", result2.next == nil)
end

-- ---- Engine.step: guard reading ctx.state AFTER run() mutated it ----

Registry.reset()
Registry.define({
  name = "Toggle",
  run = function(ctx) ctx.state.done = true; return "toggled" end,
  children = {
    { to = "AfterToggle", guard = G.eq("state.done", true) },
  },
})
Registry.define({ name = "AfterToggle", children = {} })

do
  local ctx = { state = {} }
  local result = Engine.step(ctx, "Toggle")
  check("step's next-guard sees state mutated by THIS step's run()",
    result.next == "AfterToggle")
end

-- ---- Engine.onStep hook ----

do
  local calls = {}
  Engine.onStep = function(result) calls[#calls + 1] = result.node end
  local ctx = { state = {} }
  Engine.step(ctx, "Toggle")
  check("Engine.onStep fires once per M.step call", #calls == 1 and calls[1] == "Toggle")
  Engine.onStep = nil
end

do
  -- Simulates a node whose OWN run() drives a nested Engine.step loop
  -- (Visit1/Visit2/Cycle's real pattern) -- onStep must fire for those
  -- inner calls too, not just the outer one.
  Registry.define({ name = "Inner", run = function(ctx) return "inner ran" end })
  Registry.define({
    name = "Outer",
    run = function(ctx) Engine.step(ctx, "Inner"); return "outer ran" end,
  })
  local calls = {}
  Engine.onStep = function(result) calls[#calls + 1] = result.node end
  Engine.step({ state = {} }, "Outer")
  check("Engine.onStep fires for nested Engine.step calls made from inside a run()",
    #calls == 2 and calls[1] == "Inner" and calls[2] == "Outer",
    table.concat(calls, ","))
  Engine.onStep = nil
end

check("Engine.onStep defaults to nil (no behavior change for existing callers)", Engine.onStep == nil)

print()
if failures == 0 then
  print("All engine tests passed.")
else
  print(failures .. " engine test(s) FAILED.")
  os.exit(1)
end
