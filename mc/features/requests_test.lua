--[[
  requests_test.lua -- the pure parts of the MVP drone requests
  (mc/features/requests.lua plan/ordersFrom, core/nodes/req_core.lua pick).
  Run from the repo root: lua mc/features/requests_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path
local R = require("mc.features.requests")
local RC = require("core.nodes.req_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end
local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end

-- menu: finished banks only (traitmax princess + surplus above the reserve)
local stock = {
  Forest = { princesses = 1, drones = 30 },   -- finished, 14 surplus
  Meadows = { princesses = 1, drones = 16 },  -- exactly the reserve: no surplus
  Marshy = { princesses = 0, drones = 40 },   -- no traitmax princess
}
local p = R.plan({ queue = {} }, stock, 16, {})
check("menu: Forest gets a token", has(p.menuAdd, "Forest"))
check("menu: reserve-only Meadows gets none", not has(p.menuAdd, "Meadows"))
check("menu: princess-less Marshy gets none", not has(p.menuAdd, "Marshy"))
p = R.plan({ queue = {} }, stock, 16, { Forest = true })
check("menu: existing token not re-added", #p.menuAdd == 0)

-- orders: deliver only a full stack ABOVE the reserve (+ the menu token)
p = R.plan({ queue = { { species = "Forest", want = 64 } } }, stock, 16, { Forest = true })
check("short order grows", #p.deliver == 0 and has(p.grow, "Forest"))
stock.Forest.drones = 16 + 64
p = R.plan({ queue = { { species = "Forest", want = 64 } } }, stock, 16, { Forest = true })
check("full stack above reserve delivers", #p.deliver == 1 and p.deliver[1].n == 64 and #p.grow == 0)
p = R.plan({ queue = { { species = "Forest", want = 64 } } }, stock, 16, {})
check("menu token counts against the surplus", #p.deliver == 0 and has(p.menuAdd, "Forest") and has(p.grow, "Forest"))
stock.Forest.drones = 16 + 64 + 10
p = R.plan({ queue = { { species = "Forest", want = 64 }, { species = "Forest", want = 64 } } }, stock, 16, { Forest = true })
check("second order of the same species waits", #p.deliver == 1 and has(p.grow, "Forest") and #p.grow == 1)
p = R.plan({ queue = { { species = "Forest", want = 64 }, { species = "Unusual", want = 64 } } }, stock, 16, { Forest = true })
check("species with no stock still grows (parallel)", has(p.grow, "Unusual"))

-- tokens -> orders
local q = R.ordersFrom({ { species = "Forest", role = "drone" }, { species = "Forest", role = "princess" },
  { species = nil, role = "drone" } }, 64)
check("one order per drone token only", #q == 1 and q[1].species == "Forest" and q[1].want == 64)

-- apiary choice: foundation apiary never; one apiary per species
check("foundation apiary takes no request", RC.pick({ "Forest" }, {}, true) == nil)
check("first free species", RC.pick({ "Forest", "Unusual" }, { Forest = true }, false) == "Unusual")
check("all busy -> nil", RC.pick({ "Forest" }, { Forest = true }, false) == nil)
check("no requests -> nil", RC.pick(nil, {}, false) == nil)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
