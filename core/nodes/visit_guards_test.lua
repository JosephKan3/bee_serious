--[[
  visit_guards_test.lua — unit tests for core/nodes/visit_guards.lua ONLY.
  No engine, no registry, no world — just the pure predicates against a
  hand-built ctx.state.

  Run: lua core/nodes/visit_guards_test.lua
--]]

package.path = "./?.lua;" .. package.path

local G = require("core.nodes.visit_guards")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- cargoOccupied / cargoFreeSlots ----

do
  local ctx = { state = { cargoSize = 4, cargo = { [1] = { name = "bee" }, [3] = { name = "bee" } } } }
  check("cargoOccupied counts non-nil slots only", G.cargoOccupied(ctx) == 2)
  check("cargoFreeSlots = size - occupied", G.cargoFreeSlots(ctx) == 2)
end

do
  local ctx = { state = { cargoSize = 0, cargo = {} } }
  check("cargoFreeSlots handles zero-size cargo", G.cargoFreeSlots(ctx) == 0)
end

-- ---- isCargoFull ----

do
  local ctx = { state = { cargoSize = 2, cargo = { [1] = { name = "a" }, [2] = { name = "b" } } } }
  check("isCargoFull true when free==0", G.isCargoFull(ctx) == true)
end

do
  local ctx = { state = { cargoSize = 2, cargo = { [1] = { name = "a" } } } }
  check("isCargoFull false when room remains", G.isCargoFull(ctx) == false)
end

-- ---- needsHoney ----

do
  local ctx = { state = { honeyCount = 0 } }
  check("needsHoney true when honeyCount is 0", G.needsHoney(ctx) == true)
end

do
  local ctx = { state = { honeyCount = 5 } }
  check("needsHoney false when honeyCount > 0", G.needsHoney(ctx) == false)
end

check("needsHoney true when honeyCount is missing (no crash)", (function()
  local ctx = { state = {} }
  return G.needsHoney(ctx) == true
end)())

-- ---- isWorkingPressured ----

do
  local ctx = { state = { cargoSize = 10, cargo = {}, config = { minFreeSlotsBeforeDiscard = 3 } } }
  -- 10 free, threshold 3 -> not pressured
  check("isWorkingPressured false with plenty of room", G.isWorkingPressured(ctx) == false)
end

do
  local cargo = {}
  for i = 1, 9 do cargo[i] = { name = "bee" } end -- 9 occupied of 10 -> 1 free
  local ctx = { state = { cargoSize = 10, cargo = cargo, config = { minFreeSlotsBeforeDiscard = 3 } } }
  check("isWorkingPressured true when free < threshold", G.isWorkingPressured(ctx) == true)
end

do
  local cargo = {}
  for i = 1, 7 do cargo[i] = { name = "bee" } end -- 7 occupied of 10 -> 3 free == threshold
  local ctx = { state = { cargoSize = 10, cargo = cargo, config = { minFreeSlotsBeforeDiscard = 3 } } }
  check("isWorkingPressured false when free == threshold (strict <)", G.isWorkingPressured(ctx) == false)
end

check("isWorkingPressured defaults threshold to 3 when config missing", (function()
  local cargo = {}
  for i = 1, 8 do cargo[i] = { name = "bee" } end -- 2 free, default threshold 3
  local ctx = { state = { cargoSize = 10, cargo = cargo } }
  return G.isWorkingPressured(ctx) == true
end)())

print()
if failures == 0 then
  print("All visit_guards tests passed.")
else
  print(failures .. " visit_guards test(s) FAILED.")
  os.exit(1)
end
