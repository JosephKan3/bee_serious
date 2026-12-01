--[[
  timing.lua — where does a round's time go? (user 2026-12-01: "run some time
  diagnostics on why each cycle takes so long")

  robot_world.new wraps, when config.timing is on:
    * every world API function (what run.lua / the core nodes call), as
      INCLUSIVE time per name ("api.<name>"), counted at the outermost call
      only for the "api total" so nesting never double counts;
    * the hardware leaves: nav.* (flight), ic.* (slot reads/drops), robot.*
      (select/transfer), beekeeper.*, legacy.* (harvest, analyze, ...), and
      os.sleep — each as "hw.<lib>.<fn>".
  At the end of every round (after syncBankChest) it prints one [timing]
  block: the round's wall time, the top api steps, the top hardware calls,
  and "lua/other" = round time - hardware time (pure Lua compute + anything
  untracked, e.g. the [memtrace] sleeps happen in run.lua's own os.sleep).
  Clock: computer.uptime() on the robot (seconds), os.clock() off-hardware.
--]]
local M = {}

local function clockFn()
  local ok, computer = pcall(require, "computer")
  if ok and computer and computer.uptime then return computer.uptime end
  return os.clock
end

-- the live timer: wrappers that outlive one run (component proxies, os.sleep
-- are shared by every program on the robot, and mc/run reloads this module
-- each start) report to whichever timer is current. The state hangs off the
-- os library table, which survives the module reload.
local shared = rawget(os, "__beeTiming")
if not shared then shared = {}; rawset(os, "__beeTiming", shared) end
M.shared = shared

-- a hardware call timed against the current timer (passthrough when none)
local function timedCall(name, fn, ...)
  local T = shared.current
  if not T then return fn(...) end
  local t0 = T.now()
  T.hwDepth = T.hwDepth + 1
  local r = table.pack(pcall(fn, ...))
  T.hwDepth = T.hwDepth - 1
  local dt = T.now() - t0
  T.add("hw." .. name, dt)
  if T.hwDepth == 0 then T.add("hw total", dt) end
  if not r[1] then error(r[2], 0) end
  return table.unpack(r, 2, r.n)
end
M.timedCall = timedCall

-- wrap a component proxy's methods in place (OpenOS methods are callable
-- tables, not functions); once per proxy, for the robot's whole uptime
function M.wrapProxy(p, tag)
  if rawget(p, "__timed") then return end
  local names = {}
  for k, v in pairs(p) do
    local mt = type(v) == "table" and getmetatable(v)
    if type(v) == "function" or (mt and mt.__call) then names[#names + 1] = k end
  end
  for _, k in ipairs(names) do
    local v, name = p[k], tag .. "." .. tostring(k)
    p[k] = function(...) return timedCall(name, v, ...) end
  end
  rawset(p, "__timed", true)
end

-- Put OpenOS's own os.sleep back (boot/02_os.lua, verbatim). The first
-- timing build (dd679b3) wrapped os.sleep in a closure over that run's whole
-- world, re-wrapping on every mc/run start: each restart kept the previous
-- run's world alive (in-game: 921 -> 84 KiB free after the scan, then OOM).
-- os.sleep is global, so only replacing it frees them.
function M.resetSleep()
  local okC, computer = pcall(require, "computer")
  local okE, event = pcall(require, "event")
  if not (okC and okE and type(computer) == "table" and type(event) == "table"
      and computer.uptime and event.pull) then return false end
  os.sleep = function(timeout)
    checkArg(1, timeout, "number", "nil")
    local deadline = computer.uptime() + (timeout or 0)
    repeat
      event.pull(deadline - computer.uptime())
    until computer.uptime() >= deadline
  end
  shared.sleepWrapped = false
  return true
end

-- os.sleep, once per boot
function M.wrapSleep()
  if not os.sleep or shared.sleepWrapped then return end
  local sleep = os.sleep
  shared.sleepWrapped = true
  os.sleep = function(...) return timedCall("os.sleep", sleep, ...) end
end

function M.new()
  local T = { now = clockFn(), acc = {}, depth = 0, hwDepth = 0 }
  shared.current = T
  T.roundStart = T.now()
  local function add(key, dt)
    local a = T.acc[key]
    if not a then a = { t = 0, n = 0 }; T.acc[key] = a end
    a.t, a.n = a.t + dt, a.n + 1
  end
  T.add = add

  -- a world API function: inclusive time; the outermost call also feeds "api total"
  function T.api(name, fn)
    return function(...)
      local t0 = T.now()
      T.depth = T.depth + 1
      local r = table.pack(pcall(fn, ...))
      T.depth = T.depth - 1
      local dt = T.now() - t0
      add("api." .. name, dt)
      if T.depth == 0 then add("api total", dt) end
      if not r[1] then error(r[2], 0) end
      return table.unpack(r, 2, r.n)
    end
  end

  -- a hardware leaf: only the outermost hardware call counts (legacy.harvestSite
  -- calls ic.* inside; those still show under their own name, but "hw total"
  -- counts the harvest once)
  function T.hw(name, fn)
    return function(...) return timedCall(name, fn, ...) end
  end

  -- a proxy whose functions are timed; non-function fields read through,
  -- writes land on the proxy (tests swap legacy functions this way)
  function T.wrapLib(lib, tag)
    if type(lib) ~= "table" then return lib end
    return setmetatable({}, { __index = function(t, k)
      local v = lib[k]
      if type(v) == "function" then
        local f = T.hw(tag .. "." .. tostring(k), v)
        rawset(t, k, f)
        return f
      end
      return v
    end })
  end

  local function top(prefix, n, skip)
    local list = {}
    for k, a in pairs(T.acc) do
      if k:sub(1, #prefix) == prefix and k ~= skip then list[#list + 1] = { k = k:sub(#prefix + 1), t = a.t, n = a.n } end
    end
    table.sort(list, function(a, b) return a.t > b.t end)
    local out = {}
    for i = 1, math.min(n, #list) do
      out[#out + 1] = string.format("%s %.1fs/%d", list[i].k, list[i].t, list[i].n)
    end
    return table.concat(out, ", ")
  end

  -- one [timing] block for the round so far, then reset
  function T.report(label)
    local wall = T.now() - T.roundStart
    local hwT = (T.acc["hw total"] or { t = 0 }).t
    local apiT = (T.acc["api total"] or { t = 0 }).t
    local lines = {
      string.format("[timing] %s: %.0fs wall; world api %.0fs, hardware %.0fs (%.0f%%), lua/other %.0fs",
        label or "round", wall, apiT, hwT, wall > 0 and 100 * hwT / wall or 0, wall - hwT),
      "[timing]   api: " .. top("api.", 18),
      "[timing]   hw:  " .. top("hw.", 16, nil),
    }
    T.acc, T.roundStart = {}, T.now()
    return table.concat(lines, "\n")
  end
  return T
end

return M
