--[[
  mc/setup.lua -- the one-time area scan for a new bee robot.

  Put the robot ON ITS CHARGER first: the charger is (0,0) of the area and
  where it parks and recharges. The scan asks for the area's size (blocks
  along X and Z from the charger), flies the border so you can check it,
  then sweeps it and asks what each chest is for:
    h honey   p products   s bee storage   b bee bank
    o output  i input      m menu          r request
  (Enter takes the suggested role.) A lever on the block next to a redstone
  lamp by the charger is found by itself later.
  The result is saved to /home/bee_keeper_sites.dat. Run mc/setup again
  (type 'rescan') to redo it.
--]]
package.path = "/home/?.lua;" .. package.path
local shell = require("shell")
shell.setWorkingDirectory("/home")

local config = require("bee_keeper_manager_config")
local Setup = require("bee_keeper_setup")

print("Bee area setup")
print("The robot must be on its charger now.")
print("")
local saved = Setup.run(config)
if not (saved and saved.sites and #saved.sites > 0) then
  print("No apiaries saved: the robot can't breed yet. Run mc/setup again.")
  return false
end
print(string.format("Saved %d apiaries. Type mc/boot to start breeding.", #saved.sites))
return true
