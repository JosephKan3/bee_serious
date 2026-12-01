--[[
  mc/out.lua -- SHARED CONTRACT (MVP, 2026-12-01). Owner: coordinator.

  User rule: "users shouldn't see all these diagnostics ... debug mode only".
  Two channels:
    out.say(fmt, ...)  -- for the USER: always on the screen (and in the log)
    out.dbg(fmt, ...)  -- diagnostics: always in the log file, on the screen
                          only when config.debug is true
  mc/run wires `sink` (the log file writer) and `screen` (the real print)
  at startup. Until the UI session converts mc/run's prints, plain print()
  keeps working exactly as before (everything is visible, i.e. debug-like).
--]]
local M = { debug = false }

local function fmt(f, ...)
  if select("#", ...) > 0 then return string.format(f, ...) end
  return tostring(f)
end

M.sink = function(_) end      -- log file line writer (set by mc/run)
M.screen = function(s) io.write(s, "\n") end  -- set by mc/run (raw print)

function M.configure(opts)
  if opts.debug ~= nil then M.debug = opts.debug and true or false end
  if opts.sink then M.sink = opts.sink end
  if opts.screen then M.screen = opts.screen end
end

function M.say(f, ...)
  local s = fmt(f, ...)
  M.sink(s); M.screen(s)
end

function M.dbg(f, ...)
  local s = fmt(f, ...)
  M.sink(s)
  if M.debug then M.screen(s) end
end

return M
