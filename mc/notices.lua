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

-- Write `text` (already built) to path without ever leaving it truncated:
-- Watson ran out of memory inside serialize() after io.open(path, "w") had
-- emptied notices.dat (2026-12-01). The text is built BEFORE anything opens
-- the file, and goes through path..".tmp" + rename when the filesystem
-- library is there (OpenOS), so a failed write keeps the old file.
-- Returns true, or nil + why (never raises).
function M.writeAtomic(path, text, io_)
  io_ = io_ or io
  if type(text) ~= "string" then return nil, "nothing to write" end
  local okFs, fs = pcall(require, "filesystem")
  local useTmp = io_ == io and okFs and type(fs) == "table" and fs.rename
  local target = useTmp and (path .. ".tmp") or path
  local ok, why = pcall(function()
    local f = assert(io_.open(target, "w"))
    local okW, err = pcall(f.write, f, text)
    f:close()
    assert(okW, err)
  end)
  if not ok then
    if useTmp then pcall(fs.remove, target) end
    return nil, tostring(why)
  end
  if useTmp then
    if fs.exists(path) then fs.remove(path) end
    if not fs.rename(target, path) then return nil, "rename failed" end
  end
  return true
end

-- a file that exists but can't be read (out of memory, damaged) loads as an
-- empty table marked `unreadable`, and save() then leaves the file alone, so
-- one bad read never wipes the notices
function M.load(path, io_)
  io_ = io_ or io
  local f = io_.open(path or M.FILE, "r")
  if not f then return M.new() end
  local okR, s = pcall(f.read, f, "*a"); f:close()
  if not okR then local t = M.new(); t.unreadable = true; return t end
  if s == "" then return M.new() end
  local ok, t = pcall(ser().unserialize, s)
  if ok and type(t) == "table" and type(t.list) == "table" then return t end
  local e = M.new(); e.unreadable = true
  return e
end

function M.save(t, path, io_)
  if t.unreadable and #t.list == 0 then return nil, "not saved: the file couldn't be read" end
  local u = t.unreadable; t.unreadable = nil
  local ok, text = pcall(ser().serialize, t)
  t.unreadable = u
  if not ok then return nil, "serialize failed: " .. tostring(text) end
  return M.writeAtomic(path or M.FILE, text, io_)
end

return M
