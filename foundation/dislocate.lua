-- dislocate.lua: Watson swaps a foundation block in under the apiary with the
-- Transvector Dislocator.
--
--   dislocate <x> <y> <z>   move the block at world (x, y, z) under the apiary
--   dislocate <name>        same, for the storage cell holding clay/aluminium/lapis
--   dislocate look          print what is in each storage cell
--   dislocate flick         lever on then off (re-swaps the bound block)
--   dislocate rest          just turn the lever off if it was left on
--
-- Before each swap a player links the binder to the dislocator (right-click
-- the dislocator with it). Thaumic Tinkerer's binder is single-use: binding
-- the dislocator to a block empties it (ItemConnector.onItemUse, setY(-1)).
-- Watson cannot re-link it himself: the dislocator is only open on top, and a
-- robot's use from above never reaches it (the use ray starts just under the
-- robot and is too short).
--
-- A swap, as tested on 2026-11-30:
--   1. Watson stands NORTH of the block at its level, faces south, sneak-uses
--      it with the binder -> the dislocator is bound to it (the dislocator
--      keeps that binding; only the binder empties). From above fails.
--   2. Watson stands in the air cell above the dislocator, faces north and
--      flicks the floor lever on (rising edge = swap) and off again, so it
--      rests off for the next flick (if found on, it is turned off first).
--      From above fails: the lever is too short for the ray.
--   3. The dislocator swaps the bound block with the cell it faces (the
--      foundation under the apiary); the old foundation lands in the storage
--      cell. Flicking again without re-binding swaps them back.
local robot = require("robot")
local sides = require("sides")
local component = require("component")
local cfg = dofile("/home/dislocate_config.lua")
local geo = component.geolyzer

-- ---- dead-reckoning navigation (world coordinates) ------------------------
-- facing: 0 = north (-z), 1 = east (+x), 2 = south (+z), 3 = west (-x)
local pos = { x = cfg.home[1], y = cfg.home[2], z = cfg.home[3] }
local facing = 3
local DX = { [0] = 0, 1, 0, -1 }
local DZ = { [0] = -1, 0, 1, 0 }

local function try(fn, what)
  for i = 1, 10 do
    local ok, why = fn()
    if ok then return true end
    print(("  %s blocked (%s), retry %d"):format(what, tostring(why), i))
    os.sleep(1)
  end
  error(what .. " failed at " .. pos.x .. " " .. pos.y .. " " .. pos.z)
end

local function face(f)
  while facing ~= f do
    if (f - facing) % 4 == 1 then robot.turnRight(); facing = (facing + 1) % 4
    else robot.turnLeft(); facing = (facing + 3) % 4 end
  end
end

local function step(f)
  face(f)
  try(robot.forward, "forward")
  pos.x, pos.z = pos.x + DX[f], pos.z + DZ[f]
end

local function vert(ty)
  while pos.y < ty do try(robot.up, "up"); pos.y = pos.y + 1 end
  while pos.y > ty do try(robot.down, "down"); pos.y = pos.y - 1 end
end

-- fly at cruise height to (x, z), then drop/climb to y
local function moveTo(x, y, z)
  if pos.x ~= x or pos.z ~= z then vert(cfg.cruiseY) end
  while pos.x < x do step(1) end
  while pos.x > x do step(3) end
  while pos.z < z do step(2) end
  while pos.z > z do step(0) end
  vert(y)
end

-- stand directly above a block (looking down at it)
local function above(b) moveTo(b[1], b[2] + 1, b[3]) end

local function home()
  moveTo(cfg.home[1], cfg.home[2], cfg.home[3])
  face(3)
end

-- ---- what is below ----------------------------------------------------------
local function below()
  local r = geo.analyze(sides.down)
  if not r or r.name == "minecraft:air" then return "air", 0 end
  return r.name, r.metadata
end

local function blockLabel(name, meta)
  if name == "air" then return "air" end
  for k, b in pairs(cfg.blocks) do
    if b.name == name and (b.meta == nil or b.meta == meta) then return k end
  end
  return name .. ":" .. tostring(meta)
end

-- ---- the swap ----------------------------------------------------------------
-- stand next to block b on the side given by facing f (Watson ends facing it)
local function beside(b, f)
  moveTo(b[1] - DX[f], b[2], b[3] - DZ[f])
  face(f)
end

local function useFront(what, sneaky)
  local ok, why = robot.use(sides.front, sneaky)
  print(("  %s -> %s %s"):format(what, tostring(ok), tostring(why)))
  return ok
end

-- the lever rests OFF; a flick is on (rising edge -> swap) then off again.
-- If someone left it on, it is switched off first (a falling edge does nothing).
local function leverOn()
  local r = geo.analyze(sides.front)
  return r and (r.metadata or 0) >= 8      -- lever meta bit 8 = on
end

local function restLever()
  beside(cfg.lever, 0)               -- from the cell above the dislocator
  if leverOn() then useFront("lever was on: off", false); os.sleep(1) end
end

local function flick()
  restLever()
  useFront("lever on (swap)", false); os.sleep(1)
  useFront("lever off", false); os.sleep(1)
  if leverOn() then error("lever still on after the flick") end
end

local function dislocate(t)
  local d = cfg.dislocator
  for i = 1, 3 do
    if math.abs(t[i] - d[i]) > 16 then error("block is more than 16 from the dislocator") end
  end
  above(t)
  local before, bm = below()
  print("block at " .. table.concat(t, " ") .. ": " .. blockLabel(before, bm))
  if before == "air" then error("nothing to move there") end

  beside(t, 2)                       -- north of it, facing south
  useFront("bind dislocator to block", true)
  flick()
  os.sleep(1)

  above(t)
  local after, am = below()
  print("now at " .. table.concat(t, " ") .. ": " .. blockLabel(after, am))
  home()
  if after == before and am == bm then
    error("no swap happened: was the binder linked to the dislocator?")
  end
  print(blockLabel(before, bm) .. " is under the apiary; the old foundation (" ..
    blockLabel(after, am) .. ") is in its cell")
end

local function look()
  local seen = {}
  for _, c in ipairs(cfg.storage) do
    above(c)
    local n, m = below()
    seen[#seen + 1] = { c, n, m }
    print(table.concat(c, " ") .. ": " .. blockLabel(n, m))
  end
  return seen
end

-- ---- main ----------------------------------------------------------------------
local args = { ... }
local ok, err = pcall(function()
  if args[1] == "flick" then
    flick()
    home()
  elseif args[1] == "rest" then       -- just make sure the lever is off
    restLever()
    home()
  elseif args[1] == "look" then
    look()
    home()
  elseif tonumber(args[1]) then
    dislocate({ tonumber(args[1]), tonumber(args[2]), tonumber(args[3]) })
  elseif cfg.blocks[args[1] or ""] then
    local want = cfg.blocks[args[1]]
    local cell
    for _, s in ipairs(look()) do
      if s[2] == want.name and (want.meta == nil or s[3] == want.meta) then cell = s[1]; break end
    end
    if not cell then home(); error("no " .. args[1] .. " in any storage cell") end
    dislocate(cell)
  else
    print("usage: dislocate <x> <y> <z> | <clay|aluminium|lapis> | look | flick")
  end
end)
if not ok then
  print("ERROR: " .. tostring(err))
  pcall(home)
end
