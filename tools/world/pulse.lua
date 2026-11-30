-- pulse x y z: put a redstone block at (x,y,z) for a second, then air (only if it was air)
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
if w.getBlockId(x, y, z) ~= 0 then print("not air, refusing"); return end
w.setBlock(x, y, z, 152, 0); os.sleep(1); w.setBlock(x, y, z, 0, 0)
print("pulsed")
