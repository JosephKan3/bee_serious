-- areascan x0 x1 y0 y1 z0 z1 [out]: Debug Card dump of every non-air block in
-- a box: "x y z id meta [tileId]" one per line, to /home/manhat/<out or
-- areascan.txt>. Block names: map the ids with the FML registry (level.dat).
local w = require("component").debug.getWorld()
local a = { ... }
local n = {}
for i = 1, 6 do n[i] = assert(tonumber(a[i]), "usage: areascan x0 x1 y0 y1 z0 z1 [out]") end
local f = assert(io.open("/home/manhat/" .. (a[7] or "areascan.txt"), "w"))
local c = 0
for y = math.min(n[3], n[4]), math.max(n[3], n[4]) do
  for x = math.min(n[1], n[2]), math.max(n[1], n[2]) do
    for z = math.min(n[5], n[6]), math.max(n[5], n[6]) do
      local id = w.getBlockId(x, y, z)
      if id ~= 0 then
        local ok, t = pcall(w.getTileNBT, x, y, z)
        local tid = ok and t and t.value and t.value.id and tostring(t.value.id.value) or ""
        f:write(string.format("%d %d %d %d %d %s\n", x, y, z, id, w.getMetadata(x, y, z), tid))
        c = c + 1
      end
    end
  end
  os.sleep(0)
end
f:close()
print(c .. " blocks")
