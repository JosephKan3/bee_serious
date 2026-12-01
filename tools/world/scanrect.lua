-- scanrect.lua <x0> <x1> <z0> <z1> [save]
-- Non-interactive site scan of ANY rectangle in Nav coordinates (the
-- robot's home = (0,0), so x0/z0 may be negative: the legacy setup scan
-- only sweeps 0..w-1 x 0..d-1 forward of home). Run it on the robot from
-- its charger, in /home. Uses the legacy Setup.classifyBlock + config
-- block-name lists, prints what it found and, with "save", writes
-- /home/bee_keeper_sites.dat in the legacy setup format (no dedicated
-- bankStoragePositions: mc/run takes config.bankStore instead).
package.path = "/home/?.lua;" .. package.path
local component = require("component")
local sides = require("sides")
local serialization = require("serialization")
local Nav = require("bee_keeper_nav")
local Setup = require("bee_keeper_setup")
local config = require("bee_keeper_manager_config")

local a = { ... }
local x0, x1, z0, z1 = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4])
assert(x0 and x1 and z0 and z1, "usage: scanrect x0 x1 z0 z1 [save]")
local SAVE = a[5] == "save"

local geo, ic, down = component.geolyzer, component.inventory_controller, sides.down
-- the scan's frame is the robot's facing: probe the real one first and turn
-- to config.homeFacing (mc/world/orient), or the whole map comes out rotated
do
  local ok, why = require("mc.world.orient").faceHome(require("robot"), geo, sides, config.homeFacing or "west")
  assert(ok, "facing probe: " .. tostring(why) .. " -- put the robot on its charger")
  print("[orient] " .. why)
end
Nav.setHome(nil)
local found = { apiary = {}, storage = {}, honey = {}, trash = {} }
local n = 0
for x = x0, x1 do
  local zs, ze, st = z0, z1, 1
  if (x - x0) % 2 == 1 then zs, ze, st = z1, z0, -1 end
  for z = zs, ze, st do
    if Nav.gotoXZ(x, z) then
      local r = geo.analyze(down)
      local okN, invName = pcall(ic.getInventoryName, down)
      local okS, invSize = pcall(ic.getInventorySize, down)
      local cat = Setup.classifyBlock(config, r and r.name, okN and invName or nil, okS and invSize or nil)
      -- the charger / assembler are inventories too: never bee storage
      if cat == "storage" and tostring(r and r.name):find("^OpenComputers:") then cat = nil end
      if cat then
        table.insert(found[cat], { x = x, z = z })
        print(string.format("(%d,%d) %s  %s", x, z, cat, tostring(r and r.name)))
      end
      n = n + 1
    else
      print(string.format("(%d,%d) unreachable", x, z))
    end
  end
end
Nav.gotoXZ(0, 0)
-- back to the startup facing (Nav.gotoXZ doesn't restore it; the next
-- Nav.setHome assumes it): else a second run scans a rotated rectangle
local robotLib = require("robot")
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
print(string.format("scanned %d cells: %d apiaries, %d storage, %d honey, %d trash", n,
  #found.apiary, #found.storage, #found.honey, #found.trash))

if SAVE then
  local sites = {}
  for i, s in ipairs(found.apiary) do sites[i] = { name = "site" .. i, x = s.x, z = s.z, mode = "traitmax" } end
  local saved = { sites = sites, storagePositions = found.storage, storagePos = found.storage[1],
    honeyStoragePos = found.honey[1], trashPos = found.trash[1],
    width = x1 - x0 + 1, depth = z1 - z0 + 1 }
  local f = assert(io.open("/home/bee_keeper_sites.dat", "w"))
  f:write(serialization.serialize(saved))
  f:close()
  print("saved /home/bee_keeper_sites.dat")
end
