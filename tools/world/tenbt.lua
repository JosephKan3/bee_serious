-- tenbt x y z: print a tile entity's top-level NBT (scalars) and the block id/meta
local w = require("component").debug.getWorld()
local a = { ... }
local x, y, z = tonumber(a[1]), tonumber(a[2]), tonumber(a[3])
print("block", w.getBlockId(x, y, z), w.getMetadata(x, y, z))
local ok, t = pcall(w.getTileNBT, x, y, z)
if not (ok and t and t.value) then print("no tile"); return end
for k, v in pairs(t.value) do
  if type(v.value) ~= "table" then print(k, tostring(v.value)) end
end
