--[[
  deposit_probe.lua -- run ON THE ROBOT (from /home), robot idle on its
  Charger facing west. Reproduces legacy's deposit of ONE cargo slot into a
  storage chest and prints what OC says at every step, including the
  reason string dropIntoSlot returns on failure (legacy throws it away).

    deposit_probe <cargoSlot> [x z]     -- default chest (0,3)

  Tries, in order: (1) dropIntoSlot into the first few EMPTY chest slots,
  (2) a plain robot.dropDown(). A success moves the bee into the chest
  (normal storage, harmless). Flies home and restores facing at the end.
--]]
package.path = "/home/?.lua;" .. package.path
local args = { ... }
local component = require("component")
local sides = require("sides")
local robotLib = require("robot")
local ic = component.inventory_controller
local Nav = require("bee_keeper_nav")

local slot = tonumber(args[1] or "") or 21
local tx, tz = tonumber(args[2] or "") or 0, tonumber(args[3] or "") or 3
local log = io.open("/home/deposit_probe.log", "a")
local function out(...)
  local p = {}
  for i = 1, select("#", ...) do p[i] = tostring(select(i, ...)) end
  local line = table.concat(p, " ")
  print(line)
  if log then log:write(line, "\n"); log:flush() end
end

out("===== deposit_probe slot " .. slot .. " -> (" .. tx .. "," .. tz .. ") " .. os.time())
Nav.setHome(nil)
local st = ic.getStackInInternalSlot(slot)
out("cargo", slot, st and st.name, st and st.label, "size", st and st.size,
  "maxSize", st and st.maxSize, "dmg", st and st.damage, "hasTag", st and st.hasTag)
out("selected before", robotLib.select())
out("select ->", robotLib.select(slot), "now", robotLib.select())

out("goto", Nav.gotoXZ(tx, tz))
local size = ic.getInventorySize(sides.down)
out("chest", ic.getInventorySize and "size", size)

local done, tried = false, 0
for s = 1, (size or 0) do
  local e = ic.getStackInSlot(sides.down, s)
  if e == nil or e.name == nil then
    local ok, why = ic.dropIntoSlot(sides.down, s)
    out("dropIntoSlot", s, e and "(phantom stack: size=" .. tostring(e.size) .. ")" or "(nil)", "->", ok, why)
    tried = tried + 1
    if ok then done = true; break end
    if tried >= 5 then break end
  end
end
if not done then
  local ok, why = robotLib.dropDown()
  out("robot.dropDown ->", ok, why)
end
local after = ic.getStackInInternalSlot(slot)
out("cargo slot after:", after and (after.label .. " x" .. after.size) or "empty")

out("home", Nav.gotoHome())
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
out("restored facing (" .. delta .. " turn(s))")
if log then log:close() end
