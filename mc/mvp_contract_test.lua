--[[
  mvp_contract_test.lua -- the shared MVP contract modules (mc/notices,
  mc/user_cmds, mc/out, mc/features). Run from the repo root:
  lua mc/mvp_contract_test.lua
--]]
package.path = "./?.lua;./legacy/?.lua;" .. package.path

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- fake serialization + io (OpenOS has these; plain Lua doesn't)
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
local files = {}
local fakeIo = { open = function(path, mode)
  if mode == "r" then
    if not files[path] then return nil end
    local data = files[path]
    return { read = function() return data end, close = function() end }
  end
  local buf = {}
  return { write = function(_, s) buf[#buf + 1] = s end,
    close = function() files[path] = table.concat(buf) end }
end }

-- notices
local N = require("mc.notices")
local t = N.new()
check("add new notice", N.add(t, { key = "mutation:Sinister", kind = "mutation_manual", text = "x" }, 1))
check("re-add same key is not new", not N.add(t, { key = "mutation:Sinister", kind = "mutation_manual", text = "y" }, 2))
check("re-add updates text", t.list[1].text == "y")
check("lamp wanted", N.lampWanted(t))
N.add(t, { key = "honey", kind = "honey_low", text = "h" }, 3)
check("ackAll acks 2", N.ackAll(t) == 2)
check("lamp off after ack", not N.lampWanted(t))
check("reopen relights", N.add(t, { key = "honey", kind = "honey_low", text = "h", reopen = true }, 4))
check("pending 1", #N.pending(t) == 1)
N.save(t, "/n", fakeIo)
local t2 = N.load("/n", fakeIo)
check("save/load round trip", #t2.list == 2 and #N.pending(t2) == 1)
check("load missing -> empty", #N.load("/missing", fakeIo).list == 0)
N.prune(t2, 100000, 10)
check("prune drops old acked", #t2.list == 1 and t2.list[1].key == "honey")
check("add without text errors", not pcall(N.add, t, { key = "k", kind = "x" }))

-- user commands
local C = require("mc.user_cmds")
local q = C.parse("scan_input\nbogus\nfulfil_requests\n")
check("parse keeps known only", #q == 2)
check("push dedupes", not C.push(q, "scan_input"))
check("push new", C.push(q, "shutdown"))
local mine = C.takeFor(q, "envcheck")
check("takeFor envcheck", #mine == 1 and mine[1] == "scan_input" and #q == 2)
check("takeFor keeps order", q[1] == "fulfil_requests" and q[2] == "shutdown")
C.save(q, "/q", fakeIo)
check("cmds round trip", #C.load("/q", fakeIo) == 2)
check("unknown push errors", not pcall(C.push, q, "rm -rf"))

-- out
local Out = require("mc.out")
local screen, log = {}, {}
Out.configure({ debug = false, screen = function(s) screen[#screen + 1] = s end,
  sink = function(s) log[#log + 1] = s end })
Out.say("hello %d", 1); Out.dbg("diag")
check("say on screen + log", screen[1] == "hello 1" and log[1] == "hello 1")
check("dbg hidden from screen", #screen == 1 and log[2] == "diag")
Out.configure({ debug = true }); Out.dbg("diag2")
check("dbg shown in debug mode", screen[2] == "diag2")

-- features
local F = require("mc.features")
local calls = {}
local fakeReq = function(name)
  if name == "mc.features.ui" then return { roundEnd = function(f, r) calls[#calls + 1] = "ui" .. r end } end
  if name == "mc.features.envcheck" then return { roundEnd = function() error("boom") end } end
  if name == "mc.features.requests" then return {} end
end
local list = F.load({}, fakeReq)
check("loads 3 features", #list == 3)
local errs = F.call(list, "roundEnd", {}, 7)
check("hook called with args", calls[1] == "ui7")
check("failing hook reported", #errs == 1 and errs[1]:find("envcheck.roundEnd"))
errs = F.call(list, "roundEnd", {}, 8)
check("failing hook switched off", #errs == 0 and calls[2] == "ui8")
check("config can disable a feature", #F.load({ features = { envcheck = false } }, fakeReq) == 2)
-- saves never leave a truncated file (Watson: out of memory inside
-- serialize after io.open(path, "w") had emptied notices.dat)
local truncIo = { open = function(path, mode)
  if mode == "r" then return fakeIo.open(path, mode) end
  files[path] = "" -- like a real "w" open
  local buf = {}
  return { write = function(_, s) buf[#buf + 1] = s end,
    close = function() files[path] = table.concat(buf) end }
end }
files["/keep"] = 'local x = 1'
local S = package.loaded["serialization"]
local realSer = S.serialize
S.serialize = function() error("not enough memory") end
local tk = N.new(); N.add(tk, { key = "k", kind = "honey_low", text = "h" }, 1)
local okSave, why = N.save(tk, "/keep", truncIo)
S.serialize = realSer
check("serialize failure: save reports it, no raise", okSave == nil and tostring(why):find("memory") ~= nil)
check("serialize failure: file not truncated", files["/keep"] == 'local x = 1')
files["/bad"] = "{{{ not lua"
local tb = N.load("/bad", fakeIo)
check("unreadable file loads as empty, marked", #tb.list == 0 and tb.unreadable)
N.save(tb, "/bad", truncIo)
check("unreadable + empty: save leaves the file alone", files["/bad"] == "{{{ not lua")
files["/empty"] = ""
check("empty file is a fresh table, not unreadable", not N.load("/empty", fakeIo).unreadable)
check("cmds save never raises", (C.save({ "scan_input" }, "/q2", truncIo)) == true and files["/q2"] == "scan_input\n")

local real = F.load({})
check("real stubs load", #real == 3 and not real[1].broken and not real[2].broken and not real[3].broken)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
