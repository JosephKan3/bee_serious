-- walk <dx> <dz> <facing>: move the robot by a world offset in its own
-- y plane, then face WEST. facing = the robot's current facing as N/E/S/W
-- (read it with the Debug Card: moverobot dry run prints oc:yaw, where
-- 2=N 3=S 4=W 5=E). X first, then Z. Used to bring a robot home onto its
-- charger cell after a world restart left it mid-trip.
local robot = require("robot")
local a = { ... }
local dx, dz, f = tonumber(a[1]), tonumber(a[2]), a[3]
local idx = { N = 0, E = 1, S = 2, W = 3 }
local cur = assert(idx[f], "usage: walk dx dz N|E|S|W")
local function face(t)
  local d = (t - cur) % 4
  if d == 1 then robot.turnRight() elseif d == 2 then robot.turnAround() elseif d == 3 then robot.turnLeft() end
  cur = t
end
local function go(n, pos, neg)
  if n == 0 then return true end
  face(n > 0 and pos or neg)
  for i = 1, math.abs(n) do
    local ok, why = robot.forward()
    if not ok then print("blocked after " .. (i - 1) .. ": " .. tostring(why)); return false end
  end
  return true
end
local ok = go(dx, 1, 3) and go(dz, 2, 0)
face(3)
print(ok and "home, facing west" or "stopped early, facing west")
