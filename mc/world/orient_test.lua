-- lua mc/world/orient_test.lua (from the repo root): the startup facing probe
-- against a fake world (world-axis geolyzer scan with noise, like the real one)
package.path = "./?.lua;" .. package.path
os.sleep = function() end
local O = require("mc.world.orient")

local n = 0
local function check(what, cond, detail)
  n = n + 1
  assert(cond, what .. (detail and (": " .. tostring(detail)) or ""))
end

local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = -1, 0, 1, 0 }

-- world: hardness by cell; `solid` cells block movement
local function makeWorld(seed, flat)
  math.randomseed(seed)
  local H = {}
  local function key(x, y, z) return x .. "," .. y .. "," .. z end
  for x = -6, 6 do for z = -6, 6 do for y = -3, 2 do
    local h = 0
    if y < 0 then h = flat and 0.6 or ({ 0, 0.6, 1.5, 2, 2.5, 5 })[math.random(6)] end
    H[key(x, y, z)] = h
  end end end
  return {
    hard = function(x, y, z) return H[key(x, y, z)] or 0 end,
    set = function(x, y, z, h) H[key(x, y, z)] = h end,
  }
end

local function makeRobot(world, facing, opts)
  opts = opts or {}
  local r = { x = 0, y = 0, z = 0, f = facing }
  local blocked = opts.blocked or {}
  local robot = {
    turnRight = function() r.f = (r.f + 1) % 4 end,
    turnLeft = function() r.f = (r.f + 3) % 4 end,
    forward = function()
      if blocked[r.f] and r.x == 0 and r.z == 0 then return false, "solid" end
      r.x, r.z = r.x + DX[r.f], r.z + DZ[r.f]; return true
    end,
    back = function() r.x, r.z = r.x - DX[r.f], r.z - DZ[r.f]; return true end,
  }
  local sides = { down = 0, front = 3 }
  local geo = {
    analyze = function(side)
      if side == sides.down then
        return { name = (r.x == 0 and r.z == 0 and not opts.noCharger) and "OpenComputers:charger" or "minecraft:dirt" }
      end
      return { name = "minecraft:air" }
    end,
    scan = function(x0, z0, y0, w, d, h)
      local out = {}
      for y = y0, y0 + h - 1 do for z = z0, z0 + d - 1 do for x = x0, x0 + w - 1 do
        out[#out + 1] = world.hard(r.x + x, r.y + y, r.z + z) + (math.random() - 0.5) * 0.2
      end end end
      return out
    end,
  }
  return r, robot, geo, sides
end

-- every start facing ends facing west, back on the charger
for f = 0, 3 do
  local world = makeWorld(10 + f)
  local r, robot, geo, sides = makeRobot(world, f)
  local ok, why = O.faceHome(robot, geo, sides, "west")
  check("start " .. O.NAMES[f] .. " -> west", ok and r.f == 3 and r.x == 0 and r.z == 0, why)
  check("reports the start facing " .. O.NAMES[f], tostring(why):find("started facing " .. O.NAMES[f], 1, true), why)
end

-- a blocked first step: turns, probes, undoes the turns, still right
do
  local world = makeWorld(42)
  local r, robot, geo, sides = makeRobot(world, 2, { blocked = { [2] = true, [3] = true } })
  local ok, why = O.faceHome(robot, geo, sides, "west")
  check("blocked ahead: still ends facing west", ok and r.f == 3 and r.x == 0 and r.z == 0, why)
  check("blocked ahead: start facing south", tostring(why):find("started facing south", 1, true), why)
end

-- home facing given as a number / other name
do
  local world = makeWorld(7)
  local r, robot, geo, sides = makeRobot(world, 0)
  local ok = O.faceHome(robot, geo, sides, "east")
  check("home facing east", ok and r.f == 1)
end

-- a flat featureless floor: refuse rather than guess
do
  local world = makeWorld(5, true)
  local r, robot, geo, sides = makeRobot(world, 1)
  local ok, why = O.faceHome(robot, geo, sides, "west")
  check("flat floor: refuses", not ok and tostring(why):find("ambiguous"), why)
  check("flat floor: left on the charger, facing as it started", r.x == 0 and r.z == 0 and r.f == 1)
end

-- not on the charger: refuse without moving
do
  local world = makeWorld(3)
  local r, robot, geo, sides = makeRobot(world, 0, { noCharger = true })
  local ok, why = O.faceHome(robot, geo, sides, "west")
  check("off the charger: refuses", not ok and tostring(why):find("not on the charger"), why)
  check("off the charger: didn't move", r.x == 0 and r.z == 0 and r.f == 0)
end

-- boxed in: refuse, facing restored
do
  local world = makeWorld(9)
  local r, robot, geo, sides = makeRobot(world, 0, { blocked = { [0] = true, [1] = true, [2] = true, [3] = true } })
  local ok, why = O.faceHome(robot, geo, sides, "west")
  check("boxed in: refuses", not ok and tostring(why):find("can't step"), why)
  check("boxed in: facing restored", r.f == 0)
end

-- pure: scores on an exact shift
do
  local world = makeWorld(1)
  local r, robot, geo = makeRobot(world, 1)
  local before = geo.scan(-2, -2, -2, 5, 5, 2)
  r.x = 1
  local after = geo.scan(-2, -2, -2, 5, 5, 2)
  local f = O.facingFromScans(before, after)
  check("pure: an east step reads east", f == 1, f)
end

print("orient_test: " .. n .. " checks passed")
