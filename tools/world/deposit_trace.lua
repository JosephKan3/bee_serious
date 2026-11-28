--[[
  deposit_trace.lua -- run ON THE ROBOT (from /home), robot idle on its
  Charger facing west. Runs legacy's REAL offload (offloadSurplus ->
  depositBeesAcrossStores -> depositIntoStoreList -> depositSelectedInto)
  with every inventory_controller / robot call it makes traced, to find why
  some bees come back "refused by every store" while the chest has room.

    deposit_trace [reserve]   -- reserve = extractReserve to force pressure
                                 (default 99: offload everything surplus)

  Writes /home/deposit_trace.log. Moves only bees legacy itself would move
  (surplus into storage). Flies home and restores facing at the end.
--]]
package.path = "/home/?.lua;" .. package.path
local args = { ... }
for name in pairs(package.loaded) do
  if name:match("^bee_") then package.loaded[name] = nil end
end
local component = require("component")
local serialization = require("serialization")
local robotLib = require("robot")
local L = require("bee_keeper_manager")
local Nav = require("bee_keeper_nav")
local config = require("bee_keeper_manager_config")

local log = assert(io.open("/home/deposit_trace.log", "w"))
local function out(...)
  local p = {}
  for i = 1, select("#", ...) do p[i] = tostring(select(i, ...)) end
  local line = table.concat(p, " ")
  print(line)
  log:write(line, "\n"); log:flush()
end

local f = assert(io.open("/home/bee_keeper_sites.dat", "r"))
local saved = serialization.unserialize(f:read("*a")); f:close()
config.sites = L.loadSites(saved.sites, config.siteOverrides)
config.storagePositions = config.storagePositions or saved.storagePositions
config.bankStoragePositions = config.bankStoragePositions or saved.bankStoragePositions
config.storagePos = config.storagePos or saved.storagePos
config.honeyStoragePos = config.honeyStoragePos or saved.honeyStoragePos
config.trashPos = config.trashPos or saved.trashPos
config.workingSlots = L.resolveWorkingSlots(config)
config.extractReserve = tonumber(args[1] or "") or 99
config.onStorageFull = function(_, pending)
  local parts = {}
  for _, e in ipairs(pending or {}) do parts[#parts + 1] = "s" .. tostring(e._slot) end
  out("ON_STORAGE_FULL pending:", table.concat(parts, ","))
end
Nav.setHome(nil)

-- trace hooks (component proxies are plain tables: wrap their fields)
local ic, rob = component.inventory_controller, component.robot
local realDrop, realSelect, realGet = ic.dropIntoSlot, rob.select, ic.getStackInSlot
local cur = { sel = nil, tries = 0, gets = 0, nilGets = 0 }
rob.select = function(s, ...)
  local r = realSelect(s, ...)
  if cur.sel then out(string.format("  (bee s%s: %d getStackInSlot [%d nil], %d drop tries)",
    tostring(cur.sel), cur.gets, cur.nilGets, cur.tries)) end
  cur = { sel = s, tries = 0, gets = 0, nilGets = 0 }
  local st = ic.getStackInInternalSlot(s)
  out(string.format("select(%s) -> %s   holds %s x%s  pos=%d,%d", tostring(s), tostring(r),
    st and st.label or "-", st and st.size or 0, Nav.getPos().x, Nav.getPos().z))
  return r
end
ic.getStackInSlot = function(side, s, ...)
  local r, why = realGet(side, s, ...)
  cur.gets = cur.gets + 1
  if r == nil then
    cur.nilGets = cur.nilGets + 1
    if why then out("  getStackInSlot", s, "-> nil,", why) end
  end
  return r, why
end
ic.dropIntoSlot = function(side, s, ...)
  local ok, why = realDrop(side, s, ...)
  cur.tries = cur.tries + 1
  if ok or cur.tries <= 3 or why then
    out(string.format("  dropIntoSlot(%s,%s) -> %s %s", tostring(side), tostring(s), tostring(ok), tostring(why)))
  end
  return ok, why
end

out("===== deposit_trace reserve=" .. config.extractReserve .. " stores=" .. #(config.storagePositions or {}))
local ok, res = pcall(L.offloadSurplus, config, {})
out("offloadSurplus ->", ok, res)
if cur.sel then out(string.format("  (bee s%s: %d getStackInSlot [%d nil], %d drop tries)",
  tostring(cur.sel), cur.gets, cur.nilGets, cur.tries)) end

ic.dropIntoSlot, rob.select, ic.getStackInSlot = realDrop, realSelect, realGet
out("home", Nav.gotoHome())
local delta = (1 - Nav.getFacing()) % 4
if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
out("restored facing (" .. delta .. " turn(s))")
log:close()
