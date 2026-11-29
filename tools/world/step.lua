-- step.lua: raw robot moves for recovery, e.g. `step f f r f` (f=forward,
-- b=back, l=turnLeft, r=turnRight, u=up, d=down). Prints each result.
local robot = require("robot")
local map = { f = robot.forward, b = robot.back, l = robot.turnLeft, r = robot.turnRight, u = robot.up, d = robot.down }
for _, c in ipairs({ ... }) do
  local fn = map[c]
  print(c, fn and tostring(fn()) or "unknown")
end
