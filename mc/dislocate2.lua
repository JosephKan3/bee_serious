--[[
  mc/dislocate2 -- the alveary pen's foundation swaps by hand (stage 2,
  mc/stage2/foundation2). Start it with the robot on its charger and mc/run
  stopped; it ends back on the charger, facing home.

    mc/dislocate2 state               what is under each rigged alveary, the stock
    mc/dislocate2 look                read every stock cell again
    mc/dislocate2 swap <alv> <block>  e.g. swap 3 clay: clay under alveary 3
    mc/dislocate2 blocks              the block keys
--]]
for k in pairs(package.loaded) do
  if k:match("^mc%.stage2%.") then package.loaded[k] = nil end
end
local component = require("component")
local robotLib = require("robot")
local args = { ... }
local cmd = args[1] or "state"

local Stage2 = require("mc.stage2.runtime")
local saved = Stage2.peek()
if not saved then print("no stage 2 sites file (run mc/setup2 first)") return end
local F2 = require("mc.stage2.foundation2")

if cmd == "blocks" then
  local keys = {}
  for k, b in pairs(F2.BLOCKS) do keys[#keys + 1] = k .. " (" .. b.label .. ")" end
  table.sort(keys)
  print(table.concat(keys, "\n"))
  return
end

local Nav = Stage2.installNav(saved)
local config = require("bee_keeper_manager_config")
local f2 = F2.new(saved, { nav = Nav, robot = robotLib, geo = component.geolyzer,
  sides = require("sides"), ic = component.inventory_controller })

if cmd == "state" then
  local st = f2.load()
  local ids = {}
  for id in pairs(f2.rigs) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    print(string.format("alveary %d (%s): %s", id, tostring(f2.rigs[id].alveary.type), tostring(st.under[id] or "filler (never swapped)")))
  end
  local cells = {}
  for _, c in pairs(st.stock) do cells[#cells + 1] = c end
  table.sort(cells, function(a, b) if a.x ~= b.x then return a.x > b.x end return a.z < b.z end)
  for _, c in ipairs(cells) do
    print(string.format("  stock (%d,%d): %s", c.x, c.z, F2.keyOf(F2.BLOCKS, c.name, c.meta) or (tostring(c.name) .. ":" .. tostring(c.meta))))
  end
  return
end

-- moving: find the home facing first (same probe as mc/run)
local ok, why = require("mc.world.orient").faceHome(robotLib, component.geolyzer, require("sides"),
  config.homeFacing or "west")
print("[orient] " .. tostring(why))
if not ok then return end
Nav.setHome(nil)

local res
if cmd == "look" then
  local okL, err = pcall(f2.look)
  res = okL and "looked" or ("look failed: " .. tostring(err))
elseif cmd == "swap" then
  local id, key = tonumber(args[2]), args[3]
  if not (id and key) then print("usage: mc/dislocate2 swap <alveary id> <block key>") else
    local okS, r = f2.ensure(key, id)
    res = (okS and "ok: " or "FAILED: ") .. tostring(r)
  end
else
  res = "unknown command " .. tostring(cmd)
end
print(res)
local okH, whyH = Nav.gotoHome()
print("home: " .. tostring(okH) .. " " .. tostring(whyH or ""))
-- face home again (nav2's frame: dir 0 = the home facing)
pcall(function() Nav.dropInto(0, 0, 0, 0) end)
