--[[
  mode_guards.lua — pure predicates for Mode's dispatch and T11's gate.

  Expected ctx.state shape this cluster depends on:
    ctx.state.currentSite.mode  -- "rainbow" | "species" | "traitmax"
    ctx.state.bank[species]     -- { purePrincesses, pureDrones } mirror of
                                    the world's bank census (kept in sync by
                                    VISIT's `ins`/`disc` — see fake_world.lua)
    ctx.state.config.perfectSpecies -- which species T11 checks is banked
    ctx.state.config.minPrincesses / minDrones -- reserve thresholds
                                    (defaults 1 / 8, mirrors legacy GB module)
--]]

local M = {}

-- T11{"perfectBeeBanked()? ..."} — per Gap #8, no such function exists in
-- legacy; this is the concrete definition the gap calls for: the same
-- reserve rule GB.isSecure/isSpeciesBanked already use elsewhere
-- (purePrincesses>=minPrincesses AND pureDrones>=minDrones), applied to
-- config.perfectSpecies specifically.
function M.perfectBeeBanked(ctx)
  local species = ctx.state.config and ctx.state.config.perfectSpecies
  if not species then return false end
  local rec = ctx.state.bank and ctx.state.bank[species]
  if not rec then return false end
  local minP = (ctx.state.config.minPrincesses) or 1
  local minD = (ctx.state.config.minDrones) or 8
  return rec.purePrincesses >= minP and rec.pureDrones >= minD
end

return M
