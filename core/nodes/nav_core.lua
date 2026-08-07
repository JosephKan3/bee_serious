--[[
  nav_core.lua — pure navigation geometry, ported from legacy
  bee_keeper_nav.lua's non-hardware-touching pieces: Manhattan distance,
  greedy nearest-neighbor site ordering (`M.orderByProximity`,
  bee_keeper_nav.lua:229-250), and per-block path expansion
  (`M.expandPath`, ported from `gotoXZ`'s leg-splitting, bee_keeper_nav.lua:
  169-208). This is what backs the design doc's "Apiaries are visited in
  ONE proximity-ordered sweep per cycle" cost-model rule
  (docs/rainbow_traitmax_flow.md, "Cost model" section), the `Cycle` node
  (core/nodes/cycle.lua), and (via `M.expandPath`) `sim/world/fake_world.lua`'s
  block-by-block walk animation (mirrors legacy `Nav.onStep`, fired once
  per block moved, not once per whole `gotoXZ` call — see that file's own
  header note on why: "without this, movement would jump straight to the
  destination instead of actually rendering block-by-block").

  Deliberately excludes anything that touches real hardware (robot
  forward()/turnLeft()/energy()) — that's `sim/world/fake_world.lua`'s job
  (the swappable backend), mirroring the split between this pure module
  and legacy's own hardware calls. No `facing`/turn-cost tracking either:
  the cost model this refactor tracks is `world.stats.moves` (blocks
  walked) and `slotQueries`, not turn count.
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

-- Expands a walk from (fromX,fromZ) to (toX,toZ) into an ORDERED array of
-- individual block positions, X-then-Z or Z-then-X (whichever axis is
-- SHORTER goes first — matches legacy `gotoXZ`'s turn-minimizing leg
-- order, bee_keeper_nav.lua:188-190's `turningCost` comparison, expressed
-- here purely as "shorter leg first" since this module doesn't track
-- facing/turn count at all — see this file's header note). Each element
-- is { x=, z= } for one single block step; the LAST element always
-- equals (toX,toZ). Returns an EMPTY array (not a single same-position
-- entry) when already there, matching `gotoXZ`'s own dx==0 and dz==0
-- early return (zero steps taken, zero cost).
function M.expandPath(fromX, fromZ, toX, toZ)
  local dx = toX - fromX
  local dz = toZ - fromZ
  if dx == 0 and dz == 0 then return {} end

  local legs = {}
  if dx ~= 0 then legs[#legs + 1] = { axis = "x", delta = dx } end
  if dz ~= 0 then legs[#legs + 1] = { axis = "z", delta = dz } end
  if #legs == 2 and math.abs(legs[2].delta) < math.abs(legs[1].delta) then
    legs[1], legs[2] = legs[2], legs[1]
  end

  local path = {}
  local cx, cz = fromX, fromZ
  for _, leg in ipairs(legs) do
    local step = leg.delta > 0 and 1 or -1
    for _ = 1, math.abs(leg.delta) do
      if leg.axis == "x" then cx = cx + step else cz = cz + step end
      path[#path + 1] = { x = cx, z = cz }
    end
  end
  return path
end

return M
