--[[
  s1_fetch.lua — ported from legacy jobParentsResident (bee_keeper_manager.lua:1511)
  and the pick()/readsBank logic inside fetchJobParents (bee_keeper_manager.lua:1524-1553).
  This is S1's `rescheck` node and the two branches it guards
  (fetchFree/fetchTrip) in docs/rainbow_traitmax_flow.md.

  Expects a `slotsByKey` table: { [censusKey] = { entry, entry, ... } },
  each entry shaped { pos = "cargo" | "working" | "bank", ... } — mirrors
  the legacy census index (cargoKeys / _bankSlotsByKey merged).
--]]

local M = {}

local function hasEntries(slotsByKey, key)
  local l = slotsByKey and slotsByKey[key]
  return l ~= nil and #l > 0
end

-- rescheck (first half): are BOTH of a job's parents already resident in
-- CARGO specifically (not working/bank)? Mirrors legacy jobParentsResident,
-- which only checks cargoKeys (a cargo-only index).
function M.jobParentsResident(spec, cargoKeys)
  if not spec then return false end
  return hasEntries(cargoKeys, spec.pKey) and hasEntries(cargoKeys, spec.dKey)
end

-- rescheck (second half): cargo pressure gate, same threshold VISIT's
-- isWorkingPressured guard uses (config.extractReserve in legacy; kept as
-- a distinct config key here since legacy also keeps it distinct from
-- minFreeSlotsBeforeDiscard).
function M.isCargoPressured(ctx)
  local G = require("core.nodes.visit_guards")
  local threshold = (ctx.state.config and ctx.state.config.extractReserve) or 3
  return G.cargoFreeSlots(ctx) < threshold
end

-- rescheck combined guard: resident AND NOT pressured -> fetchFree (zero
-- storage travel). ctx.state.cargoKeys is the cargo-only census index a
-- caller must maintain (VISIT's ins/scanNewBees keep it in sync in the
-- real world backend).
function M.canFetchFree(ctx)
  local spec = ctx.state.currentJobSpec
  return M.jobParentsResident(spec, ctx.state.cargoKeys) and not M.isCargoPressured(ctx)
end

-- pick(): given a census key and the merged slotsByKey (cargo + working +
-- bank), choose which entry to draw from. Cargo-resident wins outright (no
-- travel); otherwise prefer a working-store entry; a bank entry is only
-- eligible when readsBank is true (i.e. job.type == "grow" -- see
-- docs/rainbow_traitmax_flow.md's Cost model, "the only job allowed to
-- read the bank").
function M.pick(slotsByKey, key, readsBank)
  local l = slotsByKey and slotsByKey[key]
  if not l or #l == 0 then return nil end
  local working, bank = nil, nil
  for _, e in ipairs(l) do
    if e.pos == "cargo" then return e
    elseif e.pos == "bank" then bank = bank or e
    else working = working or e end
  end
  if working then return working end
  if readsBank then return bank end
  return nil
end

-- fetchTrip's parent-resolution step: resolves BOTH parents via pick(),
-- falling back to each spec's altKey (carrier) if the primary key misses.
-- Returns (princessEntry, droneEntry) or (nil, nil, reason) on a miss --
-- mirrors fetchJobParents' own resolution logic, MINUS the actual
-- travel/suck (that's ctx.world's job, called by the fetchTrip node).
function M.resolveParents(spec, slotsByKey, readsBank)
  if not spec then return nil, nil, "unknown_job_type" end
  local a = M.pick(slotsByKey, spec.pKey, readsBank)
    or (spec.pAltKey and M.pick(slotsByKey, spec.pAltKey, readsBank))
  local b = M.pick(slotsByKey, spec.dKey, readsBank)
    or (spec.dAltKey and M.pick(slotsByKey, spec.dAltKey, readsBank))
  if not a then return nil, nil, "no " .. spec.pKey end
  if not b then return a, nil, "no " .. spec.dKey end
  return a, b
end

return M
