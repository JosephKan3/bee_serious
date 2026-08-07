--[[
  nav_core_test.lua — unit tests for core/nodes/nav_core.lua.
  Ported from legacy/bee_keeper_nav_test.lua's orderByProximity scenarios
  (the two mock-free-able ones — no fake `robot`/`computer` needed here
  since this module never touches hardware).

  Run: lua core/nodes/nav_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Nav = require("core.nodes.nav_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- manhattanDistance ----

check("manhattanDistance sums absolute deltas", Nav.manhattanDistance(0, 0, 3, 4) == 7)
check("manhattanDistance handles negative coordinates", Nav.manhattanDistance(-2, 3, 1, -1) == 7)
check("manhattanDistance of a point to itself is 0", Nav.manhattanDistance(5, 5, 5, 5) == 0)

-- ---- orderByProximity ----

do
  local sites = {
    { name = "far", x = 100, z = 100 },
    { name = "near", x = 1, z = 1 },
    { name = "mid", x = 10, z = 10 },
  }
  local ordered = Nav.orderByProximity(sites, 0, 0)
  check("visits the nearest site first", ordered[1].name == "near", ordered[1].name)
  check("visits the middle site second", ordered[2].name == "mid", ordered[2].name)
  check("visits the farthest site last", ordered[3].name == "far", ordered[3].name)
end

do
  -- From a position closer to "far" than "near", the greedy order should
  -- flip -- confirms it uses the CURRENT position, not distance-from-origin.
  local sites = {
    { name = "far-from-origin-but-close-now", x = 100, z = 100 },
    { name = "near-origin-but-far-now", x = 1, z = 1 },
  }
  local ordered = Nav.orderByProximity(sites, 90, 90)
  check("uses the given current position, not the origin",
    ordered[1].name == "far-from-origin-but-close-now", ordered[1].name)
end

check("orderByProximity does not mutate the input array", (function()
  local sites = { { name = "a", x = 5, z = 5 }, { name = "b", x = 1, z = 1 } }
  local original = { sites[1], sites[2] }
  Nav.orderByProximity(sites, 0, 0)
  return sites[1] == original[1] and sites[2] == original[2]
end)())

check("orderByProximity returns a NEW array (not the same table)", (function()
  local sites = { { name = "a", x = 1, z = 1 } }
  local ordered = Nav.orderByProximity(sites, 0, 0)
  return ordered ~= sites
end)())

check("orderByProximity handles an empty site list", (function()
  local ordered = Nav.orderByProximity({}, 0, 0)
  return #ordered == 0
end)())

check("orderByProximity handles a single site", (function()
  local ordered = Nav.orderByProximity({ { name = "only", x = 5, z = 5 } }, 0, 0)
  return #ordered == 1 and ordered[1].name == "only"
end)())

do
  -- Greedy nearest-neighbor: after visiting the closest site, the NEXT
  -- pick is closest to THAT site, not back to the original start.
  local sites = {
    { name = "A", x = 1, z = 0 },
    { name = "B", x = 2, z = 0 },
    { name = "C", x = -5, z = 0 }, -- far from A/B, but would be first if sorted from origin differently
  }
  local ordered = Nav.orderByProximity(sites, 0, 0)
  check("greedy chain visits A, then B (adjacent), C last",
    ordered[1].name == "A" and ordered[2].name == "B" and ordered[3].name == "C",
    ordered[1].name .. "," .. ordered[2].name .. "," .. ordered[3].name)
end

-- ---- expandPath ----

check("expandPath returns an empty array when already there", (function()
  local path = Nav.expandPath(5, 5, 5, 5)
  return #path == 0
end)())

do
  local path = Nav.expandPath(0, 0, 3, 0)
  check("expandPath: pure X move has one entry per block", #path == 3, "#path=" .. #path)
  check("expandPath: pure X move's LAST entry is the destination", path[3].x == 3 and path[3].z == 0)
  check("expandPath: pure X move steps one block at a time", path[1].x == 1 and path[2].x == 2)
end

do
  local path = Nav.expandPath(0, 0, 0, -2)
  check("expandPath: negative Z direction has correct step count", #path == 2)
  check("expandPath: negative Z steps DOWN one at a time", path[1].z == -1 and path[2].z == -2)
end

do
  -- dx=1 (shorter), dz=5 (longer) -- shorter axis goes first (matches
  -- legacy gotoXZ's turn-minimizing order, expressed here as leg order).
  local path = Nav.expandPath(0, 0, 1, 5)
  check("expandPath: total steps = Manhattan distance", #path == 6, "#path=" .. #path)
  check("expandPath: LAST entry is always the exact destination",
    path[#path].x == 1 and path[#path].z == 5)
  check("expandPath: shorter axis (x, delta=1) is fully walked before the longer axis (z) starts",
    path[1].x == 1 and path[1].z == 0, "path[1]=" .. path[1].x .. "," .. path[1].z)
end

do
  local path = Nav.expandPath(-3, -3, -1, -5)
  check("expandPath: handles negative-to-negative coordinates correctly",
    #path == 4 and path[#path].x == -1 and path[#path].z == -5)
end

check("expandPath: every intermediate step is exactly one block from the previous", (function()
  local path = Nav.expandPath(0, 0, 4, 3)
  local px, pz = 0, 0
  for _, p in ipairs(path) do
    if Nav.manhattanDistance(px, pz, p.x, p.z) ~= 1 then return false end
    px, pz = p.x, p.z
  end
  return true
end)())

print()
if failures == 0 then
  print("All nav_core tests passed.")
else
  print(failures .. " nav_core test(s) FAILED.")
  os.exit(1)
end
