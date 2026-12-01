-- orient.lua: find the robot's WORLD facing at startup, then turn to the home
-- facing, so Nav's dead reckoning starts in the right frame after any restart
-- (a user re-placing the robot on its charger can't be relied on to set its
-- facing; 2026-12-01 Watson started rotated and flew out of the pen).
--
-- The robot has no compass (no navigation upgrade), and a geolyzer scan is in
-- WORLD axes (tested on Watson: the ring below him reads the same after every
-- turn), while robot.forward moves along the robot's own facing. So:
--   1. the block below must be a charger (home)
--   2. scan the box below (world axes), step forward one block, scan again
--   3. the world pattern shifted by the step: whichever of N/E/S/W explains
--      the second scan best is the way the robot faces
--   4. step back, undo any probe turns, turn to the home facing
-- Ambiguous (a flat featureless floor) or not on a charger -> refuse.
--
-- Facing numbers: 0 north (-z), 1 east (+x), 2 south (+z), 3 west (-x).
local M = {}

M.NAMES = { [0] = "north", "east", "south", "west" }
M.BY_NAME = { north = 0, east = 1, south = 2, west = 3 }
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = -1, 0, 1, 0 }

-- the scan box: x, z in -R..R, y in Y0..Y0+H-1 (below the robot, so the
-- robot itself is never in it); W*D*H <= 64 (the geolyzer's limit)
M.R, M.Y0, M.H = 2, -2, 2
local W = 2 * M.R + 1

local function at(scan, x, z, y)    -- scan value at box-relative (x, z, y)
  return scan[1 + (x + M.R) + W * ((z + M.R) + W * (y - M.Y0))]
end

-- pure: given the scan before and after one step along world facing f, how
-- badly does f explain it (mean |difference| over the overlap)
function M.score(before, after, f)
  local vx, vz = DX[f], DZ[f]
  local sum, n = 0, 0
  for y = M.Y0, M.Y0 + M.H - 1 do
    for z = -M.R, M.R do
      for x = -M.R, M.R do
        local ox, oz = x + vx, z + vz         -- the same world cell in `before`
        if ox >= -M.R and ox <= M.R and oz >= -M.R and oz <= M.R then
          sum = sum + math.abs(at(after, x, z, y) - at(before, ox, oz, y))
          n = n + 1
        end
      end
    end
  end
  return sum / n
end

-- pure: the facing that explains the step, or nil + why. Geolyzer noise is
-- small next to the robot; the best fit must be near-exact and clearly
-- better than every other direction.
function M.facingFromScans(before, after)
  local s = {}
  for f = 0, 3 do s[f] = M.score(before, after, f) end
  local best = 0
  for f = 1, 3 do if s[f] < s[best] then best = f end end
  local second = math.huge
  for f = 0, 3 do if f ~= best and s[f] < second then second = s[f] end end
  local detail = string.format("N %.2f E %.2f S %.2f W %.2f", s[0], s[1], s[2], s[3])
  if s[best] > 0.35 or second < s[best] * 2 + 0.25 then
    return nil, "ambiguous (" .. detail .. ")"
  end
  return best, detail
end

local function scanBox(geo)
  return geo.scan(-M.R, -M.R, M.Y0, W, W, M.H)
end

-- hardware: on the charger, find the world facing and turn to `home`
-- ("west" or 0..3). Returns true + message, or false + why (robot left
-- where it started, facing as it started).
function M.faceHome(robot, geo, sides, home)
  local want = type(home) == "number" and home or M.BY_NAME[home or "west"]
  assert(want, "unknown home facing " .. tostring(home))
  local below = geo.analyze(sides.down)
  if not (below and tostring(below.name):lower():find("charger")) then
    return false, "not on the charger (below: " .. tostring(below and below.name) .. ")"
  end
  local before = scanBox(geo)
  -- step forward; if blocked, turn right and try again (counting turns)
  local turns, moved = 0, false
  for _ = 1, 4 do
    if robot.forward() then moved = true; break end
    robot.turnRight(); turns = turns + 1
  end
  if not moved then
    for _ = 1, turns do robot.turnLeft() end
    return false, "can't step off the charger in any direction to probe the facing"
  end
  local after = scanBox(geo)
  local back = false
  for _ = 1, 10 do
    if robot.back() then back = true; break end
    os.sleep(1)
  end
  if not back then return false, "probe step: couldn't step back onto the charger" end
  local f, why = M.facingFromScans(before, after)
  for _ = 1, turns do robot.turnLeft() end
  if not f then return false, "facing probe " .. why end
  local start = (f - turns) % 4                -- right turns are clockwise
  local d = (want - start) % 4
  if d == 1 then robot.turnRight()
  elseif d == 2 then robot.turnRight(); robot.turnRight()
  elseif d == 3 then robot.turnLeft() end
  return true, string.format("started facing %s, turned %d to face %s (%s)",
    M.NAMES[start], d == 3 and -1 or d, M.NAMES[want], why), start
end

return M
