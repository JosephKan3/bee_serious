--[[
  mc/boot.lua -- autostart for a user robot (MVP, UI session, 2026-12-01).

  /home/.shrc runs it at boot (`mc/boot`; no agentd). It keeps the robot
  breeding through restarts:
    * last run ended cleanly (mc/features/ui.lua wrote /home/mc_clean on the
      charger) -> start mc/run right away
    * otherwise (crash, server restart mid-flight, first boot) -> ask the user
      to put the robot on its charger and press Enter; mc/run's orient probe
      then checks the charger and finds the facing (mc/world/orient.lua)
    * after a run: clean end -> "shut down" screen (Enter starts again);
      anything else -> back to the charger prompt
  Q at any prompt leaves to the shell.

  usage: mc/boot [rounds]     (default 100000: run until shut down)
--]]
package.path = "/home/?.lua;" .. package.path

local fs = require("filesystem")
local event = require("event")
local shell = require("shell")
local term = require("term")
local UI = require("mc.features.ui")

local rounds = tostring(tonumber((...) or "") or 100000)

local function whoami()
  local f = io.open("/home/whoami.txt", "r")
  local s = f and f:read("*l"); if f then f:close() end
  return s or "Bee robot"
end

-- show lines, wait for Enter (true) or Q (false)
-- the last "mc/run FAILED" line of the run log (shown on the prompt)
local function lastFailure()
  local f = io.open("/home/mc_run.log", "r")
  if not f then return nil end
  local size = f:seek("end")
  f:seek("set", math.max(0, size - 8192))
  local found
  for line in f:lines() do
    if line:find("^mc/run FAILED") then found = line end
  end
  f:close()
  return found
end

local function ask(lines)
  term.clear()
  print(whoami())
  print(string.rep("-", 40))
  for _, l in ipairs(lines) do print(l) end
  print("")
  print("[Enter] start    [Q] quit to the shell")
  while true do
    local _, _, ch, code = event.pull("key_down")
    if code == 28 or ch == 13 then return true end
    if ch == string.byte("q") or ch == string.byte("Q") then return false end
  end
end

-- a new robot: scan the bee area first (mc/setup)
if not fs.exists("/home/bee_keeper_sites.dat") then
  term.clear()
  print(whoami())
  print(string.rep("-", 40))
  print("First start: the robot needs to learn your bee area.")
  print("Put it on its charger, then press Enter ([Q] quits).")
  while true do
    local _, _, ch, code = event.pull("key_down")
    if code == 28 or ch == 13 then break end
    if ch == string.byte("q") or ch == string.byte("Q") then return end
  end
  shell.execute("/home/mc/setup.lua")
  if not fs.exists("/home/bee_keeper_sites.dat") then return end
end

-- a newer version on GitHub? (one line; never blocks the start)
local okU, U = pcall(require, "mc.update")
local updateLine = okU and type(U) == "table" and select(2, pcall(U.notice)) or nil
if type(updateLine) ~= "string" then updateLine = nil end

local clean = fs.exists(UI.CLEAN_FLAG)
local afterRun = false
while true do
  local why = afterRun and lastFailure()
  local lines = {
      "The robot did not shut down cleanly last time",
      "(or this is its first start).",
      "",
      "1. Put the robot on its charger (any facing is fine).",
      "2. Press Enter. It checks the charger and its facing,",
      "   then starts breeding.",
  }
  if why then lines[#lines + 1] = ""; lines[#lines + 1] = why end
  if updateLine then lines[#lines + 1] = ""; lines[#lines + 1] = updateLine end
  if not clean and not ask(lines) then break end
  term.clear()
  local ok, why = shell.execute("/home/mc/run.lua", nil, "cycle", rounds)
  UI.cleanup()  -- a run that died before runEnd leaves its key listener
  if not ok then print("mc/run could not start: " .. tostring(why)) end
  clean = fs.exists(UI.CLEAN_FLAG)
  afterRun = true
  if clean and not ask({
      "Shut down cleanly: the robot is on its charger.",
      "It is safe to switch it off or leave it.",
    }) then break end
end
