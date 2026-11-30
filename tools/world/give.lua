-- give name count damage x y z side: insert an item into the inventory at (x,y,z)
local w = require("component").debug.getWorld()
local a = { ... }
print(w.insertItem(a[1], tonumber(a[2]), tonumber(a[3]), "", tonumber(a[4]), tonumber(a[5]), tonumber(a[6]), tonumber(a[7])))
