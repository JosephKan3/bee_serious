--[[
  mc/stage2/side_remap.lua -- an alveary is touched from its SIDE (dy +1,
  facing it), but the breeding code (legacy manager, robot_world, features)
  talks to a housing below itself (sides.down). While mc/stage2/nav2 says the
  robot is at an alveary, every side-taking call on the inventory controller,
  the beekeeper upgrade and the geolyzer, and the robot's *Down item calls,
  go to the FRONT instead. Chests are still reached below (dy 0, not at an
  alveary), so nothing changes there.

  install(component, robotLib, nav) wraps the primary proxies in place
  (rawset on the component library) and returns restore(). The wrappers are
  globals in OpenOS (they outlive the program): restore() runs at the end of
  mc/run, and install() first undoes any wrapper a crashed run left.
--]]
local M = {}

local DOWN, FRONT = 0, 3

-- methods whose FIRST argument is a side
M.SIDED = {
  inventory_controller = { "getInventorySize", "getStackInSlot", "getAllStacks", "getInventoryName",
    "dropIntoSlot", "suckFromSlot", "getSlotStackSize", "getSlotMaxStackSize", "compareStackToDatabase",
    "store", "compareStacks", "areStacksEquivalent", "isEquivalentTo" },
  beekeeper = { "getBeeParents" },
  geolyzer = { "analyze", "detect" },
}
M.ROBOT = { suckDown = "suck", dropDown = "drop", compareDown = "compare", detectDown = "detect" }

local KEY = "__stage2_remap_saved"

function M.restore(component, robotLib)
  local saved = rawget(component, KEY)
  if saved then
    -- back to what was raw there before (nil on OpenOS: the primary lookup)
    for name in pairs(M.SIDED) do rawset(component, name, saved[name]) end
    rawset(component, KEY, nil)
  end
  local rs = rawget(robotLib, KEY)
  if rs then
    for k, fn in pairs(rs) do robotLib[k] = fn end
    rawset(robotLib, KEY, nil)
  end
end

function M.install(component, robotLib, nav)
  M.restore(component, robotLib)
  local function remap(side)
    if side == DOWN and nav.atAlveary() then return FRONT end
    return side
  end
  local raw = {}
  for name in pairs(M.SIDED) do raw[name] = rawget(component, name) end
  rawset(component, KEY, raw)
  for name, methods in pairs(M.SIDED) do
    local ok, real = pcall(function() return component[name] end)
    if ok and real then
      local w = setmetatable({}, { __index = real })
      for _, m in ipairs(methods) do
        if real[m] then
          local fn = real[m]
          w[m] = function(side, ...) return fn(remap(side), ...) end
        end
      end
      rawset(component, name, w)
    end
  end
  -- OpenComputers' beekeeper upgrade does not see an alveary as a bee
  -- housing ("No bee housing found", Kenny 2026-12-02), but the alveary's
  -- inventory takes a princess in slot 1 and drones in slot 2 by
  -- dropIntoSlot. At an alveary the four housing calls are emulated with the
  -- inventory controller. Forestry never lets the queen / drone slots be
  -- emptied from outside, so a swap only works into an EMPTY slot (or onto
  -- the same drones): an occupied queen slot = busy (false), like a live queen.
  local realIc = component.inventory_controller
  local bk = rawget(component, "beekeeper")
  if bk and realIc then
    local function selectedStack()
      local sel = robotLib.select()
      return sel, realIc.getStackInInternalSlot(sel)
    end
    local real = {}
    for _, m in ipairs({ "swapQueen", "swapDrone", "canWork", "getBeeProgress" }) do real[m] = bk[m] end
    bk.swapQueen = function(side, ...)
      if not (side == DOWN and nav.atAlveary()) then return real.swapQueen(side, ...) end
      local _, st = selectedStack()
      if not st or realIc.getStackInSlot(FRONT, 1) then return false end
      return realIc.dropIntoSlot(FRONT, 1, 1) and true or false
    end
    bk.swapDrone = function(side, ...)
      if not (side == DOWN and nav.atAlveary()) then return real.swapDrone(side, ...) end
      local _, st = selectedStack()
      if not st then return false end
      return realIc.dropIntoSlot(FRONT, 2, st.size or 1) and true or false
    end
    bk.canWork = function(side, ...)
      if not (side == DOWN and nav.atAlveary()) then return real.canWork(side, ...) end
      local q = realIc.getStackInSlot(FRONT, 1)
      return q ~= nil and tostring(q.label or ""):find("Queen") ~= nil
    end
    bk.getBeeProgress = function(side, ...)
      if not (side == DOWN and nav.atAlveary()) then return real.getBeeProgress(side, ...) end
      return 0
    end
  end
  local saved = {}
  for down, front in pairs(M.ROBOT) do
    if robotLib[down] then
      saved[down] = robotLib[down]
      local d, f = robotLib[down], robotLib[front]
      robotLib[down] = function(...) if nav.atAlveary() and f then return f(...) end return d(...) end
    end
  end
  rawset(robotLib, KEY, saved)
  return function() M.restore(component, robotLib) end
end

return M
