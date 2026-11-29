--[[
  gohome.lua -- run ON THE ROBOT after a crashed program left it away from
  the Charger. OpenOS keeps package.loaded across programs in one boot, so
  the CACHED bee_keeper_nav still knows where the robot is (dead reckoning)
  as long as nothing reloaded it. This reuses that module (it must NOT
  clear package.loaded) to fly home and turn back to the startup facing.
--]]
package.path = "/home/?.lua;" .. package.path
local cached = package.loaded["bee_keeper_nav"] ~= nil
local Nav = require("bee_keeper_nav")
local robotLib = require("robot")
local p = Nav.getPos()
print("nav module cached: " .. tostring(cached) .. "  pos=" .. p.x .. "," .. p.z .. "  facing=" .. tostring(Nav.getFacing()))
if not cached then
  print("!! nav was not cached (rebooted?): position unknown, NOT moving")
  return
end
print("home: " .. tostring(Nav.gotoHome()))
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
print("restored startup facing (" .. delta .. " turn(s))")
