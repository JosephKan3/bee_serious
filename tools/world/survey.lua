-- survey x0 x1 z0 z1 y0 y1 [file]: per-layer map of block ids (rows = z,
-- cols = x); '.' air. Writes to /home/manhat/<file> (default survey.txt).
local w = require("component").debug.getWorld()
local a = {...}
local n = {}
for i = 1, 6 do n[i] = tonumber(a[i]) end
local f = io.open("/home/manhat/" .. (a[7] or "survey.txt"), "w")
local legend = {}
for y = n[5], n[6] do
  f:write("== y" .. y .. "  x " .. n[1] .. ".." .. n[2] .. "\n")
  for z = n[3], n[4] do
    local row = {}
    for x = n[1], n[2] do
      local id = w.getBlockId(x, y, z)
      if id == 0 then row[#row + 1] = "    ." else
        row[#row + 1] = string.format("%5d", id)
        legend[id] = legend[id] or w.getMetadata(x, y, z)
      end
    end
    f:write(string.format("z%4d", z) .. table.concat(row) .. "\n")
  end
  os.sleep(0)
end
f:close()
print("survey written")
