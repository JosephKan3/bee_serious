-- zline x y z1 z2 <blockId> [go] (Debug Card): a line of one block along Z at
-- (x, y), e.g. the OC cable (2719) that powers a cloned pen from its
-- neighbour (pen3clone did pen 3's at Y 75 under X -222). Only air cells are
-- filled; dry run unless the last arg is go.
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z1, z2, id = tonumber(a[1]), tonumber(a[2]), tonumber(a[3]), tonumber(a[4]), tonumber(a[5])
assert(x and y and z1 and z2 and id, "usage: zline x y z1 z2 blockId [go]")
local GO = a[6] == "go"
local n, skip = 0, 0
for z = math.min(z1, z2), math.max(z1, z2) do
  local cur = w.getBlockId(x, y, z)
  if cur == 0 then
    n = n + 1
    if GO then w.setBlock(x, y, z, id, 0) end
  elseif cur ~= id then skip = skip + 1; print("not air, kept: " .. x .. " " .. y .. " " .. z .. " id " .. cur) end
end
print(("%s %d block(s), %d skipped"):format(GO and "placed" or "would place", n, skip))
