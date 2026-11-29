--[[
  cache_probe.lua -- in-game check of the storage slot cache, run ON THE
  ROBOT (from /home), robot idle on its Charger facing west.

    cache_probe            -- scan + forced offload through the cache
    cache_probe nooffload  -- scan only
    cache_probe all        -- offload EVERY cargo bee (princesses too), e.g.
                              before `penstate save` (states don't hold cargo)

  1. robot_world.scanAllStorage with the cache on (one full read per chest)
  2. a FORCED offload (extractReserve=99) through the cache: the same policy
     legacy uses, so only bees legacy would deposit move
  3. an independent full re-read with legacy's own scanStorageCensus, and a
     comparison of its census against the cache's: they must be identical
  Prints read counts (cache vs legacy) and writes /home/cache_probe.log.
  Flies home and restores facing at the end.
--]]
package.path = "/home/?.lua;" .. package.path
local args = { ... }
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

local log = assert(io.open("/home/cache_probe.log", "w"))
local realPrint = print
_G.print = function(...)
  realPrint(...)
  local p = {}
  for i = 1, select("#", ...) do p[i] = tostring(select(i, ...)) end
  log:write(table.concat(p, "\t"), "\n"); log:flush()
end

local f = assert(io.open("/home/bee_keeper_sites.dat", "r"))
local saved = serialization.unserialize(f:read("*a")); f:close()
config.sites = L.loadSites(saved.sites, config.siteOverrides)
config.storagePositions = config.storagePositions or saved.storagePositions
config.bankStoragePositions = config.bankStoragePositions or saved.bankStoragePositions
config.storagePos = config.storagePos or saved.storagePos
config.honeyStoragePos = config.honeyStoragePos or saved.honeyStoragePos
config.trashPos = config.trashPos or saved.trashPos
config.workingSlots = L.resolveWorkingSlots(config)
Nav.setHome(nil)

local world = RW.new({
  legacy = L, nav = Nav, config = config, ic = component.inventory_controller, robotLib = robotLib,
  beekeeper = component.beekeeper, sides = require("sides"),
  traitmax = require("bee_traitmax"), traitCfg = require("bee_trait_config"), storageCache = true,
})
local ctx = Context.new(world, { config = {} })

print("===== cache_probe " .. os.time())
print("1. " .. world.initializeInventory(ctx))
print("   " .. world.scanAllStorage(ctx))
local st = RW._storage(ctx)
local afterScan = st.stats.reads
for i, s in ipairs(st.stores) do
  print(string.format("   store %d (%d,%d): size=%d free=%d", i, s.x, s.z, s.size, st:freeSlots(i)))
end
print("   chest reads for the scan: " .. afterScan)

if args[1] ~= "nooffload" then
  config.extractReserve = 99
  config.workingDroneStacks = 0 -- deposit every cargo drone stack
  if args[1] == "all" then config.residentPrincesses = 0 end -- ...and every princess
  print("2. forced offload: " .. world.depositToStorage(ctx))
  local s = st.stats
  print(string.format("   reads=%d (scan %d + %d for the offload) drops=%d refusedMerges=%d mismatches=%d rescans=%d",
    s.reads, afterScan, s.reads - afterScan, s.drops, s.refusedMerges, s.mismatches, s.rescans))
end

-- 3. independent ground truth: legacy's own full scan
local mine = st:census()
local gSum, gConv, _, gConvD = L.scanStorageCensus(config)
local diffs = {}
local function cmp(label, a, b, field)
  local keys = {}
  for k in pairs(a or {}) do keys[k] = true end
  for k in pairs(b or {}) do keys[k] = true end
  for k in pairs(keys) do
    local x = a and a[k]; local y = b and b[k]
    if field then x = x and x[field] or 0; y = y and y[field] or 0 end
    x, y = x or 0, y or 0
    if x ~= y then diffs[#diffs + 1] = string.format("%s %s: cache=%s legacy=%s", label, k, tostring(x), tostring(y)) end
  end
end
cmp("pureP", mine.summary, gSum, "purePrincesses")
cmp("pureD", mine.summary, gSum, "pureDrones")
cmp("V", mine.convertible, gConv)
cmp("W", mine.convertibleDrones, gConvD)
print("3. cache census vs legacy full re-read: " .. (#diffs == 0 and "IDENTICAL" or (#diffs .. " DIFF(S)")))
for _, d in ipairs(diffs) do print("   " .. d) end
local sp = {}
for k, v in pairs(mine.summary) do sp[#sp + 1] = string.format("%s %dP/%dD", k, v.purePrincesses, v.pureDrones) end
table.sort(sp)
print("   banks: " .. table.concat(sp, ", "))

print("home", Nav.gotoHome())
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
print("restored facing (" .. delta .. " turn(s))")
log:close()
_G.print = realPrint
