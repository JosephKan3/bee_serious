-- airblk x y z: set one cell to air (Debug Card), printing what was there
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
print("was", w.getBlockId(x, y, z), w.getMetadata(x, y, z))
print("air", tostring(w.setBlock(x, y, z, 0, 0)))
