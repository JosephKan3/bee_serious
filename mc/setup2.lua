--[[
  mc/setup2.lua -- the one-time STAGE 2 (alveary pen) setup scan.

    mc/setup2 [forward left right] [--answers <file>] [--yes] [--fresh]

  Put the robot ON ITS CHARGER, facing the pen. The area is counted from the
  charger: `forward` blocks ahead, `left` / `right` blocks to the sides (it
  asks when not given). The robot then
    1. sweeps the area: each chest asks for its role (h honey, p products,
       s free bee storage, b bee bank, o output, i input, m menu, r request);
       the lamp, its lever and every other block (the mutation-block stock)
       are read by name,
    2. circles every alveary it bumps into to map it,
    3. beeps at each alveary and asks its kind (p pure breeder, c icy/cold,
       h hot/arid/nether, w warm/damp),
    4. finds each alveary's transvector dislocator + lever behind it.
  Answers from the last stage 2 scan are reused (a drawer is the honey store
  without asking), so a rescan asks only about new things; --fresh re-asks.
  Saved to /home/bee_keeper_sites.dat (an old one is kept as .bak); the log
  goes to /home/setup2.log. --answers reads the replies from a file, one per
  line, before falling back to the keyboard (for tests).
--]]
package.path = "/home/?.lua;" .. package.path
local shell = require("shell")
shell.setWorkingDirectory("/home")
local component = require("component")
local computer = require("computer")
local sides = require("sides")
local robot = require("robot")
local serialization = require("serialization")

-- OpenOS keeps package.loaded between programs (agentd runs them all in one
-- process): drop the scan modules so an updated copy is really loaded
for k in pairs(package.loaded) do
  if k:match("^mc%.stage2%.") then package.loaded[k] = nil end
end
local C = require("mc.stage2.layout_core")
local Scan = require("mc.stage2.layout_scan")
local Setup = require("bee_keeper_setup")
local okCfg, config = pcall(require, "bee_keeper_manager_config")
config = okCfg and config or {}

local args, nums, answersFile, yes, fresh = { ... }, {}, nil, false, false
local i = 1
while args[i] do
  if args[i] == "--answers" then answersFile = args[i + 1]; i = i + 1
  elseif args[i] == "--yes" then yes = true
  elseif args[i] == "--fresh" then fresh = true
  elseif tonumber(args[i]) then nums[#nums + 1] = tonumber(args[i]) end
  i = i + 1
end

local LOG = "/home/setup2.log"
local logf = io.open(LOG, "w")
local function say(s)
  print(s)
  if logf then logf:write(tostring(s), "\n"); logf:flush() end
end

local answers = {}
if answersFile then
  local f = io.open(answersFile, "r")
  if f then for line in f:lines() do answers[#answers + 1] = line end f:close() end
  say(string.format("answers file %s: %d line(s)", answersFile, #answers))
end
local function readLine()
  if #answers > 0 then
    local a = table.remove(answers, 1)
    say("  (answer from file) " .. a)
    return a
  end
  return io.read() or ""
end

local function askNumber(q, default)
  while true do
    io.write(string.format("%s [%s]: ", q, tostring(default)))
    local line = readLine()
    if line == "" and default then return default end
    if tonumber(line) then return tonumber(line) end
    print("A number, please.")
  end
end

for _, need in ipairs({ "geolyzer", "inventory_controller" }) do
  if not component.isAvailable(need) then error("mc/setup2 needs a " .. need) end
end

say("Stage 2 (alveary pen) setup. The robot must be on its charger, facing the pen.")
local forward = nums[1] or askNumber("Blocks FORWARD of the charger", 22)
local left = nums[2] or askNumber("Blocks to the LEFT", 17)
local right = nums[3] or askNumber("Blocks to the RIGHT", 0)
local box = C.box(forward, left, right)
if not yes then
  io.write(string.format("Scan %d forward, %d left, %d right? [Y/n]: ", forward, left, right))
  local l = readLine():lower()
  if l == "n" or l == "no" then say("Aborted.") if logf then logf:close() end return false end
end

local hw = {
  robot = robot, geo = component.geolyzer, ic = component.inventory_controller, sides = sides,
  beep = function(f, d) pcall(computer.beep, f, d) end,
  energy = function() return computer.energy() / computer.maxEnergy() end,
  readLine = readLine, print = say, sleep = os.sleep,
}
-- the last stage 2 scan: its chest roles and alveary kinds are reused, so a
-- rescan only asks about what is new (--fresh asks everything again)
local prev
if not fresh then
  local pf = io.open("/home/bee_keeper_sites.dat", "r")
  if pf then
    local okP, t = pcall(serialization.unserialize, pf:read("*a")); pf:close()
    if okP and type(t) == "table" and t.stage == 2 then prev = t end
  end
  if prev then say("Reusing the last scan's chest roles and alveary kinds (mc/setup2 --fresh to re-ask).") end
end
local okRun, saved, o = pcall(Scan.run, hw, { box = box, prev = prev }, Setup, config)
if not okRun then
  say("SETUP CRASHED: " .. tostring(saved))
  if logf then logf:close() end
  return false
end

local SITES = "/home/bee_keeper_sites.dat"
local old = io.open(SITES, "r")
if old then
  local text = old:read("*a"); old:close()
  local b = io.open(SITES .. ".bak", "w"); if b then b:write(text); b:close() end
end
local f = assert(io.open(SITES, "w"))
f:write(serialization.serialize(saved))
f:close()

say(string.format("Saved to %s: %d alvearies, %d storage chests (%d bank), honey %s, products %s, " ..
  "requests %s, menu %s, lamp lever %s, %d stock blocks.", SITES, #saved.alvearies,
  #saved.storagePositions, saved.bankStoragePositions and #saved.bankStoragePositions or 0,
  saved.honeyStoragePos and "yes" or "NO", saved.productPositions and "yes" or "NO",
  saved.requestPos and "yes" or "NO", saved.menuPos and "yes" or "NO",
  saved.lampLeverPos and "yes" or "NO", #saved.stock))
say("  trash can: " .. (saved.trashPos and string.format("(%d,%d)", saved.trashPos.x, saved.trashPos.z) or "NOT found"))
for _, a in ipairs(saved.alvearies) do
  say(string.format("  alveary %d: %s, x %d..%d z %d..%d%s", a.id, C.TYPE_LABEL[a.type] or "?",
    a.fp.minX, a.fp.maxX, a.fp.minZ, a.fp.maxZ, a.dislocator and ", dislocator + lever" or ""))
end
for _, s in ipairs(o.skipped) do say(string.format("  skipped (%d,%d): %s", s[1], s[2], tostring(s[3]))) end
if logf then logf:close() end
return true
