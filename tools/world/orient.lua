-- orient.lua <westName> <eastName> <northName> <southName>
-- Turn a robot sitting on its charger back to its setup facing (WEST for
-- the test pens) when dead reckoning lost it: step forward one block,
-- read the block below with the geolyzer, step back, and turn by which
-- neighbour it saw. Pass the geolyzer names of the floor blocks west /
-- east / north / south of the charger (substring match).
-- Pen 2:  orient OpenComputers:cable ceramic lever OpenComputers:assembler
local robot = require("robot")
local geo = require("component").geolyzer
local sides = require("sides")
local a = { ... }
assert(#a == 4, "usage: orient <west> <east> <north> <south>")
assert(robot.forward(), "can't step forward")
local r = geo.analyze(sides.down)
assert(robot.back(), "can't step back: check the robot!")
local name = tostring(r and r.name)
print("ahead, below: " .. name)
local function has(p) return name:lower():find(p:lower(), 1, true) end
if has(a[1]) then print("already facing west")
elseif has(a[2]) then robot.turnAround(); print("was facing east: turned around")
elseif has(a[3]) then robot.turnLeft(); print("was facing north: turned left")
elseif has(a[4]) then robot.turnRight(); print("was facing south: turned right")
else print("unknown block: not turned") end
