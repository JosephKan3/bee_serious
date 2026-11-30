-- dislocate.lua: Watson's foundation swaps from the command line (the work is
-- in foundation/dislocator.lua; run from /home, on the charger facing west).
--
--   dislocate ensure <key>   make <key> (clay, zinc, ... see the config) the
--                            foundation; does nothing if it already is
--   dislocate <key>          swap <key> in from whichever array cell holds it
--   dislocate <x> <y> <z>    swap the block at world (x, y, z) in
--   dislocate look           what is in each array cell (+ the foundation)
--   dislocate where          the resolved layout (dislocator, foundation, ...)
--   dislocate setpos <x> <y> <z> [north|south|east|west]
--                            the dislocator moved: save its position
--                            (/home/dislocator_pos.txt overrides the config)
--   dislocate flick | rest   lever on+off / just turn it off
--   dislocate check          look at the foundation from the view cell
--   dislocate clear [key]    after fixing the slot by hand: clear the stop
--                            flag (and say which block is the foundation now)
-- OpenOS keeps required modules loaded between runs: always load the copy on disk
package.loaded["foundation.dislocator"], package.loaded["foundation.dislocator_core"] = nil, nil
local D = require("foundation.dislocator")
local C = require("foundation.dislocator_core")

local args = { ... }
local cfg = D.config()
local ops = D.new(cfg, { robot = require("robot"), geo = require("component").geolyzer,
                         sides = require("sides"), facing = D.worldFacing(cfg, 1) })

local ok, err = pcall(function()
  local a1 = args[1]
  if a1 == "where" then
    for _, k in ipairs({ "dislocator", "foundation", "apiary", "lever", "home" }) do
      print(k, table.concat(cfg[k], " "))
    end
    local s = D.siteOf(cfg)
    print("facing", tostring(cfg.facing), "cells", #cfg.storage, "apiary site (nav)", s.x .. "," .. s.z)
    for _, c in ipairs(cfg.storage) do
      if not C.inReach(cfg.dislocator, c) then print("OUT OF REACH: " .. table.concat(c, " ")) end
    end
    return
  elseif a1 == "setpos" then
    local p = { tonumber(args[2]), tonumber(args[3]), tonumber(args[4]) }
    assert(p[1] and p[2] and p[3], "usage: dislocate setpos <x> <y> <z> [facing]")
    local f = args[5] or cfg.facing
    assert(C.FACING[f], "facing must be north, south, east or west")
    D.writeTable(D.POS_FILE, { dislocator = p, facing = f })
    os.remove(D.STATE_FILE)            -- a new foundation cell: contents unknown
    print("saved " .. D.POS_FILE .. ": dislocator " .. table.concat(p, " ") .. " facing " .. f)
    return
  elseif a1 == "ensure" then
    local done, why = ops.ensure(args[2])
    print(done and (args[2] .. " is the foundation (" .. why .. ")") or ("ERROR: " .. tostring(why)))
    return
  elseif a1 == "clear" then
    if args[2] then
      assert(cfg.blocks[args[2]], "unknown block " .. args[2])
      D.writeTable(D.STATE_FILE, { key = args[2] })
    else
      os.remove(D.STATE_FILE)
    end
    print("cleared; foundation = " .. tostring(args[2] or "unknown"))
    return
  elseif a1 == "check" then
    local n, m = ops.viewFoundation()
    print("foundation: " .. tostring(C.keyOf(cfg.blocks, n, m) or (tostring(n) .. ":" .. tostring(m))) ..
      "  (remembered: " .. tostring(D.current() or D.broken() or "unknown") .. ")")
  elseif a1 == "flick" then
    ops.flick()
  elseif a1 == "rest" then
    ops.restLever()
  elseif a1 == "look" then
    ops.look()
  elseif tonumber(a1) then
    ops.dislocate({ tonumber(args[1]), tonumber(args[2]), tonumber(args[3]) })
  elseif cfg.blocks[a1 or ""] then
    ops.swapIn(a1)
  else
    print("usage: dislocate ensure <block> | <block> | <x> <y> <z> | look | where | check |")
    print("       clear [block] | setpos <x> <y> <z> [facing] | flick | rest")
    return
  end
  ops.home()
end)
if not ok then
  print("ERROR: " .. tostring(err))
  pcall(ops.home)
end
