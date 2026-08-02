--[[
  Engine — walks the node graph exactly the way docs/rainbow_traitmax_flow.md's
  "Reading model" section specifies: a priority goal-stack, not a free graph.

  Two node shapes (see registry.lua's header):
    - DECISION node: `children` only, no `run`. Free (no world I/O) --
      Engine.decide auto-descends through a whole chain of these in one call,
      picking the first child per node whose `guard(ctx)` passes.
    - ACTION node: has `run`. Engine.decide STOPS as soon as it reaches one --
      running it is real work (I/O, travel, a queue push), so it must be a
      deliberate, individually-steppable event, never silently chained
      through by a pure decision descent. An action node MAY also have
      `children` (e.g. Start -> Scan is "do the work, then unconditionally
      move on") -- those are only consulted by `step`, AFTER `run`, to
      compute where the *next* step should start.

  Engine.decide(ctx, startName) is the pure traversal. Returns (path, node):
  `path` is every node name visited (root to resting node) -- the
  "node-name trace" the design doc wants for a free sim/MC divergence diff.
  `node` is the resting node's definition table. Resting happens at the
  first action node reached, or at a decision node none of whose children's
  guards passed (a "not yet" leaf, per Gap #1 -- legitimately nothing to do
  from here right now).

  Engine.step(ctx, startName) does ONE real unit of work: decide(), run()
  the resting node if it has one, then re-checks that node's `children`
  (guards may now read differently -- `run` can have mutated ctx.state) to
  report where the NEXT step should start. If no child guard passes (or the
  node has none), `next` is nil: the caller/orchestrator decides the
  re-entry point (per Gap #1, typically "restart from the stable root next
  tick", not something the engine invents on its own).
--]]

local Registry = require("core.engine.registry")

local M = {}

-- Optional: set to a function(stepResult) to be notified after EVERY
-- M.step call, including ones made from inside a node's own `run` (e.g.
-- Visit1/Visit2/Cycle each drive their own internal Engine.step loop --
-- see core/nodes/{s1,s2,cycle}.lua). nil by default (zero overhead, zero
-- behavior change for every existing caller). This is what lets a live
-- dashboard (sim/run.lua's "ui" mode) redraw at the SAME granularity
-- status_core.lua's header note describes -- one redraw per real unit of
-- work, at every level of nesting, not just at the top-level loop.
M.onStep = nil

local MAX_DEPTH = 64 -- guards against a mis-wired `children` cycle

local function firstMatchingChild(node, ctx)
  if not node.children then return nil end
  for _, edge in ipairs(node.children) do
    if edge.guard(ctx) then return edge.to end
  end
  return nil
end

-- Pure traversal: never calls `run`. Auto-descends through pure decision
-- nodes (children, no run); stops at the first action node (has run) or an
-- unresolved decision leaf. Errors on an unregistered node name or a
-- `children` cycle (MAX_DEPTH exceeded) -- both mean the graph data itself
-- is wrong, not a normal "nothing to do" outcome.
function M.decide(ctx, startName)
  local path = {}
  local name = startName
  for _ = 1, MAX_DEPTH do
    local node = Registry.get(name)
    if not node then
      error("Engine.decide: node '" .. tostring(name) .. "' is not registered")
    end
    path[#path + 1] = name

    if node.run then
      return path, node -- action node: always a stopping point
    end

    local nextName = firstMatchingChild(node, ctx)
    if not nextName then
      return path, node -- decision leaf: no child's guard passed right now
    end
    name = nextName
  end
  error("Engine.decide: exceeded max depth (" .. MAX_DEPTH ..
    ") descending from '" .. startName .. "' -- check `children` for a cycle")
end

-- One real unit of work. Returns a table:
--   path   -- node names visited this decide() (see M.decide)
--   node   -- the resting node's name (string, not the def table)
--   status -- node.run's return value, or nil if the resting node had no run
--   next   -- node name to pass as `startName` on the NEXT call, or nil if
--             the caller must choose the re-entry point itself
function M.step(ctx, startName)
  local path, node = M.decide(ctx, startName)
  local status = nil
  if node.run then
    status = node.run(ctx)
  end
  local nextName = firstMatchingChild(node, ctx)
  local result = { path = path, node = node.name, status = status, next = nextName }
  if M.onStep then M.onStep(result) end
  return result
end

return M
