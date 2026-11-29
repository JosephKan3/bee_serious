-- penmap.lua: print block ids of the pen (x -223..-213, z -17..-7) per layer
-- y = 77..79, read-only. "." = air.
local w = require("component").debug.getWorld()
for y = 77, 79 do
  print("y=" .. y .. "   (rows z, cols x -223..-213)")
  for z = -17, -7 do
    local row = {}
    for x = -223, -213 do
      local id = w.getBlockId(x, y, z)
      row[#row + 1] = id == 0 and "    ." or string.format("%5d", id)
    end
    print(string.format("%4d %s", z, table.concat(row)))
  end
end
