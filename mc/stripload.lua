--[[
  mc/stripload.lua -- keep only STRIPPED functions of the robot's modules
  (user 2026-12-02: memory; OpenComputers.cfg allowBytecode=true).

  Code is ~830 KiB of a 2048 KiB robot; line numbers and local names are
  ~28% of it. install() wraps the global loadfile (OpenOS's require goes
  through it): a /home .lua file is compiled from source as usual, dumped
  without debug info (string.dump(f, true)) and loaded again from that
  binary, so only the slim copy stays. Error messages then show "?" for line
  numbers.

  Needs the server to allow bytecode; without it install() does nothing and
  says why. Idempotent (OpenOS globals outlive programs).
--]]
local M = {}

local MARK = "__bee_stripload"

function M.supported()
  if type(string.dump) ~= "function" then return false, "string.dump missing" end
  local ok, bin = pcall(string.dump, function() return 1 end, true)
  if not ok then return false, "string.dump failed" end
  local f = load(bin, "=probe", "b")
  if not (f and f() == 1) then return false, "binary chunks refused (allowBytecode=false)" end
  return true
end

-- path filter: only our own code (never OpenOS's /lib or /bin)
M.PREFIX = "^/home/"
local function ours(path) return type(path) == "string" and path:match(M.PREFIX) ~= nil end

function M.install()
  if rawget(_G, MARK) then return true, "already on" end
  local ok, why = M.supported()
  if not ok then return false, why end
  local realLoadfile = loadfile
  local function slim(path, mode, env)
    local f, err = realLoadfile(path, mode, env)
    if not f or not ours(path) then return f, err end
    local okD, bin = pcall(string.dump, f, true)
    if not okD then return f end
    -- an explicit nil env would leave the chunk with NO globals
    local g
    if env ~= nil then g = load(bin, "=" .. path, "b", env) else g = load(bin, "=" .. path, "b") end
    return g or f
  end
  rawset(_G, MARK, realLoadfile)
  _G.loadfile = slim
  return true, "modules load stripped (no debug info)"
end

function M.uninstall()
  local real = rawget(_G, MARK)
  if real then _G.loadfile = real; rawset(_G, MARK, nil) end
end

return M
