--[[
  cycle_test.lua — unit tests for core/nodes/cycle.lua's WIRING using a
  minimal stub world (not real fake_world.lua -- see cycle_integration_test.lua
  for that). Confirms proximity ordering is actually used, every site gets
  a full Mode descent, post-sweep bookkeeping runs once (not per site),
  and restock only fires when a starvation signal was actually seen.

  Run: lua core/nodes/cycle_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Registry = require("core.engine.registry")
local Engine = require("core.engine.engine")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local function stubWorld(calls, opts)
  opts = opts or {}
  return {
    getNavPosition = function(ctx) return { x = 0, z = 0 } end,
    -- Mode stub: records which site it ran for, reports a status (for
    -- starvation-signal testing), and is itself a LEAF (no children) so
    -- runSiteToRest's loop terminates after exactly one step per site.
    rainbowCollect = function(ctx) calls[#calls+1] = "visit:" .. ctx.state.currentSite.name; return opts.status or "ok" end,
    consolidateCargo = function(ctx) calls[#calls+1] = "consolidate"; return "consolidated 0" end,
    restockFromStorage = function(ctx) calls[#calls+1] = "restock"; return "restocked 2" end,
    needCharge = function(ctx) calls[#calls+1] = "needCharge_check"; return opts.needCharge or false end,
    chargeAtHome = function(ctx) calls[#calls+1] = "chargeAtHome"; return "charged" end,
  }
end

local function freshCycle()
  Registry.reset()
  for _, mod in ipairs({ "core.nodes.mode_guards", "core.nodes.mode", "core.nodes.cycle" }) do
    package.loaded[mod] = nil
  end
  -- Minimal Mode registration for this test: a single leaf-action node
  -- that runs one stub call and rests immediately (no need to pull in
  -- the whole real mode.lua/T11/R9/etc. graph for a wiring test of Cycle
  -- itself -- that dispatch logic already has its own test files).
  Registry.define({
    name = "Mode",
    run = function(ctx) return ctx.world.rainbowCollect(ctx) end,
  })
  package.loaded["core.nodes.cycle"] = nil
  require("core.nodes.cycle")
end

-- ---- Cycle visits every configured site, in proximity order ----

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      config = {
        sites = {
          { name = "far", x = 100, z = 100, mode = "rainbow" },
          { name = "near", x = 1, z = 1, mode = "rainbow" },
        },
      },
    },
  }
  local r = Engine.step(ctx, "Cycle")
  check("Cycle is a leaf (no next)", r.next == nil)
  check("visited the near site before the far site (proximity order)",
    calls[1] == "visit:near" and calls[2] == "visit:far",
    table.concat(calls, ","))
end

-- ---- Post-sweep bookkeeping runs exactly ONCE, after all sites, not per site ----

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls),
    state = {
      config = {
        sites = {
          { name = "a", x = 1, z = 0, mode = "rainbow" },
          { name = "b", x = 2, z = 0, mode = "rainbow" },
          { name = "c", x = 3, z = 0, mode = "rainbow" },
        },
      },
    },
  }
  Engine.step(ctx, "Cycle")

  local consolidateCount = 0
  for _, c in ipairs(calls) do if c == "consolidate" then consolidateCount = consolidateCount + 1 end end
  check("consolidateCargo ran exactly once for 3 sites (not 3 times)", consolidateCount == 1,
    "count=" .. consolidateCount)
  check("consolidate happened AFTER all 3 site visits", calls[4] == "consolidate", table.concat(calls, ","))
end

-- ---- restockFromStorage only runs when a starvation signal was seen ----

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls, { status = "ok" }), -- no starvation signal
    state = { config = { sites = { { name = "a", x = 0, z = 0, mode = "rainbow" } } } },
  }
  Engine.step(ctx, "Cycle")
  local ranRestock = false
  for _, c in ipairs(calls) do if c == "restock" then ranRestock = true end end
  check("restockFromStorage skipped when no starvation signal", ranRestock == false)
end

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls, { status = "fetch_failed: no D:Wintry" }), -- starvation signal
    state = { config = { sites = { { name = "a", x = 0, z = 0, mode = "rainbow" } } } },
  }
  Engine.step(ctx, "Cycle")
  local ranRestock = false
  for _, c in ipairs(calls) do if c == "restock" then ranRestock = true end end
  check("restockFromStorage runs when a starvation signal was seen", ranRestock == true)
end

-- ---- chargeAtHome only runs when needCharge is true ----

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls, { needCharge = false }),
    state = { config = { sites = { { name = "a", x = 0, z = 0, mode = "rainbow" } } } },
  }
  Engine.step(ctx, "Cycle")
  local ranCharge = false
  for _, c in ipairs(calls) do if c == "chargeAtHome" then ranCharge = true end end
  check("chargeAtHome skipped when needCharge is false", ranCharge == false)
end

do
  freshCycle()
  local calls = {}
  local ctx = {
    world = stubWorld(calls, { needCharge = true }),
    state = { config = { sites = { { name = "a", x = 0, z = 0, mode = "rainbow" } } } },
  }
  Engine.step(ctx, "Cycle")
  local ranCharge = false
  for _, c in ipairs(calls) do if c == "chargeAtHome" then ranCharge = true end end
  check("chargeAtHome runs when needCharge is true", ranCharge == true)
end

-- ---- Cycle sets ctx.state.currentSite for each site's Mode dispatch ----

do
  freshCycle()
  local calls = {}
  local seenSites = {}
  local ctx = {
    world = {
      getNavPosition = function(ctx) return { x = 0, z = 0 } end,
      rainbowCollect = function(ctx) seenSites[#seenSites+1] = ctx.state.currentSite.name; return "ok" end,
      consolidateCargo = function(ctx) return "ok" end,
      restockFromStorage = function(ctx) return "ok" end,
      needCharge = function(ctx) return false end,
      chargeAtHome = function(ctx) return "ok" end,
    },
    state = {
      config = { sites = {
        { name = "site1", x = 0, z = 5, mode = "rainbow" },
        { name = "site2", x = 0, z = 10, mode = "rainbow" },
      } },
    },
  }
  Engine.step(ctx, "Cycle")
  check("currentSite was set to each site in turn", seenSites[1] == "site1" and seenSites[2] == "site2",
    table.concat(seenSites, ","))
end

-- ---- No sites configured -> reports clearly, no crash ----

do
  freshCycle()
  local calls = {}
  local ctx = { world = stubWorld(calls), state = { config = { sites = {} } } }
  local r = Engine.step(ctx, "Cycle")
  check("no sites configured reports cycle_no_sites_configured", r.status == "cycle_no_sites_configured")
end

print()
if failures == 0 then
  print("All cycle wiring tests passed.")
else
  print(failures .. " cycle wiring test(s) FAILED.")
  os.exit(1)
end
