--[[
  bankreport.lua -- run ON THE ROBOT (from /home), robot idle on its Charger
  facing west: one full read of both chests (storage cache), then the bank
  report into /home/bank_report.txt. Moves no bees. Flies home and restores
  facing at the end.

    bankreport          (remotely: python -I tools/world/agent.py robot bankreport)

  The report (also written by every `mc/run cycle` round):
    - the perfect-bee bank: perfect princesses / drones vs the giga-bank
      target (princess + genebank.perfectBankDrones, default 64) and the
      largest STACKABLE run (perfect drones with one identical genome)
    - per species: status (TRAITMAX BANK / traitmaxing / pure bank /
      building / carriers only), pure princesses + drones, traitmax-pure princesses + drones,
      hybrid carriers
    - every stack in cargo and storage, perfect ones flagged
--]]
package.path = "/home/?.lua;" .. package.path
for name in pairs(package.loaded) do
  if name:match("^core%.") or name:match("^mc%.") or name:match("^bee_") then package.loaded[name] = nil end
end
local component = require("component")
local serialization = require("serialization")
local robotLib = require("robot")
local L = require("bee_keeper_manager")
local Nav = require("bee_keeper_nav")
local config = require("bee_keeper_manager_config")
local Context = require("core.state.context")
local RW = require("mc.world.robot_world")

local f = assert(io.open("/home/bee_keeper_sites.dat", "r"))
local saved = serialization.unserialize(f:read("*a")); f:close()
config.sites = L.loadSites(saved.sites, config.siteOverrides)
config.storagePositions = config.storagePositions or saved.storagePositions
config.bankStoragePositions = config.bankStoragePositions or saved.bankStoragePositions
config.storagePos = config.storagePos or saved.storagePos
config.honeyStoragePos = config.honeyStoragePos or saved.honeyStoragePos
config.trashPos = config.trashPos or saved.trashPos
config.workingSlots = L.resolveWorkingSlots(config)
L.loadMutationGraph(config)
L.loadTemplates(config)
do -- the same traitmax settings as mc/run (speed target, GT templates, donor)
  local gtChunk = loadfile("/home/bee_templates_gt.dat")
  print(require("mc.traitmax_settings").apply(config, require("bee_trait_config"), gtChunk and gtChunk() or nil))
end
Nav.setHome(nil)

local world = RW.new({
  legacy = L, nav = Nav, config = config, ic = component.inventory_controller, robotLib = robotLib,
  beekeeper = component.beekeeper, sides = require("sides"),
  traitmax = require("bee_traitmax"), traitCfg = require("bee_trait_config"),
  breeding = require("bee_breeding"), storageCache = true,
})
local ctx = Context.new(world, { config = {} })
ctx.state.currentSite = config.sites[1]
world.initializeInventory(ctx)
world.scanAllStorage(ctx)
world.shortestMutatePathToPerfectAlleles(ctx) -- the traitmax plan (coverable traits)
local out = io.open("/home/bank_report.txt", "w")
local _, summary = RW.bankReport(ctx, function(l) out:write(l, "\n") end)
out:close()
print(summary)
print("written: /home/bank_report.txt")

print("home", Nav.gotoHome())
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
