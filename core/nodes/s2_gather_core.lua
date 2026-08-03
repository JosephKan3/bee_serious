--[[
  s2_gather_core.lua — pure "gather the combine pool from cargo" logic,
  ported from legacy gatherCombinePool (bee_keeper_manager.lua:412-425).
  This is what closes the last documented gap in core/world/interface.md:
  S2's q1-q5 selection previously only ever read a hand-seeded
  `world.combinePools[target]` table; this module turns REAL cargo stacks
  into the same pool shape `s2_combine_core.lua`/`s2_pair_select.lua`
  already operate on.

  Ported concept, not a byte-for-byte port: legacy's gatherCombinePool
  reads every one of `config.workingSlots` via `invCtrl().getStackInInternalSlot`
  (real hardware I/O) and converts each analyzed bee via `toCombineGenome`
  (an adapter from the manager's own individual shape to bee_combine's
  genome shape). This codebase's cargo stacks don't carry a full manager
  "individual" — see `core/world/interface.md`'s stack convention
  (`{name=,species=,pure=,alleles=,analyzed=}`) — so there is nothing to
  adapt FROM by default. What this module actually gathers is any cargo
  stack that carries a `_genotype` field: the full raw genotype
  (`{species={active=,inactive=}, [trait]={active=,inactive=}}`,
  genetics_core's shape) that `sim/world/fake_world.lua`'s
  `rawGenotypeToStack` now attaches to every REAL offspring bred via
  `genetics_core.mate`/`crossRaw` (see that function's own note). This
  makes a genuine closed loop possible: an imprint pairing breeds a real
  offspring with a full genotype -> deposited to cargo -> the NEXT q1
  pass gathers it back into the pool -> selection continues from there.

  A cargo stack with no `_genotype` (e.g. a plain `{species=,pure=,alleles=}`
  stack from a job that only ever tracked the `species` trait, or a
  freshly-extracted apiary product a test/harness didn't tag) is simply
  invisible to gathering — matches legacy's own `readIndividual` gate
  (bee_keeper_manager.lua:131-137: `if not individual.isAnalyzed then
  return nil end`), generalized here to "no genotype data, nothing to
  gather" instead of "not analyzed, nothing to gather" (this bridge's
  `analyzed` check is folded in too, see M.gatherFromCargo below).
--]]

local M = {}

-- Gathers every analyzed, genotype-carrying cargo stack into a
-- `s2_combine_core`/`s2_pair_select`-shaped pool entry (a FRESH shallow
-- copy of the stack's `_genotype`, tagged `_slot`/`_princess` — mirrors
-- legacy's `toCombineGenome` + `g._slot`/`g._princess` tagging). Returns
-- an empty pool (not nil) when nothing gatherable exists, so callers
-- never need a nil-guard.
--
-- cargo: { [slot] = stack-or-nil }, cargoSize: number,
-- isPrincessFn: function(stack) -> bool (dependency-injected so this
-- module doesn't duplicate the "princess" name-substring convention
-- already used throughout sim/world/fake_world.lua — a caller supplies
-- whatever princess-detection rule its own stack shape needs).
function M.gatherFromCargo(cargo, cargoSize, isPrincessFn)
  local pool = {}
  for slot = 1, (cargoSize or 0) do
    local stack = cargo[slot]
    if stack and stack.analyzed ~= false and stack._genotype then
      local g = {}
      for trait, alleles in pairs(stack._genotype) do g[trait] = alleles end
      g._slot = slot
      g._princess = isPrincessFn(stack) and true or false
      pool[#pool + 1] = g
    end
  end
  return pool
end

return M
