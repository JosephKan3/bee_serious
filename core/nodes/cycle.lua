--[[
  cycle.lua — the multi-site sweep, closing the real gap the design doc's
  Cost model section documents but earlier passes left unimplemented:

    "Apiaries are visited in ONE proximity-ordered sweep per cycle
    (Nav.orderByProximity, bee_keeper_manager.lua:3301), harvest+analyze+
    decide together per site, not 'repeatedly hop to whichever apiary is
    chosen next.'"

  Ported from legacy M.runCycle's site loop (bee_keeper_manager.lua:
  3301-3394): Init --> Cycle --> (per site, proximity-ordered from the
  robot's CURRENT tracked position) run Mode to a full rest, then after
  every site: consolidateCargo (free), restockFromStorage (ONE bounded
  trip, only if the sweep signaled starvation), needCharge/chargeAtHome.

  Node shape: Cycle is a SINGLE action node whose `run` drives the whole
  sweep internally (proximity order -> per-site Mode descent -> post-
  sweep bookkeeping), the same "macro-step" pattern Visit1/Visit2 already
  use for VISIT. This matches the chart's own framing: `Climb`/`Sel2`'s
  "select next" nodes pick WHICH JOB TO RUN AT THE SITE ALREADY BEING
  VISITED THIS SWEEP, not a fresh per-decision teleport -- so the sweep
  itself is one macro-unit-of-work, not N separate engine entry points
  the orchestrator would need to sequence by hand.

  ctx.state.config.sites is the per-run apiary array (mirrors legacy
  config.sites); each site needs {name?, x, z, mode, output?}. A site's
  `mode`/`x`/`z` feed Mode/VISIT exactly like a hand-seeded currentSite
  did before this node existed -- Cycle just does the picking now.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local Engine = require("core.engine.engine")
local NavCore = require("core.nodes.nav_core")

-- Drives one site's full Mode descent to a rest (mirrors Visit1/Visit2's
-- "step until no .next" pattern). Returns the number of internal steps
-- taken and whether any step's status looks like a starvation signal
-- legacy's runCycle watches for (blocked / fetch_failed / no candidate) --
-- see bee_keeper_manager.lua:3367-3382's `needsRestock` scan.
local function runSiteToRest(ctx, maxSteps)
  local starved = false
  local steps = 0
  local name = "Mode"
  while name do
    local result = Engine.step(ctx, name)
    steps = steps + 1
    if result.status and (
      result.status:find("blocked", 1, true) or
      result.status:find("fetch_failed", 1, true) or
      result.status:find("no_candidate", 1, true) or
      result.status:find("restock", 1, true)
    ) then
      starved = true
    end
    name = result.next
    if steps > maxSteps then
      error("Cycle: one site's Mode descent exceeded " .. maxSteps .. " steps -- check for a cycle")
    end
  end
  return steps, starved
end

Registry.define({
  name = "Cycle",
  run = function(ctx)
    local sites = (ctx.state.config and ctx.state.config.sites) or {}
    if #sites == 0 then return "cycle_no_sites_configured" end

    local pos = ctx.world.getNavPosition(ctx)
    local ordered = NavCore.orderByProximity(sites, pos.x, pos.z)

    local totalSteps, anyStarved = 0, false
    for _, site in ipairs(ordered) do
      ctx.state.currentSite = site
      local steps, starved = runSiteToRest(ctx, 64)
      totalSteps = totalSteps + steps
      if starved then anyStarved = true end
    end

    -- Post-sweep bookkeeping, exactly once per cycle (not per site) --
    -- mirrors runCycle's tail (bee_keeper_manager.lua:3355-3394).
    local consolidateStatus = ctx.world.consolidateCargo(ctx)
    local restockStatus = "restock_skipped: no starvation signal this sweep"
    if anyStarved then
      restockStatus = ctx.world.restockFromStorage(ctx)
    end
    local chargeStatus = "charge_not_needed"
    if ctx.world.needCharge(ctx) then
      chargeStatus = ctx.world.chargeAtHome(ctx)
    end

    return string.format("swept %d site(s), %d step(s) total -- %s; %s; %s",
      #ordered, totalSteps, consolidateStatus, restockStatus, chargeStatus)
  end,
  -- leaf: pops to caller (the next real-world/sim tick re-enters at
  -- Start, per the chart's own "mainCycle is re-invoked next tick"
  -- convention -- see docs/rainbow_traitmax_flow.md Gap #1).
})
