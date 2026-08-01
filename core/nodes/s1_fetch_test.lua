--[[
  s1_fetch_test.lua — unit tests for core/nodes/s1_fetch.lua.

  Run: lua core/nodes/s1_fetch_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Fetch = require("core.nodes.s1_fetch")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- jobParentsResident ----

do
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  local cargoKeys = { ["P:Forest"] = { { pos = "cargo" } }, ["D:Wintry"] = { { pos = "cargo" } } }
  check("resident true when both keys present in cargoKeys", Fetch.jobParentsResident(spec, cargoKeys) == true)
end

do
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  local cargoKeys = { ["P:Forest"] = { { pos = "cargo" } } } -- missing drone
  check("resident false when drone key missing", Fetch.jobParentsResident(spec, cargoKeys) == false)
end

check("resident false for nil spec", Fetch.jobParentsResident(nil, {}) == false)

check("resident false when cargoKeys entirely empty", (function()
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  return Fetch.jobParentsResident(spec, {}) == false
end)())

-- ---- isCargoPressured ----

do
  local ctx = { state = { cargoSize = 10, cargo = {}, config = { extractReserve = 3 } } }
  check("not pressured with plenty of free cargo", Fetch.isCargoPressured(ctx) == false)
end

do
  local cargo = {}
  for i = 1, 8 do cargo[i] = { name = "bee" } end
  local ctx = { state = { cargoSize = 10, cargo = cargo, config = { extractReserve = 3 } } }
  check("pressured when free < extractReserve", Fetch.isCargoPressured(ctx) == true)
end

-- ---- canFetchFree ----

do
  local ctx = {
    state = {
      cargoSize = 10, cargo = {},
      config = { extractReserve = 3 },
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = { ["P:Forest"] = { { pos = "cargo" } }, ["D:Wintry"] = { { pos = "cargo" } } },
    },
  }
  check("canFetchFree true: resident AND not pressured", Fetch.canFetchFree(ctx) == true)
end

do
  local cargo = {}
  for i = 1, 8 do cargo[i] = { name = "bee" } end -- pressured
  local ctx = {
    state = {
      cargoSize = 10, cargo = cargo,
      config = { extractReserve = 3 },
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = { ["P:Forest"] = { { pos = "cargo" } }, ["D:Wintry"] = { { pos = "cargo" } } },
    },
  }
  check("canFetchFree false when pressured even if resident", Fetch.canFetchFree(ctx) == false)
end

do
  local ctx = {
    state = {
      cargoSize = 10, cargo = {},
      config = { extractReserve = 3 },
      currentJobSpec = { pKey = "P:Forest", dKey = "D:Wintry" },
      cargoKeys = {}, -- not resident
    },
  }
  check("canFetchFree false when not resident even if unpressured", Fetch.canFetchFree(ctx) == false)
end

-- ---- pick ----

do
  local slotsByKey = { ["P:Forest"] = { { pos = "working", slot = 1 }, { pos = "cargo", slot = 2 } } }
  local e = Fetch.pick(slotsByKey, "P:Forest", false)
  check("pick prefers cargo over working even if working listed first", e.pos == "cargo")
end

do
  local slotsByKey = { ["P:Forest"] = { { pos = "working", slot = 1 } } }
  local e = Fetch.pick(slotsByKey, "P:Forest", false)
  check("pick returns working when no cargo entry exists", e.pos == "working")
end

do
  local slotsByKey = { ["P:Forest"] = { { pos = "bank", slot = 1 } } }
  check("pick returns nil for a bank-only entry when readsBank=false", Fetch.pick(slotsByKey, "P:Forest", false) == nil)
  local e = Fetch.pick(slotsByKey, "P:Forest", true)
  check("pick returns the bank entry when readsBank=true (grow job)", e.pos == "bank")
end

check("pick returns nil for a missing key", Fetch.pick({}, "P:Nothing", true) == nil)

-- ---- resolveParents ----

do
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  local slotsByKey = {
    ["P:Forest"] = { { pos = "working" } },
    ["D:Wintry"] = { { pos = "working" } },
  }
  local a, b, reason = Fetch.resolveParents(spec, slotsByKey, false)
  check("resolveParents finds both primary keys", a ~= nil and b ~= nil and reason == nil)
end

do
  -- mutate job: primary V/W keys missing, but alt (carrier) keys present.
  local spec = { pKey = "P:Forest", pAltKey = "V:Forest", dKey = "D:Wintry", dAltKey = "W:Wintry" }
  local slotsByKey = {
    ["V:Forest"] = { { pos = "working" } },
    ["W:Wintry"] = { { pos = "working" } },
  }
  local a, b, reason = Fetch.resolveParents(spec, slotsByKey, false)
  check("resolveParents falls back to altKey (carrier) when primary missing", a ~= nil and b ~= nil, tostring(reason))
end

do
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  local a, b, reason = Fetch.resolveParents(spec, {}, false)
  check("resolveParents reports missing princess key", a == nil and reason == "no P:Forest")
end

do
  local spec = { pKey = "P:Forest", dKey = "D:Wintry" }
  local slotsByKey = { ["P:Forest"] = { { pos = "working" } } }
  local a, b, reason = Fetch.resolveParents(spec, slotsByKey, false)
  check("resolveParents reports missing drone key when princess found", a ~= nil and b == nil and reason == "no D:Wintry")
end

check("resolveParents on nil spec reports unknown_job_type", (function()
  local a, b, reason = Fetch.resolveParents(nil, {}, false)
  return a == nil and reason == "unknown_job_type"
end)())

print()
if failures == 0 then
  print("All s1_fetch tests passed.")
else
  print(failures .. " s1_fetch test(s) FAILED.")
  os.exit(1)
end
