-- dumpcargo.lua <x> <z> [keep label...]: on the robot, from its charger:
-- probe the facing, fly to Nav (x, z) and drop every cargo stack into the
-- inventory below (except stacks whose label is listed), then fly home and
-- face the home facing again. For a pen reset: dump the cargo into a chest,
-- then wipe the chest with the Debug Card.
package.path = "/home/?.lua;" .. package.path
local component = require("component")
local sides = require("sides")
local robot = require("robot")
local Nav = require("bee_keeper_nav")
local config = require("bee_keeper_manager_config")
local a = { ... }
local x, z = tonumber(a[1]), tonumber(a[2])
assert(x and z, "usage: dumpcargo <x> <z> [keep label...]")
local keep = {}
for i = 3, #a do keep[a[i]] = true end
local ok, why = require("mc.world.orient").faceHome(robot, component.geolyzer, sides, config.homeFacing or "west")
assert(ok, "facing probe: " .. tostring(why))
print("[orient] " .. why)
Nav.setHome(nil)
assert(Nav.gotoXZ(x, z), "could not reach " .. x .. "," .. z)
local ic, n, kept = component.inventory_controller, 0, 0
for s = 1, robot.inventorySize() do
  local st = ic.getStackInInternalSlot(s)
  if st then
    if keep[st.label] then kept = kept + 1
    else
      robot.select(s)
      if robot.dropDown() then n = n + 1 else print("slot " .. s .. ": drop refused (" .. st.label .. ")") end
    end
  end
end
robot.select(1)
assert(Nav.gotoHome(), "could not get home")
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robot.turnLeft() else for _ = 1, delta do robot.turnRight() end end
print(string.format("dropped %d stack(s), kept %d", n, kept))
