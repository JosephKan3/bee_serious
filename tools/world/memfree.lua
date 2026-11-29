-- memfree.lua: print free/total RAM after letting the GC settle, plus the
-- biggest leftovers in package.loaded (modules kept across programs).
local computer = require("computer")
local best = 0
for _ = 1, 10 do os.sleep(0.05); best = math.max(best, computer.freeMemory()) end
print(string.format("free %d KiB of %d", best // 1024, computer.totalMemory() // 1024))
local names = {}
for k in pairs(package.loaded) do names[#names + 1] = k end
table.sort(names)
print("package.loaded: " .. table.concat(names, " "))
local g = {}
for k, v in pairs(_G) do if type(v) == "table" and not package.loaded[k] then g[#g + 1] = tostring(k) end end
table.sort(g)
print("_G tables: " .. table.concat(g, " "))
