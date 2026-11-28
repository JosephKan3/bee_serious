--[[
  mc/run.lua — run the core/ node graph on the REAL robot, against
  mc/world/robot_world.lua (legacy hardware functions underneath).

  Deployed into the robot's home by tools/world/deploy_mc.py alongside the
  legacy program (which it reuses for hardware I/O). Run from /home:

      mc/run            -- probe: Start -> Scan -> Init, then the VISIT
                           subgraph once per site, then fly home. NO breeding,
                           NO discards (those world methods are still stubs).

  Writes:
      mc_run.log    -- every print + one "[step]" line per engine step
                       (node path -> next : status), for diffing against a
                       dumpstate snapshot and against sim/run.lua's trace
      mc_state.txt  -- serialized summary of ctx.state at the end
--]]

package.path = "/home/?.lua;" .. package.path

-- tee print() into mc_run.log (same idea as legacy bee_keeper_manager_run)
local logFile = io.open("/home/mc_run.log", "a")
local realPrint = print
_G.print = function(...)
  realPrint(...)
  if logFile then
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    logFile:write(table.concat(parts, "\t"), "\n")
    logFile:flush()
  end
end

local function main()
  print(string.format("===== mc/run started %s =====", tostring(os.time())))
  local component = require("component")
  local serialization = require("serialization")
  local robotLib = require("robot")

  local Engine = require("core.engine.engine")
  local Context = require("core.state.context")
  require("core.nodes.init_scan")
  local Visit = require("core.nodes.visit")
  local RobotWorld = require("mc.world.robot_world")

  local L = require("bee_keeper_manager")
  local Nav = require("bee_keeper_nav")
  local config = require("bee_keeper_manager_config")

  -- same config resolution as legacy bee_keeper_manager_run, minus the
  -- interactive Setup.run prompt (sites come straight from the saved scan)
  local f = assert(io.open("/home/bee_keeper_sites.dat", "r"),
    "no bee_keeper_sites.dat -- run the legacy setup scan once first")
  local saved = serialization.unserialize(f:read("*a"))
  f:close()
  config.sites = L.loadSites(saved.sites, config.siteOverrides)
  config.storagePositions = config.storagePositions or saved.storagePositions
  config.bankStoragePositions = config.bankStoragePositions or saved.bankStoragePositions
  config.storagePos = config.storagePos or saved.storagePos
  config.honeyStoragePos = config.honeyStoragePos or saved.honeyStoragePos
  config.trashPos = config.trashPos or saved.trashPos
  config.workingSlots = L.resolveWorkingSlots(config)
  print(string.format("sites=%d storages=%d honey=%s trash=%s",
    #config.sites, #(config.storagePositions or {}),
    tostring(config.honeyStoragePos and (config.honeyStoragePos.x .. "," .. config.honeyStoragePos.z)),
    tostring(config.trashPos and (config.trashPos.x .. "," .. config.trashPos.z))))

  -- the robot MUST start on its charger facing the way it faced during the
  -- setup scan (west, for the test pen): Nav is pure dead reckoning
  Nav.setHome(nil)

  local world = RobotWorld.new({
    legacy = L, nav = Nav, config = config,
    ic = component.inventory_controller, robotLib = robotLib,
  })
  local ctx = Context.new(world, { config = { chargeThreshold = config.chargeThreshold } })

  Engine.onStep = function(r)
    print(string.format("[step] %s -> %s : %s",
      table.concat(r.path, ">"), tostring(r.next), tostring(r.status)))
  end

  -- Start -> Scan -> Init (Init's own "next" is Cycle, which is not run yet)
  local name = "Start"
  while name and name ~= "Cycle" do
    name = Engine.step(ctx, name).next
  end

  -- one VISIT per site (what Visit1/Visit2 do inside S1/S2)
  for _, site in ipairs(config.sites) do
    ctx.state.currentSite = site
    print(string.format("-- VISIT %s (%d,%d) mode=%s", tostring(site.name), site.x, site.z,
      tostring(site.mode)))
    Visit.runToRest(ctx, "ex")
  end

  local ok, reason = Nav.gotoHome()
  print("returned home: " .. tostring(ok) .. " " .. tostring(reason or ""))

  -- end-of-run summary (kept small: no full genomes)
  local cargo = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    local sp = st.individual and st.individual.displayName or st.label
    cargo[#cargo + 1] = string.format("s%d:%s x%d", slot, tostring(sp), st.size or 0)
  end
  table.sort(cargo)
  local summary = {
    cargoSize = ctx.state.cargoSize, honeyCount = ctx.state.honeyCount,
    cargo = cargo, storageCensus = ctx.state.storage and ctx.state.storage.census,
    apiaries = ctx.state.apiaries, mcCalls = ctx.state.mcCalls, mcTodo = ctx.state.mcTodo,
    slotQueries = world.stats.slotQueries,
  }
  local out = io.open("/home/mc_state.txt", "w")
  out:write(serialization.serialize(summary))
  out:close()
  print("mc_state.txt written; " .. #cargo .. " cargo stacks")
end

local ok, err = xpcall(main, debug.traceback)
if not ok then print("mc/run FAILED: " .. tostring(err)) end
if logFile then logFile:close() end
