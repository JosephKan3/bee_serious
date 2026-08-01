--[[
  Guards — small reusable predicates for a node's `children[i].guard`.
  Every guard is `function(ctx) -> boolean`, pure (no side effects, no
  world I/O) per the engine's decision-node contract. Kept tiny and
  composable on purpose: a node file should read like the mermaid edge
  label, e.g. `{ to = "R8", guard = G.eq("state.mode", "rainbow") }`.
--]]

local M = {}

-- Always taken. Used for a single unconditional edge (e.g. Start -> Scan).
function M.always(_ctx)
  return true
end

-- Reads a DOTTED path out of ctx (e.g. "state.mode") and compares to value.
-- Returns false (not an error) if any segment along the path is missing --
-- a guard should never crash the engine just because state hasn't been
-- populated yet (e.g. before Mode has run once).
function M.eq(path, value)
  return function(ctx)
    local v = ctx
    for seg in path:gmatch("[^.]+") do
      if type(v) ~= "table" then return false end
      v = v[seg]
    end
    return v == value
  end
end

-- Negation combinator.
function M.negate(guard)
  return function(ctx) return not guard(ctx) end
end

return M
