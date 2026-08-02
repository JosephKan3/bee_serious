--[[
  nav_core.lua — pure navigation geometry, ported from legacy
  bee_keeper_nav.lua's non-hardware-touching pieces: Manhattan distance and
  greedy nearest-neighbor site ordering (`M.orderByProximity`,
  bee_keeper_nav.lua:229-250). This is what backs the design doc's "Apiaries
  are visited in ONE proximity-ordered sweep per cycle" cost-model rule
  (docs/rainbow_traitmax_flow.md, "Cost model" section) and the new
  `Cycle` node (core/nodes/cycle.lua).

  Deliberately excludes anything that touches real hardware (robot
  forward()/turnLeft()/energy()) — that's `sim/world/fake_world.lua`'s job
  (the swappable backend), mirroring the split between this pure module
  and legacy's own hardware calls. No `facing`/turn-cost tracking either:
  the cost model this refactor tracks is `world.stats.moves` (blocks
  walked) and `slotQueries`, not turn count — legacy's turn-optimal leg
  ordering inside `gotoXZ` is a real-hardware micro-optimization with no
  bearing on the MOVE COUNT the sim measures, so it's not ported here.
--]]

local M = {}

-- Manhattan distance — what a grid-walking robot actually pays per site,
-- not Euclidean (bee_keeper_nav.lua:221-223's `dist`).
function M.manhattanDistance(ax, az, bx, bz)
  return math.abs(ax - bx) + math.abs(az - bz)
end

-- Greedy nearest-neighbor ordering of `sites` (array of {x=,z=,...}),
-- starting from (fromX, fromZ). Returns a NEW array — never mutates the
-- input — in visiting order. Not optimal TSP, matching legacy's own
-- documented tradeoff ("cheap and good enough for a handful of apiaries
-- revisited every cycle", bee_keeper_nav.lua:227).
function M.orderByProximity(sites, fromX, fromZ)
  local remaining = {}
  for i, s in ipairs(sites) do remaining[i] = s end
  local ordered = {}
  local cx, cz = fromX, fromZ

  while #remaining > 0 do
    local bestIdx, bestDist = 1, math.huge
    for i, s in ipairs(remaining) do
      local d = M.manhattanDistance(cx, cz, s.x, s.z)
      if d < bestDist then
        bestDist = d
        bestIdx = i
      end
    end
    local chosen = table.remove(remaining, bestIdx)
    ordered[#ordered + 1] = chosen
    cx, cz = chosen.x, chosen.z
  end

  return ordered
end

return M
