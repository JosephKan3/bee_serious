--[[
  mc/user_cmds.lua -- SHARED CONTRACT (MVP, 2026-12-01). Owner: coordinator.

  Commands the USER queues from the robot's UI; mc/run hands them to the
  feature that owns each one at the end of a round (never mid-visit):
    scan_input       -> envcheck: scan the input chest (finished mutations,
                        fresh princesses / drones)
    fulfil_requests  -> requests: scan the request chest, return the tokens
                        to the menu chest, breed the drones
    shutdown         -> ui: clean shutdown (fly to the charger, face home,
                        save state, mark clean, stop)
  Queue file: one command per line in /home/user_cmds.txt, oldest first.
  Pure apart from load/save (injectable io).
--]]
local M = {}

M.FILE = "/home/user_cmds.txt"

M.KNOWN = {
  scan_input = "envcheck",
  fulfil_requests = "requests",
  shutdown = "ui",
}

function M.parse(text)
  local q = {}
  for line in tostring(text or ""):gmatch("[^\r\n]+") do
    local c = line:match("^%s*(%S+)")
    if c and M.KNOWN[c] then q[#q + 1] = c end
  end
  return q
end

function M.format(q) return #q > 0 and (table.concat(q, "\n") .. "\n") or "" end

-- add unless the same command is already queued
function M.push(q, cmd)
  assert(M.KNOWN[cmd], "unknown user command " .. tostring(cmd))
  for _, c in ipairs(q) do if c == cmd then return false end end
  q[#q + 1] = cmd
  return true
end

-- remove and return every queued command owned by `owner` (in order)
function M.takeFor(q, owner)
  local mine, rest = {}, {}
  for _, c in ipairs(q) do
    if M.KNOWN[c] == owner then mine[#mine + 1] = c else rest[#rest + 1] = c end
  end
  for i = #q, 1, -1 do q[i] = nil end
  for i, c in ipairs(rest) do q[i] = c end
  return mine
end

function M.load(path, io_)
  io_ = io_ or io
  local f = io_.open(path or M.FILE, "r")
  if not f then return {} end
  local s = f:read("*a"); f:close()
  return M.parse(s)
end

function M.save(q, path, io_)
  local ok, text = pcall(M.format, q)
  if not ok then return nil, tostring(text) end
  return require("mc.notices").writeAtomic(path or M.FILE, text, io_)
end

return M
