--[[
  robot_world.lua — the REAL-HARDWARE world backend for core/ (the drop-in
  core/world/interface.md promises next to sim/world/fake_world.lua).

  Strategy: wrap, don't rewrite. Every hardware-touching method delegates to
  the legacy function that is already proven on the in-game robot
  (legacy/bee_keeper_manager.lua + bee_keeper_nav.lua, deployed in the
  robot's home), then refreshes the ctx.state shapes the core/ nodes and
  guards read. That keeps the node graph's decisions separate from I/O
  (the rewrite's whole point) without re-deriving hardware quirks the
  legacy code already learned the hard way (product slots 3..N, honeydew
  drawer side, per-slot inventory_controller costs, ...).

  Coverage (v0, 2026-11-28):
    REAL   initializeInventory, scanAllStorage, visitAllApiaries,
           getNavPosition, extractInputOutputBees, depositToStorage,
           scanNewBees, refuelFromHoneyBarrel, consolidateCargo,
           restockFromStorage, needCharge, chargeAtHome
    STUB   every planning/breeding method (Mode/S1/S2) and discardSurplus:
           returns "mc_todo:<name>", records the call in
           ctx.state.mcTodo, and does NOTHING to the world. A probe run
           therefore can never load an apiary or trash a bee by accident.
           Port these one at a time, each verified in-game with
           tools/world/dumpstate.lua before/after.

  Dependencies are injected (opts) so this file is testable off-hardware
  with fakes; mc/run.lua wires the real ones.
--]]

local M = {}

-- --------------------------------------------------------------------- --
-- cargo snapshot helpers
-- --------------------------------------------------------------------- --

local function isHoney(stack)
  if not stack then return false end
  local n = (stack.name or ""):lower()
  return n:find("honey") ~= nil
end

-- Re-reads the robot's whole inventory, one inventory_controller call per
-- slot (no batch read exists on this hardware). Mirrors the shape the
-- core/ guards expect: ctx.state.cargo = { [slot] = stack-or-nil },
-- ctx.state.cargoSize, ctx.state.honeyCount.
local function readCargo(ctx)
  local w = ctx.world
  local size = w.robotLib.inventorySize()
  local cargo, honey = {}, 0
  for slot = 1, size do
    local stack = w.ic.getStackInInternalSlot(slot)
    if stack and slot == w.config.honeySlot and isHoney(stack) then
      honey = honey + (stack.size or 0)
    elseif stack then
      cargo[slot] = stack
    end
  end
  ctx.state.cargo = cargo
  -- the honey slot is not usable cargo space, so it doesn't count
  ctx.state.cargoSize = size - (w.config.honeySlot and 1 or 0)
  ctx.state.honeyCount = honey
  w.stats.slotQueries = w.stats.slotQueries + size
  return size
end
M.readCargo = readCargo

local function bump(ctx, key)
  ctx.state.mcCalls = ctx.state.mcCalls or {}
  ctx.state.mcCalls[key] = (ctx.state.mcCalls[key] or 0) + 1
end

-- --------------------------------------------------------------------- --
-- REAL methods
-- --------------------------------------------------------------------- --

function M.initializeInventory(ctx)
  bump(ctx, "initializeInventory")
  local size = readCargo(ctx)
  local n = 0
  for _ in pairs(ctx.state.cargo) do n = n + 1 end
  return string.format("cargo_read:%d/%d_honey:%d", n, size, ctx.state.honeyCount)
end

function M.scanAllStorage(ctx)
  bump(ctx, "scanAllStorage")
  local L = ctx.world.legacy
  local summary, convertible, slotsByKey = L.scanStorageCensus(ctx.world.config)
  ctx.state.storage = ctx.state.storage or {}
  ctx.state.storage.census = summary or {}
  ctx.state.storage.convertible = convertible or {}
  ctx.state.storage.slotsByKey = slotsByKey or {}
  local keys = 0
  for _ in pairs(ctx.state.storage.census) do keys = keys + 1 end
  return "storage_scanned:" .. keys .. "_species"
end

function M.visitAllApiaries(ctx)
  bump(ctx, "visitAllApiaries")
  local w = ctx.world
  local total = 0
  ctx.state.apiaries = ctx.state.apiaries or {}
  for _, site in ipairs(w.config.sites) do
    local n = w.legacy.harvestSite(w.config, site) or 0
    total = total + n
    ctx.state.apiaries[site.name or (site.x .. ":" .. site.z)] = { harvested = n }
  end
  readCargo(ctx)
  return "apiaries_visited:" .. #w.config.sites .. "_harvested:" .. total
end

function M.getNavPosition(ctx)
  return ctx.world.nav.getPos()
end

function M.extractInputOutputBees(ctx)
  bump(ctx, "extractInputOutputBees")
  local w = ctx.world
  local site = ctx.state.currentSite
  if not site then return "no_current_site" end
  local n = w.legacy.harvestSite(w.config, site) or 0
  readCargo(ctx)
  return "harvested:" .. n
end

function M.depositToStorage(ctx)
  bump(ctx, "depositToStorage")
  local w = ctx.world
  -- legacy keeps a resident working set and only offloads surplus (bank
  -- reserve first) -- the real cargo-pressure valve
  local dropped = w.legacy.offloadSurplus(w.config) or 0
  readCargo(ctx)
  return "deposited:" .. dropped
end

function M.scanNewBees(ctx)
  bump(ctx, "scanNewBees")
  local w = ctx.world
  local n = w.legacy.analyzeWorkingSlots(w.config) or 0
  readCargo(ctx)
  return "analyzed:" .. n
end

function M.refuelFromHoneyBarrel(ctx)
  bump(ctx, "refuelFromHoneyBarrel")
  local w = ctx.world
  local ok = w.legacy.restockHoney(w.config)
  readCargo(ctx)
  return (ok and "honey_restocked:" or "honey_restock_failed:") .. ctx.state.honeyCount
end

function M.consolidateCargo(ctx)
  bump(ctx, "consolidateCargo")
  local w = ctx.world
  local merged = w.legacy.consolidateCargo(w.config) or 0
  readCargo(ctx)
  return "merged:" .. merged
end

function M.restockFromStorage(ctx)
  bump(ctx, "restockFromStorage")
  local w = ctx.world
  local n = w.legacy.restockFromStorage(w.config) or 0
  readCargo(ctx)
  return "restocked:" .. n
end

function M.needCharge(ctx)
  local threshold = (ctx.state.config and ctx.state.config.chargeThreshold)
    or ctx.world.config.chargeThreshold or 0.2
  return ctx.world.nav.needCharge(threshold)
end

function M.chargeAtHome(ctx)
  bump(ctx, "chargeAtHome")
  local w = ctx.world
  local ok, reason = w.nav.chargeAtHome(w.config.chargerPos)
  return ok and "charged" or ("charge_failed:" .. tostring(reason))
end

-- --------------------------------------------------------------------- --
-- STUBS: planning/breeding (not yet ported to real hardware)
-- --------------------------------------------------------------------- --

M.TODO = {
  "discardSurplus",
  "rainbowCollect", "speciesClimb", "shortestMutatePathToPerfectAlleles",
  "selectNextParentSpecies", "getAllReachableSpecies",
  "buildSchedulerState", "fetchJobParents", "enqueueBreedingJob",
  "targetSpeciesMetBankingReq", "buildPerfectBeeBank",
  "selectNextTargetSpecies", "computeWorkingTrait", "selectImprintPrincess",
  "selectIntroduceDrone", "selectHomozygizeDrone", "targetSpeciesBanked",
  "crossbreedPerfectOntoTarget",
}

for _, name in ipairs(M.TODO) do
  M[name] = function(ctx)
    ctx.state.mcTodo = ctx.state.mcTodo or {}
    ctx.state.mcTodo[name] = (ctx.state.mcTodo[name] or 0) + 1
    return "mc_todo:" .. name
  end
end

-- --------------------------------------------------------------------- --
-- construction
-- --------------------------------------------------------------------- --

--[[ opts:
  legacy   = require("bee_keeper_manager")   (required)
  nav      = require("bee_keeper_nav")       (required, setHome already called)
  config   = legacy config table with sites/storage resolved (required)
  ic       = component.inventory_controller  (required)
  robotLib = require("robot")                (required)
--]]
function M.new(opts)
  assert(opts and opts.legacy and opts.nav and opts.config and opts.ic and opts.robotLib,
    "robot_world.new: legacy, nav, config, ic and robotLib are all required")
  local world = {
    legacy = opts.legacy,
    nav = opts.nav,
    config = opts.config,
    ic = opts.ic,
    robotLib = opts.robotLib,
    stats = { slotQueries = 0 },
    backend = "mc",
  }
  for k, v in pairs(M) do
    if type(v) == "function" and k ~= "new" and k ~= "readCargo" then world[k] = v end
  end
  return world
end

return M
