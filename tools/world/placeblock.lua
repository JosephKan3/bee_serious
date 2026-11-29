-- placeblock.lua: place a block via the Debug Card ONLY where there is air,
-- e.g. `placeblock 1 0 -218 78 -15` (id meta x y z). Never replaces a block.
local w = require("component").debug.getWorld()
local id, meta, x, y, z = ...
id, meta, x, y, z = tonumber(id), tonumber(meta), tonumber(x), tonumber(y), tonumber(z)
local cur = w.getBlockId(x, y, z)
if cur ~= 0 then print("not air (id " .. cur .. "): nothing placed"); return end
print(tostring(w.setBlock(x, y, z, id, meta)), "now id", w.getBlockId(x, y, z))
