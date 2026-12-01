--[[
  mc/notices.lua -- SHARED CONTRACT (MVP, 2026-12-01). Owner: coordinator
  session; feature sessions USE it, change it only through the coordinator.

  A notice is something the USER has to act on. Any feature adds one; the UI
  lists them; the lamp is lit while any is unacknowledged:
    { key = "mutation:Sinister",    -- unique: re-adding the same key updates
      kind = "mutation_manual",     -- see KINDS
      text = "Sinister can't be bred here (needs the Nether)",
      todo = "Breed it in the Nether from the pair in the output chest",
      t = <os.time() when added>, acked = false }

  Lamp protocol (user, 2026-12-01: a lever + redstone lamp instead of beeping):
  the robot turns the lever ON when an unacknowledged notice exists and the
  lever is off; the USER flips it back OFF, which acknowledges every notice
  that was pending when the robot lit it (M.ackAll). The screen says what to
  do. Hardware side (geolyzer read + useDown) lives in mc/features/ui.lua.

  Pure: the file I/O goes through M.load / M.save with an injectable io.
--]]
local M = {}

M.FILE = "/home/notices.dat"

-- kinds the features raise (add new kinds here, through the coordinator)
M.KINDS = {
  mutation_manual = "a mutation that can't be bred in this pen (envcheck)",
  output_full = "the output chest is full (envcheck / requests)",
  request_done = "a request's drones are in the output chest (requests)",
  honey_low = "the honey chest is (nearly) empty (ui)",
  dirty_shutdown = "the last shutdown was not clean (ui)",
  input_scanned = "the input chest scan finished (envcheck)",
}

function M.new() return { list = {} } end

local function find(t, key)
  for i, n in ipairs(t.list) do if n.key == key then return n, i end end
end

-- add or refresh a notice; returns true when it is NEW or was acked before
-- (i.e. the lamp should come on again)
function M.add(t, n, now)
  assert(type(n) == "table" and n.key and n.kind and n.text, "notice needs key, kind, text")
  local old = find(t, n.key)
  if old then
    local wasAcked = old.acked
    old.kind, old.text, old.todo = n.kind, n.text, n.todo
    if wasAcked and n.reopen then old.acked, old.t = false, now or old.t end
    return wasAcked and n.reopen and true or false
  end
  t.list[#t.list + 1] = { key = n.key, kind = n.kind, text = n.text, todo = n.todo,
    t = now or 0, acked = false }
  return true
end

function M.remove(t, key)
  local _, i = find(t, key)
  if i then table.remove(t.list, i) return true end
  return false
end

function M.ack(t, key)
  local n = find(t, key)
  if n then n.acked = true return true end
  return false
end

function M.ackAll(t)
  local k = 0
  for _, n in ipairs(t.list) do if not n.acked then n.acked = true; k = k + 1 end end
  return k
end

function M.pending(t)
  local out = {}
  for _, n in ipairs(t.list) do if not n.acked then out[#out + 1] = n end end
  return out
end

function M.lampWanted(t) return #M.pending(t) > 0 end

-- drop acknowledged notices older than maxAge seconds (keeps the file small)
function M.prune(t, now, maxAge)
  local keep = {}
  for _, n in ipairs(t.list) do
    if not (n.acked and now and (now - (n.t or 0)) > (maxAge or 86400)) then keep[#keep + 1] = n end
  end
  t.list = keep
end

local function ser() return require("serialization") end

function M.load(path, io_)
  io_ = io_ or io
  local f = io_.open(path or M.FILE, "r")
  if not f then return M.new() end
  local s = f:read("*a"); f:close()
  local ok, t = pcall(ser().unserialize, s)
  if ok and type(t) == "table" and type(t.list) == "table" then return t end
  return M.new()
end

function M.save(t, path, io_)
  io_ = io_ or io
  local f = assert(io_.open(path or M.FILE, "w"))
  f:write(ser().serialize(t)); f:close()
end

return M
