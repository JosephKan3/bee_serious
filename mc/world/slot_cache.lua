--[[
  slot_cache.lua — the robot's own inventory, read once instead of once a
  question (2026-12-01 timing: inventory_controller.getStackInInternalSlot
  is NOT a direct call, it costs a whole game tick, 50 ms; a round made
  1400-2150 of them = 69-108 s, more than half of every round).

  Installed IN PLACE on the component proxies (legacy code reaches them
  through component.* directly), once per boot:
    * inventory_controller.getStackInInternalSlot(slot) -> cached per slot
    * robot.inventorySize()                              -> cached (fixed)
    * robot.select(slot)                                 -> skipped when that
                                                            slot is already selected
  The cache is dropped by EVERY other component call that is not known to be
  read-only (suck, drop, transferTo, beekeeper.analyze, swing, ...), so it can
  only ever answer for an inventory nothing has touched since it was read.

  Proxies and the os table outlive mc/run (it reloads modules each start):
  the per-boot wrappers are thin and call shared.call, which every module
  load replaces, so a new build's logic takes over without a reboot, and no
  run's state is captured (see memory: OC globals outlive runs).
--]]
local M = {}

local shared = rawget(os, "__beeSlotCache")
if not shared then shared = { wrapped = {} }; rawset(os, "__beeSlotCache", shared) end
M.shared = shared

-- read-only methods: calling them keeps the cache
local READ_ONLY = {
  inventory_controller = {
    getStackInSlot = true, getInventorySize = true, getInventoryName = true,
    getSlotStackSize = true, getSlotMaxStackSize = true, compareStacks = true,
    areStacksEquivalent = true, isEquivalentTo = true, getItemInventorySize = true,
    compareToDatabase = true, getAllStacks = true,
  },
  robot = {
    inventorySize = true, count = true, space = true, detect = true,
    durability = true, move = true, turn = true, name = true,
    getLightColor = true, setLightColor = true, compareTo = true, compare = true,
  },
  geolyzer = true, navigation = true, computer = true, modem = true,
  tunnel = true, internet = true, gpu = true, screen = true, keyboard = true,
  filesystem = true, eeprom = true,
}
M.READ_ONLY = READ_ONLY

-- calls that change only the selected slot (transferTo: + its target)
local SELECTED_ONLY = {
  inventory_controller = { dropIntoSlot = true, equip = true },
  robot = { drop = true, transferTo = true },
}
M.SELECTED_ONLY = SELECTED_ONLY

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = deepCopy(x) end
  return c
end

function M.reset()
  shared.slots = {}        -- [slot] = stack | false (empty)
  shared.selected = nil
  shared.stats = { hits = 0, misses = 0, drops = 0, selectsSkipped = 0 }
end
if not shared.slots then M.reset() end

-- the logic every wrapper routes through (replaced on each module load)
shared.call = function(ctype, method, orig, ...)
  if not shared.enabled then return orig(...) end
  if ctype == "inventory_controller" and method == "getStackInInternalSlot" then
    local slot = ...
    if type(slot) ~= "number" then return orig(...) end
    local v = shared.slots[slot]
    if v ~= nil then
      shared.stats.hits = shared.stats.hits + 1
      return v and deepCopy(v) or nil
    end
    shared.stats.misses = shared.stats.misses + 1
    local st = orig(slot)
    shared.slots[slot] = st and deepCopy(st) or false
    return st
  end
  if ctype == "robot" and method == "inventorySize" then
    if not shared.invSize then shared.invSize = orig(...) end
    return shared.invSize
  end
  if ctype == "robot" and method == "select" then
    local slot = ...
    if type(slot) == "number" and shared.selected == slot then
      shared.stats.selectsSkipped = shared.stats.selectsSkipped + 1
      return slot
    end
    local r = orig(...)
    if type(slot) == "number" then shared.selected = r end
    return r
  end
  -- calls that only take from the SELECTED slot (and, transferTo, put into
  -- its target): forget just those slots. Sucks can spill into any slot and
  -- beekeeper calls touch the honey slot too: those forget everything.
  local sel = SELECTED_ONLY[ctype] and SELECTED_ONLY[ctype][method]
  if sel and shared.selected then
    shared.slots[shared.selected] = nil
    if method == "transferTo" then
      local target = ...
      if type(target) == "number" then shared.slots[target] = nil else shared.slots = {} end
    end
    return orig(...)
  end
  local ro = READ_ONLY[ctype]
  if not (ro == true or (type(ro) == "table" and ro[method])) then
    -- may have changed the inventory: forget everything (selected stays)
    if next(shared.slots) then shared.slots = {}; shared.stats.drops = shared.stats.drops + 1 end
  end
  return orig(...)
end

-- wrap every method of one proxy, once per boot (keyed by proxy address)
-- an alveary pen's side remap (mc/stage2/side_remap) puts a thin table in
-- front of the proxy (own fields = only the remapped methods, the rest via
-- __index). Wrapping THAT left getStackInInternalSlot uncached (Kenny,
-- 2026-12-02: "slot cache: 0 hits, 0 misses", 120 s a round of cargo reads):
-- always wrap the real proxy underneath.
local function realProxy(p)
  local mt = getmetatable(p)
  if rawget(p, "address") == nil and mt and type(mt.__index) == "table" then return mt.__index end
  return p
end
M._realProxy = realProxy

local FLAG = "__beeSlotCached"
local function wrapProxy(p, ctype)
  p = realProxy(p)
  -- flag on the proxy itself (once per boot: proxies outlive mc/run); the
  -- old address key also matched the remap wrapper and so blocked the real one
  if rawget(p, FLAG) then return false end
  local names = {}
  for k, v in pairs(p) do
    local mt = type(v) == "table" and getmetatable(v)
    if type(v) == "function" or (mt and mt.__call) then names[#names + 1] = k end
  end
  for _, k in ipairs(names) do
    local orig, method = p[k], k
    p[k] = function(...) return shared.call(ctype, method, orig, ...) end
  end
  rawset(p, FLAG, true)
  return true
end
M._wrapProxy = wrapProxy

-- every component the robot has, through its primary proxy
function M.install(enabled)
  shared.enabled = enabled ~= false
  M.reset()
  local okC, component = pcall(require, "component")
  if not (okC and type(component) == "table" and type(component.list) == "function") then return false end
  local types = {}
  local okL = pcall(function() for _, t in component.list() do types[t] = true end end)
  if not okL then return false end
  for t in pairs(types) do
    local okP, p = pcall(function() return component[t] end)
    if okP and type(p) == "table" then wrapProxy(p, t) end
  end
  return true
end

function M.report()
  local s = shared.stats or {}
  return string.format("slot cache: %d hits, %d misses, %d drops, %d selects skipped",
    s.hits or 0, s.misses or 0, s.drops or 0, s.selectsSkipped or 0)
end

return M
