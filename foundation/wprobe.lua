-- wprobe.lua: what Watson has (components, inventory, tool) and what is
-- around him (geolyzer analyze of the 6 sides).
local component = require("component")
local robot = require("robot")
local sides = require("sides")
for addr, kind in component.list() do print(kind, addr:sub(1, 8)) end
print("inventory size", robot.inventorySize())
local ic = component.inventory_controller
if ic then
  local tool = ic.getStackInInternalSlot and nil
  for s = 1, robot.inventorySize() do
    local st = ic.getStackInInternalSlot(s)
    if st then print("slot " .. s, st.name, st.damage, st.size, st.label) end
  end
  local eq = ic.equip and nil
end
local geo = component.geolyzer
if geo then
  for _, sd in ipairs({ "down", "up", "front", "back" }) do
    local ok, r = pcall(geo.analyze, sides[sd])
    print(sd, ok and r and r.name or "?", ok and r and r.metadata or "")
  end
end
