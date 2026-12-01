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

function M.new()
  local T = { now = clockFn(), acc = {}, depth = 0, hwDepth = 0 }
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
    return function(...)
      local t0 = T.now()
      T.hwDepth = T.hwDepth + 1
      local r = table.pack(pcall(fn, ...))
      T.hwDepth = T.hwDepth - 1
      local dt = T.now() - t0
      add("hw." .. name, dt)
      if T.hwDepth == 0 then add("hw total", dt) end
      if not r[1] then error(r[2], 0) end
      return table.unpack(r, 2, r.n)
    end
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
      "[timing]   api: " .. top("api.", 10),
      "[timing]   hw:  " .. top("hw.", 10, nil),
    }
    T.acc, T.roundStart = {}, T.now()
    return table.concat(lines, "\n")
  end
  return T
end

return M
