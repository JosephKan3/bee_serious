-- slot_cache: the robot's own inventory read once until a call may change it
package.path = "./?.lua;" .. package.path

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name) else
    failures = failures + 1
    print("FAIL " .. name .. (detail and (" -- " .. tostring(detail)) or ""))
  end
end

local inv = { [1] = { name = "honey", size = 10 }, [3] = { name = "Forestry:beeDroneGE", size = 4,
  individual = { active = { species = "Common" } } } }
local reads, selects, sizes = 0, 0, 0
local ic = {
  address = "ic-1",
  getStackInInternalSlot = function(s) reads = reads + 1; local v = inv[s]; return v and { name = v.name, size = v.size, individual = v.individual } end,
  getStackInSlot = function() return nil end,
  dropIntoSlot = function() inv[3] = nil; return true end,
  suckFromSlot = function() inv[9] = { name = "x", size = 1 }; return 1 end,
}
local robot = {
  address = "rb-1",
  select = function(s) selects = selects + 1; return s end,
  inventorySize = function() sizes = sizes + 1; return 16 end,
  move = function() return true end,
  transferTo = function(t) inv[t], inv[5] = inv[5], nil; return true end, -- from slot 5 (the test selects it)
}
package.loaded["component"] = {
  list = function()
    local l = { ["ic-1"] = "inventory_controller", ["rb-1"] = "robot" }
    return next, l, nil
  end,
  inventory_controller = ic, robot = robot,
}

local SC = require("mc.world.slot_cache")
check("install wraps the proxies", SC.install(true))
local a = ic.getStackInInternalSlot(3)
local b = ic.getStackInInternalSlot(3)
check("second read of an untouched slot is a hit (1 real read)", reads == 1 and b.size == 4, reads)
b.size = 99; b.individual.active.species = "X"
local c = ic.getStackInInternalSlot(3)
check("callers get copies: mutating one doesn't poison the cache", c.size == 4 and c.individual.active.species == "Common")
check("empty slots are cached too", ic.getStackInInternalSlot(7) == nil and ic.getStackInInternalSlot(7) == nil and reads == 2, reads)
robot.move(); ic.getStackInSlot(0, 1)
ic.getStackInInternalSlot(3)
check("read-only calls (move, external peek) keep the cache", reads == 2, reads)
robot.select(3)
ic.getStackInInternalSlot(1)                       -- cached honey slot
local rr = reads
ic.dropIntoSlot(0, 1)
check("a drop from the selected slot forgets that slot: the next read is real and fresh",
  ic.getStackInInternalSlot(3) == nil and reads == rr + 1, reads - rr)
check("...and keeps the other slots cached", ic.getStackInInternalSlot(1) ~= nil and reads == rr + 1, reads - rr)
ic.getStackInInternalSlot(9); ic.getStackInInternalSlot(1)
rr = reads
ic.suckFromSlot(0, 2)
check("a suck (can spill into any slot) forgets everything",
  ic.getStackInInternalSlot(9) ~= nil and ic.getStackInInternalSlot(1) ~= nil and reads == rr + 2, reads - rr)
inv[5] = { name = "y", size = 2 }
robot.select(5)
ic.getStackInInternalSlot(5); ic.getStackInInternalSlot(6); ic.getStackInInternalSlot(1)
rr = reads
robot.transferTo(6)
check("transferTo forgets the selected slot and its target only",
  ic.getStackInInternalSlot(6) ~= nil and ic.getStackInInternalSlot(5) == nil
  and ic.getStackInInternalSlot(1) ~= nil and reads == rr + 2, reads - rr)
selects = 0
robot.select(4); robot.select(4); robot.select(5)
check("select of the already-selected slot is skipped", selects == 2, selects)
robot.inventorySize(); robot.inventorySize()
check("inventorySize asked once", sizes == 1, sizes)
-- a second install (next mc/run, module reloaded) doesn't double-wrap
package.loaded["mc.world.slot_cache"] = nil
local SC2 = require("mc.world.slot_cache")
SC2.install(true)
local r0 = reads
ic.getStackInInternalSlot(1); ic.getStackInInternalSlot(1)
check("reinstall after a module reload: one wrapper, still caching", reads == r0 + 1, reads - r0)
SC2.install(false)
local r1 = reads
ic.getStackInInternalSlot(1); ic.getStackInInternalSlot(1)
check("disabled (config.slotCache = false): every read is real", reads == r1 + 2, reads - r1)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
