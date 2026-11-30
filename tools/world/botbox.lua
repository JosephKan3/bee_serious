-- botbox x0 x1 y0 y1 z0 z1: list robot blocks (id 2745) in a box
local w = require("component").debug.getWorld()
local a = {...}
local n = {}
for i = 1, 6 do n[i] = tonumber(a[i]) end
for y = n[3], n[4] do for x = n[1], n[2] do for z = n[5], n[6] do
  if w.getBlockId(x, y, z) == 2745 then print("robot at", x, y, z) end
end end os.sleep(0) end
print("done")
