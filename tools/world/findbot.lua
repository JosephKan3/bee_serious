-- findbot.lua: list OpenComputers robot blocks (id 2745) around the pen. Read-only.
local w = require("component").debug.getWorld()
local n = 0
for y = 76, 84 do
  for x = -223, -212 do
    for z = -17, -3 do
      if w.getBlockId(x, y, z) == 2745 then print("robot at", x, y, z); n = n + 1 end
    end
  end
end
print(n .. " robot(s) found")
