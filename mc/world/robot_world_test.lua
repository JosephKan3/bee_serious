--[[
  robot_world_test.lua — off-hardware checks for mc/world/robot_world.lua.
  Drives the REAL core/ engine (Start -> Scan -> Init, then the VISIT
  subgraph) against robot_world wired to fake legacy/nav/inventory
  objects, so wiring and ctx.state shapes are verified before any in-game
  run.

  Run: lua mc/world/robot_world_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Engine = require("core.engine.engine")
local Context = require("core.state.context")
require("core.nodes.init_scan")
local Visit = require("core.nodes.visit")
local RW = require("mc.world.robot_world")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---------------------------------------------------------------- fakes
local SIZE = 8
local inv = {}
local function bee(sp, role)
  return { name = "Forestry:bee" .. role .. "GE", size = 1, label = sp,
           individual = { displayName = sp, isAnalyzed = false } }
end

local calls = {}
local function rec(k) calls[k] = (calls[k] or 0) + 1 end

local fakeLegacy = {
  scanStorageCensus = function() rec("scan"); return { Forest = { P = 1, D = 64 } }, {}, {} end,
  harvestSite = function(_, site)
    rec("harvest:" .. site.name)
    -- site1 yields two offspring into the first free slots, ONCE (the
    -- first harvest); later harvests find the apiary empty
    if site.name == "site1" and calls["harvest:site1"] == 1 then
      local put = 0
      for s = 2, SIZE do
        if not inv[s] and put < 2 then inv[s] = bee("Common", put == 0 and "Princess" or "Drone"); put = put + 1 end
      end
      return put
    end
    return 0
  end,
  analyzeWorkingSlots = function()
    rec("analyze")
    local n = 0
    for s, st in pairs(inv) do
      if s ~= 1 and st.individual and not st.individual.isAnalyzed then
        st.individual.isAnalyzed = true; n = n + 1
        inv[1].size = inv[1].size - 1
      end
    end
    return n
  end,
  restockHoney = function() rec("restockHoney"); inv[1] = { name = "Forestry:honeydew", size = 64 }; return true end,
  offloadSurplus = function() rec("offload"); return 0 end,
  consolidateCargo = function() return 0 end,
  restockFromStorage = function() return 0 end,
}
local fakeNav = {
  pos = { x = 0, z = 0 },
  getPos = function() return { x = 0, z = 0 } end,
  needCharge = function() return false end,
  chargeAtHome = function() return true end,
}
local fakeIc = { getStackInInternalSlot = function(slot) return inv[slot] end }
local fakeRobot = { inventorySize = function() return SIZE end }
local config = {
  honeySlot = 1,
  sites = { { name = "site1", x = 2, z = 2, mode = "traitmax" },
            { name = "site2", x = 4, z = 1, mode = "traitmax" } },
}

-- ---------------------------------------------------------------- run
inv[1] = { name = "Forestry:honeydew", size = 3 }
local world = RW.new({ legacy = fakeLegacy, nav = fakeNav, config = config,
                       ic = fakeIc, robotLib = fakeRobot })
local ctx = Context.new(world, { config = {} })

local trace = {}
Engine.onStep = function(r) trace[#trace + 1] = r.node .. "=" .. tostring(r.status) end

local name = "Start"
while name and name ~= "Cycle" do name = Engine.step(ctx, name).next end
check("Start->Scan->Init chain stops at Cycle", name == "Cycle", tostring(name))
check("initializeInventory read honey from honeySlot", trace[1] == "Start=cargo_read:0/8_honey:3", trace[1])
check("honey slot is excluded from cargoSize", ctx.state.cargoSize == SIZE - 1)
check("scanAllStorage stored the legacy census", ctx.state.storage.census.Forest.D == 64)
check("Init harvested every site (site1 had offspring: one more pass until empty)", calls["harvest:site1"] == 2 and calls["harvest:site2"] == 1)
check("Init refreshed cargo after harvesting (2 bees)", (function()
  local n = 0; for _ in pairs(ctx.state.cargo) do n = n + 1 end; return n == 2 end)())

-- VISIT on site1: ex harvests (nothing new), newb analyzes the 2 bees
ctx.state.currentSite = config.sites[1]
local steps = Visit.runToRest(ctx, "ex")
check("VISIT ran ex then newb then rested", steps == 2, "steps=" .. steps)
check("scanNewBees analyzed both offspring", calls.analyze == 1 and trace[#trace] == "newb=analyzed:2", trace[#trace])
check("honey was consumed by analysis", ctx.state.honeyCount == 1, tostring(ctx.state.honeyCount))

-- VISIT again with honey exhausted: newb's needsHoney guard -> honey refuel
inv[1].size = 0
inv[1] = nil
ctx.state.currentSite = config.sites[2]
Visit.runToRest(ctx, "ex")
check("empty honey routes newb -> honey (refuelFromHoneyBarrel)", calls.restockHoney == 1)
check("honeyCount refreshed after restock", ctx.state.honeyCount == 64)

-- stubs never touch the world
local before = calls.offload
check("unported rainbow stub is a no-op with an mc_todo status",
  world.rainbowCollect(ctx) == "mc_todo:rainbowCollect" and ctx.state.mcTodo.rainbowCollect == 1
  and calls.offload == before)
check("enqueue with no job is a safe no-op", world.enqueueBreedingJob(ctx) == "no_job")
check("discardSurplus is OFF unless config.discardJunkDrones (never trashes by default)",
  world.discardSurplus(ctx):find("off", 1, true) ~= nil)

Engine.onStep = nil
print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
