--[[
  ui_test.lua -- mc/features/ui.lua: the pure parts, then the hooks against
  a fake robot (gpu, geolyzer, nav, lever, honey chest). From the repo root:
  lua mc/features/ui_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- fake serialization + filesystem (OpenOS has them)
package.loaded["serialization"] = {
  serialize = function(t)
    local function s(v)
      if type(v) == "table" then
        local parts = {}
        for k, x in pairs(v) do parts[#parts + 1] = "[" .. s(k) .. "]=" .. s(x) end
        return "{" .. table.concat(parts, ",") .. "}"
      elseif type(v) == "string" then return string.format("%q", v) end
      return tostring(v)
    end
    return s(t)
  end,
  unserialize = function(str) return load("return " .. str)() end,
}

-- in-memory files behind io.open for the /home paths the UI touches
local files = {}
local realOpen = io.open
io.open = function(path, mode)
  if not tostring(path):find("^/home/") then return realOpen(path, mode) end
  mode = mode or "r"
  if mode:sub(1, 1) == "r" then
    local data = files[path]
    if not data then return nil end
    return { read = function() return data end, close = function() end,
      lines = function() return data:gmatch("[^\n]+") end }
  end
  local buf = { mode == "a" and files[path] or "" }
  return { write = function(self, ...) for _, s in ipairs({ ... }) do buf[#buf + 1] = tostring(s) end return self end,
    close = function() files[path] = table.concat(buf) end, flush = function() end }
end
package.loaded["filesystem"] = {
  exists = function(p) return files[p] ~= nil end,
  remove = function(p) files[p] = nil; return true end,
}
local listeners = {}
package.loaded["event"] = {
  listen = function(name, fn) listeners[name] = fn end,
  ignore = function(name, fn) if listeners[name] == fn then listeners[name] = nil end end,
}

local UI = require("mc.features.ui")

-- ------------------------------------------------------------ pure parts
check("key s -> scan_input", UI.keyAction("s").cmd == "scan_input")
check("key Q (upper) -> shutdown", UI.keyAction("Q").cmd == "shutdown")
check("key code 102 -> fulfil", UI.keyAction(102).cmd == "fulfil_requests")
check("key a -> ack", UI.keyAction("a").ack)
check("unknown key -> nil", UI.keyAction("x") == nil and UI.keyAction(0) == nil)

check("honeydew is honey", UI.isHoney({ name = "Forestry:honeydew", label = "Honeydew" }))
check("honey drop is honey", UI.isHoney({ name = "Forestry:honeyDrop", label = "Honey Drop" }))
check("honey comb is not", not UI.isHoney({ name = "Forestry:beeCombs", label = "Honey Comb" }))
check("a bee is not", not UI.isHoney({ name = "Forestry:beeDroneGE", label = "Meadows Drone" }))

local report = table.concat({
  "BANK REPORT  1.0   (cargo + storage; apiary queens not listed)",
  "coverable traits: fertility",
  "",
  string.format("%-16s %-14s %8s %8s %9s %9s %9s", "species", "status", "pureP", "pureD", "traitmaxP", "traitmaxD", "carriers"),
  string.format("%-16s %-14s %8d %8d %9d %9d %5dP/%dD", "Blue", "carriers only", 0, 1, 0, 0, 1, 0),
  string.format("%-16s %-14s %8d %8d %9d %9d %5dP/%dD", "Noble", "TRAITMAX BANK", 1, 60, 1, 60, 0, 15),
  string.format("%-16s %-14s %8d %8d %9d %9d %5dP/%dD", "Meadows", "traitmaxing", 1, 19, 0, 9, 6, 18),
  string.format("%-16s %-14s %8d %8d %9d %9d %5dP/%dD", "Cultivated", "pure bank", 1, 16, 0, 0, 0, 0),
  "",
  "stacks (where slot: role species/inactive x size [LINE / PERFECT]):",
  "  cargo s6   princess Meadows/Imperial x1",
}, "\n")
local bank = UI.parseBankReport(report)
check("bank rows parsed", #bank.rows == 4, tostring(#bank.rows))
check("bank status with spaces", bank.rows[2].name == "Noble" and bank.rows[2].status == "TRAITMAX BANK")
check("bank counts", bank.counts["pure bank"] == 1 and bank.counts["carriers only"] == 1)
check("empty report", #UI.parseBankReport(nil).rows == 0)

check("wrap", #UI.wrap("aaa bbb ccc", 7) == 2 and UI.wrap("aaa bbb ccc", 7)[1] == "aaa bbb")
check("wrap long word", #UI.wrap(string.rep("x", 12), 5) == 3)

local panel = UI.renderPanel({ name = "Elly", round = 3, status = "running", bank = bank,
  notices = { { key = "m", text = "Sinister can't be bred here", todo = "Breed it in the Nether from the pair in the output chest" } },
  queued = { "scan_input" }, lampLit = true }, 50, 20)
local all = table.concat(panel, "\n")
check("panel width", (function() for _, r in ipairs(panel) do if #r > 50 then return false end end return true end)())
check("panel shows notice + todo", all:find("Sinister") and all:find("> Breed it"))
check("panel shows lamp hint", all:find("lamp on"))
check("panel shows queue", all:find("Queued: scan the input chest"))
check("panel shows banks", all:find("1 TRAITMAX BANK") and all:find("Noble:TM"))
check("panel hides carriers-only species", not all:find("Blue:"))
check("keys row last", panel[#panel]:find("%[S%]Scan input"))
local many = {}
for i = 1, 20 do many[i] = { key = "k" .. i, text = "notice " .. i } end
local small = UI.renderPanel({ name = "E", notices = many }, 40, 8)
check("panel capped at maxRows", #small == 8, tostring(#small))
check("capped panel keeps keys", small[#small]:find("%[S%]"))
check("capped panel says more", small[#small - 1]:find("more"))
check("nothing pending text", table.concat(UI.renderPanel({ name = "E" }, 40), "\n"):find("Nothing needs you"))
check("stopping shown in title", UI.titleRow({ name = "E", stopping = true }, 60):find("SHUTTING DOWN"))
local hits = UI.keyHits(80)
check("key hits", #hits == 4 and hits[1].key == "s" and hits[1].x1 == 1 and hits[2].x1 == hits[1].x2 + 2)

-- lamp protocol
local lamp = {}
local r = UI.lampStep(lamp, { "a" }, false)
check("lamp: pending + off -> flip on", r.flip == "on" and lamp.lit and lamp.litKeys.a and #r.ack == 0)
r = UI.lampStep(lamp, { "a", "b" }, true)
check("lamp: lit, new notice -> stays on, b joins", r.flip == nil and lamp.litKeys.b)
r = UI.lampStep(lamp, { "a", "b" }, false)
check("lamp: user flipped off -> ack both, no relight", #r.ack == 2 and r.flip == nil and not lamp.lit)
r = UI.lampStep(lamp, { "c" }, false)
check("lamp: later notice -> on again", r.flip == "on" and lamp.lit and lamp.litKeys.c)
lamp = { lit = true, litKeys = { c = true } }
r = UI.lampStep(lamp, { "c", "d" }, false)
check("lamp: user off acks only the lit ones, relights for d", #r.ack == 1 and r.ack[1] == "c" and r.flip == "on"
  and lamp.litKeys.d and not lamp.litKeys.c)
lamp = { lit = true, litKeys = { c = true } }
r = UI.lampStep(lamp, {}, true)
check("lamp: acked on screen -> switch off", r.flip == "off" and not lamp.lit)
r = UI.lampStep({}, {}, false)
check("lamp: idle -> nothing", r.flip == nil and #r.ack == 0)

check("visit due: new notice", UI.lampVisitDue({}, { "a" }, 1, false))
check("visit not due: lit, nothing new, not charging", not UI.lampVisitDue({ lit = true, litKeys = { a = true } }, { "a" }, 1, false, 5))
check("visit due: lit + charging", UI.lampVisitDue({ lit = true, litKeys = { a = true } }, { "a" }, 1, true, 5))
check("visit due: lit + periodic", UI.lampVisitDue({ lit = true, litKeys = { a = true } }, { "a" }, 5, false, 5))
check("visit due: lit, acked on screen", UI.lampVisitDue({ lit = true, litKeys = { a = true } }, {}, 1, false, 5))
check("visit not due: idle", not UI.lampVisitDue({}, {}, 5, true, 5))

local cells = UI.leverSearchCells(1)
check("search ring 1 = 8 cells, adjacent first", #cells == 8 and math.abs(cells[1].x) + math.abs(cells[1].z) == 1)
check("search ring 2 = 24 cells", #UI.leverSearchCells(2) == 24)
local lc = UI.leverCandidates({ x = 1, z = 0 })
check("lever candidates: lamp's 4 sides minus the charger", #lc == 3)
check("lever candidates far lamp: 4", #UI.leverCandidates({ x = 1, z = 1 }) == 4)
check("lever meta 8 = on", UI.leverIsOn(8) and UI.leverIsOn(13) and not UI.leverIsOn(5) and not UI.leverIsOn(nil))
check("honey verdict", UI.honeyVerdict(10, 10, 32) == "low" and UI.honeyVerdict(0, 40, 32) == "ok")

-- ------------------------------------------------- hooks on a fake robot
local N, C = require("mc.notices"), require("mc.user_cmds")
local Out = require("mc.out")

local function fakeWorld(opts)
  local w = { pos = { x = 0, z = 0 }, moves = 0, uses = 0, screen = {} }
  w.lever = opts.lever          -- {x,z,meta}
  w.lamp = opts.lamp            -- {x,z}
  w.honey = opts.honey or 0     -- honey items in the chest
  local grid = {}
  local gpu = {
    getResolution = function() return 50, 16 end,
    fill = function(x, y, wd, h, ch) for yy = y, y + h - 1 do grid[yy] = string.rep(ch, 50) end end,
    set = function(x, y, s) grid[y] = s end,
    copy = function(x, y, wd, h, dx, dy) for yy = y, y + h - 1 do grid[yy + dy] = grid[yy] end end,
  }
  w.grid = grid
  local function below()
    if w.pos.x == 0 and w.pos.z == 0 then return { name = "opencomputers:charger", metadata = 0 } end
    if w.lever and w.pos.x == w.lever.x and w.pos.z == w.lever.z then
      return { name = "minecraft:lever", metadata = w.lever.meta }
    end
    if w.lamp and w.pos.x == w.lamp.x and w.pos.z == w.lamp.z then
      return { name = "minecraft:redstone_lamp", metadata = 0 }
    end
    return { name = "minecraft:grass", metadata = 0 }
  end
  w.component = {
    isAvailable = function(n) return n == "geolyzer" or n == "gpu" end,
    gpu = gpu,
    geolyzer = { analyze = function() return below() end },
    inventory_controller = {
      getAllStacks = function()
        local stacks = { { name = "Forestry:honeyDrop", label = "Honey Drop", size = w.honey },
          { name = "Forestry:beeCombs", label = "Honey Comb", size = 64 } }
        local i = 0
        return setmetatable({ count = function() return #stacks end },
          { __call = function() i = i + 1; return stacks[i] end })
      end,
    },
  }
  w.robot = { useDown = function()
    w.uses = w.uses + 1
    if w.lever and w.pos.x == w.lever.x and w.pos.z == w.lever.z then
      w.lever.meta = (w.lever.meta >= 8) and (w.lever.meta - 8) or (w.lever.meta + 8)
    end
  end }
  w.nav = {
    gotoXZ = function(x, z) w.moves = w.moves + math.abs(x - w.pos.x) + math.abs(z - w.pos.z); w.pos = { x = x, z = z }; return true end,
    gotoHome = function() return w.nav.gotoXZ(0, 0) end,
  }
  return w
end

local function newF(w, cfg)
  local f = { config = cfg or { honeyStoragePos = { x = 0, z = 2 } }, component = w.component, robot = w.robot,
    nav = w.nav, sides = { down = 0 }, out = Out, notices = N.new(), cmds = {},
    ctx = { state = { honeyCount = 64 } }, world = { needCharge = function() return false end } }
  f.requestStop = function(why) f.stopWhy = why end
  return f
end

local said = {}
Out.configure({ debug = false, sink = function(s) said[#said + 1] = s end, screen = function() end })

for k in pairs(files) do files[k] = nil end
files["/home/whoami.txt"] = "Elly the Bee\nmore"
files["/home/bank_report.txt"] = report
local w = fakeWorld({ lever = { x = 1, z = 0, meta = 0 } })
local f = newF(w)
UI.startup(f)
check("startup: no clean flag -> dirty_shutdown notice", f.notices.list[1] and f.notices.list[1].kind == "dirty_shutdown")
check("startup: lever found next to the charger", files[UI.LAMP_FILE] and files[UI.LAMP_FILE]:find("pos"))
check("startup: lamp switched ON for the notice", w.lever.meta == 8 and w.uses == 1)
check("startup: back home", w.pos.x == 0 and w.pos.z == 0)
check("startup: key listener registered", listeners.key_down ~= nil and listeners.touch ~= nil)
check("startup: screen shows the robot and the notice", (w.grid[1] or ""):find("Elly the Bee")
  and table.concat(w.grid, "\n"):find("not shut down cleanly"))

-- keys queue commands into the live table and the file
listeners.key_down(nil, nil, string.byte("s"))
check("key S queued scan_input", f.cmds[1] == "scan_input" and files[C.FILE] == "scan_input\n")
listeners.key_down(nil, nil, string.byte("q"))
check("key Q queued shutdown", f.cmds[2] == "shutdown")
local nSaid = #said
listeners.key_down(nil, nil, string.byte("q"))
check("key Q again: no duplicate, no repeat message", #f.cmds == 2 and #said == nSaid)
check("say line went to the log area", table.concat(w.grid, "\n"):find("queued: shut down"))

-- round end: the user flipped the lever off -> notices acked; shutdown taken
w.lever.meta = 0
f.world.needCharge = function() return true end
UI.roundEnd(f, 1)
check("roundEnd: shutdown taken -> requestStop", f.stopWhy ~= nil and #f.cmds == 1 and f.cmds[1] == "scan_input")
check("roundEnd: lever off -> dirty notice acked", #N.pending(f.notices) == 0)
check("roundEnd: lamp stays off", w.lever.meta == 0)

-- honey: cargo low, chest low -> notice + lamp on next visit
f.ctx.state.honeyCount = 3
w.honey = 5
f.world.needCharge = function() return false end
UI.roundEnd(f, 2)
local hn
for _, n in ipairs(f.notices.list) do if n.kind == "honey_low" then hn = n end end
check("honey_low raised (3 + 5 < 32)", hn and not hn.acked and hn.text:find("8 left"))
check("lamp lit for honey_low", w.lever.meta == 8)
-- refilled
w.honey = 200
UI.roundEnd(f, 3) -- rate limited: no check yet
check("honey check rate-limited", hn and N.pending(f.notices)[1] ~= nil)
UI.roundEnd(f, 5)
check("honey refilled -> notice removed", #N.pending(f.notices) == 0)
check("lamp switched off once nothing is pending", w.lever.meta == 0)

-- run end: home, on the charger -> clean flag; listener gone
UI.runEnd(f)
check("runEnd: home + clean flag", w.pos.x == 0 and w.pos.z == 0 and files[UI.CLEAN_FLAG] ~= nil)
check("runEnd: listener dropped", listeners.key_down == nil)
-- next startup trusts it: no dirty notice
local f2 = newF(w)
UI.startup(f2)
check("clean restart: flag consumed, no dirty notice", files[UI.CLEAN_FLAG] == nil and #f2.notices.list == 0)
UI.cleanup()
check("cleanup drops the listener", listeners.key_down == nil)

-- lamp next to the charger, lever OUTSIDE the search ring (on the lamp's far side)
for k in pairs(files) do files[k] = nil end
local w4 = fakeWorld({ lamp = { x = 0, z = 1 }, lever = { x = 0, z = 2, meta = 0 } })
local f4 = newF(w4)
UI.startup(f4)
check("lever found via the lamp", files[UI.LAMP_FILE]:find("2") and w4.lever.meta == 8)
UI.cleanup()

-- no lever anywhere: one search, no flips, still works
for k in pairs(files) do files[k] = nil end
local w3 = fakeWorld({})
local f3 = newF(w3)
UI.startup(f3)
check("no lever: searched, nothing flipped, home again", w3.uses == 0 and w3.pos.x == 0 and w3.pos.z == 0)
UI.roundEnd(f3, 1)
check("no lever: roundEnd fine", true)
UI.cleanup()

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
