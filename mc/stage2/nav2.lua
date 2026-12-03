--[[
  mc/stage2/nav2.lua -- legacy bee_keeper_nav's API for an ALVEARY pen
  (stage 2, user 2026-12-02). mc/stage2/runtime installs it as
  package.loaded["bee_keeper_nav"], so mc/run, the legacy manager and the
  features drive it unchanged.

  Differences from bee_keeper_nav:
    * paths go AROUND obstacles (BFS over the setup scan's obstacles and
      alveary footprints, layout_core.path); a bump marks the cell and
      re-plans
    * an alveary SITE is addressed by its footprint centre (that is where
      its config.sites entry points). gotoXZ there flies to the alveary's
      access cell, rises 1 (dy +1) and faces it; until the next move the
      robot is AT that alveary (atAlveary() -> the alveary) and
      mc/stage2/side_remap turns every "down" inventory call into "front"
    * any later move first drops back to the flight layer

  Frame = the setup scan's: z forward, x right, dir 0 +z / 1 +x / 2 -z /
  3 -x. getFacing() keeps legacy's numbers (1 +z, 2 +x, 3 -z, 4 -x).
--]]
local C = require("mc.stage2.layout_core")

local M = {}

-- layout: the stage 2 sites file (box, blocked, alvearies with fp + access)
-- hw: { robot = robot library, computer = computer, sleep = os.sleep } (tests)
function M.new(layout, hw)
  hw = hw or {}
  local function robot() return hw.robot or require("robot") end
  local function computer() return hw.computer or require("computer") end
  local sleep = hw.sleep or os.sleep
  local N = { MAX_RETRIES = 20, onStep = nil }
  local box = layout.box
  local blocked = {}
  for _, b in ipairs(layout.blocked or {}) do blocked[C.key(b.x, b.z)] = b.name or true end
  local byCentre = {}
  for _, a in ipairs(layout.alvearies or {}) do byCentre[C.key(a.fp.cx, a.fp.cz)] = a end

  local pos = { x = 0, z = 0, dy = 0, dir = 0 }
  local at = nil -- the alveary the robot is touching (dy +1, facing it)

  local function isBlocked(x, z)
    if blocked[C.key(x, z)] then return true end
    for _, a in ipairs(layout.alvearies or {}) do if C.inFootprint(a.fp, x, z) then return true end end
    return false
  end

  local function turnTo(d)
    local delta = (d - pos.dir) % 4
    if delta == 3 then robot().turnLeft() else for _ = 1, delta do robot().turnRight() end end
    pos.dir = d
  end

  local function tryMove(fn)
    for _ = 1, N.MAX_RETRIES do
      if fn() then return true end
      local hit, kind = robot().detect()
      if hit and kind ~= "entity" and fn == robot().forward then return false, "solid" end
      sleep(0.5)
    end
    return false, "stuck"
  end

  local function vertical(up)
    local fn = up and robot().up or robot().down
    for _ = 1, N.MAX_RETRIES do
      if fn() then pos.dy = pos.dy + (up and 1 or -1); return true end
      sleep(0.5)
    end
    return false
  end

  local function toFlight()
    while pos.dy > 0 do if not vertical(false) then return false end end
    while pos.dy < 0 do if not vertical(true) then return false end end
    at = nil
    return true
  end

  -- flight layer walk with re-planning
  local function walk(tx, tz)
    for _ = 1, 30 do
      local p = C.path(box, pos.x, pos.z, tx, tz, isBlocked)
      if not p then return false, "no_path" end
      local bumped = false
      for _, c in ipairs(p) do
        turnTo(C.dirTo(pos.x, pos.z, c[1], c[2]))
        local ok, why = tryMove(robot().forward)
        if not ok then
          if why == "solid" then blocked[C.key(c[1], c[2])] = "bump" end
          bumped = true
          break
        end
        pos.x, pos.z = c[1], c[2]
        if N.onStep then N.onStep() end
      end
      if not bumped then return true end
    end
    return false, "stuck_moving_forward"
  end

  function N.setHome(altitude)
    pos = { x = 0, z = 0, dy = 0, dir = 0 }
    at = nil
    N.altitude = altitude
  end
  -- while at an alveary the logical position is the site (its centre)
  function N.getPos()
    if at then return { x = at.fp.cx, z = at.fp.cz } end
    return { x = pos.x, z = pos.z }
  end
  function N.getAltitude() return N.altitude end
  function N.getFacing() return pos.dir + 1 end
  function N.atAlveary() return at end
  function N.cell() return { x = pos.x, z = pos.z, dy = pos.dy, dir = pos.dir } end
  function N.setAltitude() return false, "nav2: altitude is managed per alveary" end

  function N.gotoXZ(tx, tz)
    local a = byCentre[C.key(tx, tz)]
    if a and at == a then return true end
    if not a and not at and pos.dy == 0 and pos.x == tx and pos.z == tz then return true end
    if not toFlight() then return false, "stuck_changing_altitude" end
    if not a then return walk(tx, tz) end
    local ac = a.access
    if not ac then return false, "alveary_without_access" end
    local ok, why = walk(ac.x, ac.z)
    if not ok then return false, why end
    for _ = 1, (ac.dy or 1) do
      if not vertical(true) then return false, "stuck_changing_altitude" end
    end
    turnTo(ac.dir)
    at = a
    return true
  end

  function N.gotoHome() return N.gotoXZ(0, 0) end

  -- into a cell BELOW the flight layer (an alveary rig's Air1 / Air2): fly to
  -- (tx, tz), drop `depth`, face `dir`. The next move climbs back first.
  function N.dropInto(tx, tz, depth, dir)
    if not toFlight() then return false, "stuck_changing_altitude" end
    if pos.x ~= tx or pos.z ~= tz then
      local ok, why = walk(tx, tz)
      if not ok then return false, why end
    end
    for _ = 1, depth or 0 do
      if not vertical(false) then return false, "stuck_changing_altitude" end
    end
    if dir then turnTo(dir) end
    return true
  end
  -- back up to the flight layer where it is
  function N.toFlight() return toFlight() end

  function N.orderByProximity(sites)
    local remaining, ordered = {}, {}
    for i, s in ipairs(sites) do remaining[i] = s end
    local p = N.getPos()
    local cx, cz = p.x, p.z
    while #remaining > 0 do
      local bi, bd = 1, math.huge
      for i, s in ipairs(remaining) do
        local d = math.abs(cx - s.x) + math.abs(cz - s.z)
        if d < bd then bd, bi = d, i end
      end
      local s = table.remove(remaining, bi)
      ordered[#ordered + 1] = s
      cx, cz = s.x, s.z
    end
    return ordered
  end

  function N.needCharge(threshold)
    return computer().energy() / computer().maxEnergy() < (threshold or 0.2)
  end
  function N.isFullyCharged() return computer().energy() / computer().maxEnergy() > 0.99 end
  function N.chargeAtHome(chargerXZ)
    local t = chargerXZ or { x = 0, z = 0 }
    N.gotoXZ(t.x, t.z)
    while not N.isFullyCharged() do sleep(1) end
  end

  return N
end

return M
