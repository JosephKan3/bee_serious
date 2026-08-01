--[[
  Node Registry
  -------------
  Every node in docs/rainbow_traitmax_flow.md gets exactly one entry here,
  keyed by the SAME name used in the mermaid chart (Start, Scan, Init, Mode,
  R8, S1/c0/c2/..., etc). That 1:1 naming is deliberate: reading the mermaid
  source and grepping this codebase for a node name land in the same place.

  A node definition is plain data, not control flow:

    Registry.define({
      name     = "Scan",                 -- must match the mermaid node id
      run      = function(ctx) ... end,  -- optional: do one unit of real
                                          -- work (I/O, travel, a decision
                                          -- that mutates ctx.state) and
                                          -- return a status string
      children = {                       -- optional: priority-ordered
        { to = "Init", guard = G.always },
      },
    })

  Two node shapes appear in the chart, and BOTH are valid here:
    - A pure DECISION node (children only, no run) -- e.g. c2/c3/c4, Mode.
      The engine auto-descends through these in one `decide()` call; they
      cost nothing (see rainbow_traitmax_flow.md's "Cost model" section).
    - An ACTION node (run, optionally ALSO with a single/guarded `children`
      to say what follows it) -- e.g. Start/Scan/Init, which each do real
      work AND unconditionally advance to the next node. The engine treats
      any node with `run` as a STOPPING point for one `step()` call, even
      if it also has children -- see core/engine/engine.lua's header.
    - A LEAF (neither run nor children) is invalid -- register_leaf below
      is the explicit way to declare "does nothing, just marks a resting
      point" if that's ever genuinely needed.

  This is what makes the graph "plug and play": moving a node, rewiring what
  triggers what, or inserting a step between two existing nodes is a change
  to ONE node's `children` list (a data table), not a refactor of nested
  if/else across a monolith.
--]]

local M = {}

local nodes = {}

-- Registers a node. Errors loudly on a duplicate name (usually means two
-- node files accidentally claimed the same mermaid id), a missing name, or
-- a node with neither `run` nor `children` (nothing for the engine to do
-- with it) -- all cheap to catch here instead of failing confusingly deep
-- inside a traversal.
function M.define(def)
  assert(type(def) == "table", "Registry.define expects a table")
  assert(type(def.name) == "string" and #def.name > 0, "node def needs a name")
  assert(def.run ~= nil or def.children ~= nil,
    "node '" .. def.name .. "' has neither `run` nor `children' -- nothing to do")
  if nodes[def.name] then
    error("Registry.define: node '" .. def.name .. "' is already registered " ..
      "(two node files claimed the same mermaid id)")
  end
  nodes[def.name] = def
  return def
end

function M.get(name)
  return nodes[name]
end

-- For tooling/tests: a stable, sorted list of every registered node name.
function M.names()
  local out = {}
  for name in pairs(nodes) do out[#out + 1] = name end
  table.sort(out)
  return out
end

-- Test/dev only: wipe the registry so a fresh `require` sequence can
-- re-register nodes without tripping the duplicate-name guard.
function M.reset()
  nodes = {}
end

return M
