-- beeprobe.lua: run ON BILLY while he is idle. Flies over a storage chest
-- (grid x z), prints the parsed genome of every bee of a species there, then
-- flies home. e.g. `beeprobe Rocky 0 3`
package.path = "/home/?.lua;" .. package.path
local component = require("component")
local ic = component.inventory_controller
local sides = require("sides")
local Nav = require("bee_keeper_nav")
local sp, gx, gz = ...
gx, gz = tonumber(gx or 0), tonumber(gz or 3)
Nav.setHome()
assert(Nav.gotoXZ(gx, gz), "nav failed")
local n = ic.getInventorySize(sides.down) or 0
for s = 1, n do
  local st = ic.getStackInSlot(sides.down, s)
  local ind = st and st.individual
  if ind and ind.active and ind.active.species and tostring(ind.active.species.name):find(sp) then
    local a, i = ind.active, ind.inactive
    print(string.format("slot %d %s x%d analyzed=%s", s, st.label, st.size, tostring(ind.isAnalyzed)))
    for _, k in ipairs({ "speed", "lifespan", "fertility", "temperatureTolerance", "humidityTolerance", "nocturnal",
                         "tolerantFlyer", "caveDwelling", "flowerProvider", "flowering", "territory", "effect" }) do
      local v = a[k]
      if type(v) == "table" then v = v.uid or v.name or "?" end
      print("  " .. k .. " = " .. tostring(v))
    end
  end
end
print("home", tostring(Nav.gotoHome()))
-- back to the startup facing (the next run's Nav.setHome assumes it)
local robotLib = require("robot")
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
