--[[
  Context — the single object every node's `run`/`guard` receives.

    ctx.world  -- the swappable backend (see core/world/interface.md);
                  node files call ctx.world.<method>(ctx), never a global
    ctx.state  -- everything the graph has learned/decided so far; nodes
                  read AND write this (it's the "census cache" etc. the
                  cost model requires -- see docs/rainbow_traitmax_flow.md)
    ctx.log    -- ordered list of { node, status } the engine appended,
                  for the sim runner / a future MC dashboard to render;
                  purely observational, nothing reads it as input

  Deliberately NOT a class/metatable -- just a plain table factory. Keeping
  it inspectable (print/serialize it directly) matters more here than any
  OO ceremony, especially for comparing a sim run's ctx.state against a real
  run's for the sim/MC divergence checks the design doc wants.
--]]

local M = {}

function M.new(world, initialState)
  return {
    world = world,
    state = initialState or {},
    log = {},
  }
end

-- Appends one engine step's result to ctx.log. Kept as a tiny helper (not
-- inlined at every call site) so the log entry SHAPE only needs to change
-- in one place later (e.g. adding a timestamp once real timing exists).
function M.record(ctx, stepResult)
  ctx.log[#ctx.log + 1] = {
    node = stepResult.node,
    status = stepResult.status,
  }
  return ctx
end

return M
