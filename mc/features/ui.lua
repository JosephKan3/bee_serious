--[[
  mc/features/ui.lua -- OWNED BY THE UI SESSION (MVP, 2026-12-01).

  What the USER sees and does on the robot (hooks: see mc/features.lua):
    * the screen: a panel (bank status, notices + what to do, queued
      commands / requests, the keys) above a scrolling log of out.say lines
      (diagnostics only with config.debug; they always go to mc_run.log)
    * keys: S = scan the input chest, F = fulfil requests, Q = shut down,
      A = acknowledge every notice (same as flipping the lamp lever off)
    * clean / dirty restart: runEnd flies home, checks the charger and writes
      CLEAN_FLAG; the next startup consumes it. No flag = the last run did
      not end cleanly -> `dirty_shutdown` notice (mc/boot.lua also asks the
      user to put the robot on its charger before mc/run's orient probe)
    * the lamp: a lever on a side of the lamp next to the charger (found by the robot itself,
      cached in LAMP_FILE). Unacknowledged notice -> the robot flips the
      lever ON (useDown from above); the user flips it OFF = acknowledged.
      Checked when a notice is new, when the robot is about to charge, and
      every config.lampCheckRounds rounds while lit.
    * honey: cargo honey low -> count the honey chest (honey drops and
      honeydew both count); chest + cargo below config.honeyLowAt ->
      `honey_low` notice (removed again once refilled)

  The M.* functions without hardware arguments are pure (mc/features/ui_test.lua).
--]]
local M = {}

M.CLEAN_FLAG = "/home/mc_clean"
M.LAMP_FILE = "/home/mc_lamp.dat"
M.BANK_FILE = "/home/bank_report.txt"
M.LOG_KEEP = 40          -- log lines kept for redraws

-- ---------------------------------------------------------------- pure --

M.KEYS = {
  s = { cmd = "scan_input", label = "Scan input" },
  f = { cmd = "fulfil_requests", label = "Requests" },
  q = { cmd = "shutdown", label = "Shut down" },
  a = { ack = true, label = "Ack" },
}
M.KEY_ORDER = { "s", "f", "a", "q" }

M.CMD_TEXT = {
  scan_input = "scan the input chest",
  fulfil_requests = "fulfil requests",
  shutdown = "shut down",
}

-- what a key press means: { cmd = ... } | { ack = true } | nil
function M.keyAction(ch)
  if type(ch) == "number" then
    if ch <= 0 or ch > 255 then return nil end
    ch = string.char(ch)
  end
  return M.KEYS[tostring(ch or ""):lower()]
end

-- honey drops AND honeydew (never a "Honey Comb")
function M.isHoney(stack)
  if type(stack) ~= "table" then return false end
  local s = ((stack.name or "") .. " " .. (stack.label or "")):lower()
  if s:find("comb", 1, true) then return false end
  return s:find("honey", 1, true) ~= nil
end

-- bank_report.txt -> { counts = {status = n}, rows = {{name, status}} }
function M.parseBankReport(text)
  local out = { counts = {}, rows = {} }
  local inTable = false
  for line in tostring(text or ""):gmatch("[^\r\n]*") do
    if line:match("^species%s+status") then inTable = true
    elseif inTable then
      if line:match("^%s*$") or line:match("^stacks") then break end
      local name = line:sub(1, 16):match("^(.-)%s*$")
      local status = line:sub(18, 31):match("^(.-)%s*$")
      if name ~= "" and status ~= "" then
        out.rows[#out.rows + 1] = { name = name, status = status }
        out.counts[status] = (out.counts[status] or 0) + 1
      end
    end
  end
  return out
end

local SHORT = { ["TRAITMAX BANK"] = "TM", traitmaxing = "tm..", ["pure bank"] = "pure",
  building = "bld", ["carriers only"] = "carr" }
local STATUS_ORDER = { "TRAITMAX BANK", "traitmaxing", "pure bank", "building", "carriers only" }

local function cut(s, w)
  s = tostring(s or "")
  if #s <= w then return s end
  if w <= 1 then return s:sub(1, w) end
  return s:sub(1, w - 1) .. "~"
end
M._cut = cut

-- word-wrap to width w (hard-cuts words longer than w)
function M.wrap(s, w)
  local lines, cur = {}, ""
  for word in tostring(s or ""):gmatch("%S+") do
    while #word > w do
      if cur ~= "" then lines[#lines + 1] = cur; cur = "" end
      lines[#lines + 1] = word:sub(1, w); word = word:sub(w + 1)
    end
    if cur == "" then cur = word
    elseif #cur + 1 + #word <= w then cur = cur .. " " .. word
    else lines[#lines + 1] = cur; cur = word end
  end
  if cur ~= "" or #lines == 0 then lines[#lines + 1] = cur end
  return lines
end

--[[ the panel above the log, as plain strings (each <= W chars).
  model = { name, round, status, stopping, bank = parseBankReport(...),
            notices = {pending notice}, queued = {cmd}, requests = {line},
            lampLit, lampFound, debug }
  maxRows: the panel never takes more (the log keeps the rest). --]]
function M.titleRow(model, W)
  local head = tostring(model.name or "Bee robot")
  if model.round then head = head .. "  round " .. model.round end
  head = head .. "  " .. (model.stopping and "SHUTTING DOWN after this round" or tostring(model.status or ""))
  return cut(head, W)
end

function M.renderPanel(model, W, maxRows)
  local rows = {}
  local function add(s) rows[#rows + 1] = cut(s, W) end
  add(M.titleRow(model, W))
  -- banks
  local b = model.bank
  if b and #b.rows > 0 then
    local parts = {}
    for _, st in ipairs(STATUS_ORDER) do
      if (b.counts[st] or 0) > 0 then parts[#parts + 1] = b.counts[st] .. " " .. st end
    end
    add("Banks: " .. table.concat(parts, ", "))
    local sp = {}
    for _, r in ipairs(b.rows) do
      if r.status ~= "carriers only" then sp[#sp + 1] = r.name .. ":" .. (SHORT[r.status] or r.status) end
    end
    if #sp > 0 then add("  " .. table.concat(sp, " ")) end
  else
    add("Banks: (no report yet)")
  end
  -- notices: the reason for the user to look at the screen
  local pend = model.notices or {}
  if #pend == 0 then
    add("Nothing needs you right now.")
  else
    add(string.format("NEEDS YOU (%d):%s", #pend,
      model.lampLit and "  lamp on: flip lever off when done" or ""))
    for _, n in ipairs(pend) do
      add(" ! " .. tostring(n.text))
      if n.todo then
        for _, l in ipairs(M.wrap(n.todo, W - 5)) do add("   > " .. l) end
      end
    end
  end
  -- queue + requests
  if model.queued and #model.queued > 0 then
    local q = {}
    for _, c in ipairs(model.queued) do q[#q + 1] = M.CMD_TEXT[c] or c end
    add("Queued: " .. table.concat(q, ", "))
  end
  for _, l in ipairs(model.requests or {}) do add("Request: " .. l) end
  -- keys (last panel row, always kept)
  local k = {}
  for _, ch in ipairs(M.KEY_ORDER) do k[#k + 1] = "[" .. ch:upper() .. "]" .. M.KEYS[ch].label end
  local keys = cut(table.concat(k, " "), W)
  maxRows = maxRows or #rows + 1
  if #rows + 1 > maxRows then
    local keep = math.max(1, maxRows - 2)
    local more = #rows - keep
    for i = #rows, keep + 1, -1 do rows[i] = nil end
    rows[#rows + 1] = cut(string.format("  (+%d more line(s): see notices.dat)", more), W)
  end
  rows[#rows + 1] = keys
  return rows
end

-- x ranges of the key labels on the keys row (for touch)
function M.keyHits(W)
  local hits, x = {}, 1
  for _, ch in ipairs(M.KEY_ORDER) do
    local s = "[" .. ch:upper() .. "]" .. M.KEYS[ch].label
    if x > W then break end
    hits[#hits + 1] = { x1 = x, x2 = math.min(W, x + #s - 1), key = ch }
    x = x + #s + 1
  end
  return hits
end

--[[ the lamp protocol (mc/notices header). lamp = { lit, litKeys = {key=true} }
  pendingKeys = list of unacked notice keys, leverOn = what the geolyzer read.
  Returns { ack = {keys to acknowledge}, flip = "on" | "off" | nil } and
  updates lamp in place. --]]
function M.lampStep(lamp, pendingKeys, leverOn)
  local r = { ack = {} }
  lamp.litKeys = lamp.litKeys or {}
  local pending = {}
  for _, k in ipairs(pendingKeys) do pending[k] = true end
  if lamp.lit and not leverOn then
    -- the user flipped it off: everything that was pending when it lit is seen
    for k in pairs(lamp.litKeys) do if pending[k] then r.ack[#r.ack + 1] = k; pending[k] = nil end end
    table.sort(r.ack)
    lamp.litKeys = {}
  end
  local left = {}
  for _, k in ipairs(pendingKeys) do if pending[k] then left[#left + 1] = k end end
  local want = #left > 0
  if want and not leverOn then r.flip = "on"
  elseif not want and leverOn then r.flip = "off" end -- e.g. acked on the screen
  lamp.lit = want
  if want then for _, k in ipairs(left) do lamp.litKeys[k] = true end else lamp.litKeys = {} end
  return r
end

-- does the lamp need a visit this round? (avoid a flight every round)
function M.lampVisitDue(lamp, pendingKeys, round, chargingNow, every)
  lamp.litKeys = lamp.litKeys or {}
  for _, k in ipairs(pendingKeys) do if not lamp.litKeys[k] then return true, "new notice" end end
  if lamp.lit then
    if chargingNow then return true, "charging" end
    every = every or 5
    if round and every > 0 and round % every == 0 then return true, "periodic" end
    if #pendingKeys == 0 then return true, "acked on screen" end
  end
  return false
end

-- neighbour cells of home, nearest first (where the user puts the lever)
function M.leverSearchCells(radius)
  local cells = {}
  for r = 1, radius or 2 do
    for dx = -r, r do
      for dz = -r, r do
        if math.max(math.abs(dx), math.abs(dz)) == r then cells[#cells + 1] = { x = dx, z = dz } end
      end
    end
  end
  table.sort(cells, function(a, b)
    local da, db = a.x * a.x + a.z * a.z, b.x * b.x + b.z * b.z
    if da ~= db then return da < db end
    if a.x ~= b.x then return a.x < b.x end
    return a.z < b.z
  end)
  return cells
end

-- the lever sits on one of the lamp's 4 cardinal sides (user design,
-- 2026-12-01); never the charger cell itself
function M.leverCandidates(lamp)
  local out = {}
  for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    local x, z = lamp.x + d[1], lamp.z + d[2]
    if not (x == 0 and z == 0) then out[#out + 1] = { x = x, z = z } end
  end
  return out
end

-- lever metadata: bit 8 = powered
function M.leverIsOn(meta)
  return math.floor((tonumber(meta) or 0) / 8) % 2 == 1
end

-- honey verdict: returns "low" | "ok"
function M.honeyVerdict(cargo, chest, lowAt)
  return ((cargo or 0) + (chest or 0)) < (lowAt or 32) and "low" or "ok"
end

-- ------------------------------------------------------------- hardware --

local S = nil  -- this run's UI state (reset by M.startup)

local function fsx() local ok, fs = pcall(require, "filesystem"); return ok and fs or nil end

local function readFile(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end

local function ser() return require("serialization") end

local function loadLamp()
  local s = readFile(M.LAMP_FILE)
  local ok, t = pcall(function() return s and ser().unserialize(s) end)
  return (ok and type(t) == "table") and t or {}
end

local function saveLamp(t)
  local f = io.open(M.LAMP_FILE, "w")
  if f then f:write(ser().serialize(t)); f:close() end
end

local function pendingKeys(notices)
  local N = require("mc.notices")
  local keys = {}
  for _, n in ipairs(N.pending(notices)) do keys[#keys + 1] = n.key end
  return keys
end

-- ---- screen

local function gpu(component)
  if component and component.isAvailable("gpu") then return component.gpu end
end

local function model(f)
  local N = require("mc.notices")
  local m = { name = S.name, round = S.round, status = S.status, stopping = S.stopping,
    bank = S.bank, notices = N.pending(f.notices or N.new()), queued = f.cmds or {},
    lampLit = S.lamp and S.lamp.lit, requests = {} }
  -- optional hook in the requests feature: a few lines about queued requests
  local ok, R = pcall(require, "mc.features.requests")
  if ok and type(R) == "table" and type(R.uiLines) == "function" then
    local ok2, lines = pcall(R.uiLines, f)
    if ok2 and type(lines) == "table" then m.requests = lines end
  end
  return m
end

local function drawLog()
  local g = S.gpu
  if not g then return end
  local top = S.panelRows + 2
  local h = S.H - top + 1
  if h < 1 then return end
  g.fill(1, top, S.W, h, " ")
  -- bottom-aligned, like the scrolling in logLine
  local first = math.max(1, #S.log - h + 1)
  for i = first, #S.log do g.set(1, S.H - (#S.log - i), S.log[i]) end
end

function M.redraw(f)
  if not S then return end
  S.f = f or S.f
  local g = S.gpu
  if not g then return end
  local rows = M.renderPanel(model(S.f), S.W, math.max(3, S.H - 5))
  S.panelRows = #rows
  g.fill(1, 1, S.W, #rows + 1, " ")
  for i, r in ipairs(rows) do g.set(1, i, r) end
  g.set(1, #rows + 1, string.rep("-", S.W))
  S.keyRow = #rows
  drawLog()
end

-- out.screen replacement: append to the log area (wrapped), scroll with copy
local function logLine(s)
  if not S then return end
  local lines = M.wrap(tostring(s), S.W)
  for _, l in ipairs(lines) do
    S.log[#S.log + 1] = l
    if #S.log > M.LOG_KEEP then table.remove(S.log, 1) end
    local g = S.gpu
    if g then
      local top = S.panelRows + 2
      local h = S.H - top + 1
      if h >= 2 then g.copy(1, top + 1, S.W, h - 1, 0, -1) end
      if h >= 1 then g.fill(1, S.H, S.W, 1, " "); g.set(1, S.H, l) end
    end
  end
end
M._logLine = logLine

local function setStatus(text)
  if not S then return end
  S.status = text
  if S.gpu then
    S.gpu.fill(1, 1, S.W, 1, " ")
    S.gpu.set(1, 1, M.titleRow(S, S.W))
  end
end
M.setStatus = setStatus

-- ---- keys (event listener: runs whenever the run yields, e.g. os.sleep)

local function onKey(ch)
  local a = M.keyAction(ch)
  if not (a and S and S.f) then return end
  local f = S.f
  if a.ack then
    local n = require("mc.notices").ackAll(f.notices)
    require("mc.notices").save(f.notices)
    f.out.say("acknowledged %d notice(s)", n)
  else
    local C = require("mc.user_cmds")
    -- push into the live table too: a hook running right now saves it
    local new = C.push(f.cmds, a.cmd)
    if new then C.save(f.cmds) end
    if a.cmd == "shutdown" then S.stopping = true end
    if new then f.out.say("queued: %s", M.CMD_TEXT[a.cmd] or a.cmd) end
  end
  M.redraw(f)
end

local function listen()
  local ok, event = pcall(require, "event")
  if not ok then return end
  -- a previous run's listener (OC globals outlive runs): drop it first
  M.stopListening()
  local h = {
    key = function(_, _, ch) pcall(onKey, ch) end,
    touch = function(_, _, x, y)
      if S and S.keyRow and y == S.keyRow then
        for _, hit in ipairs(M.keyHits(S.W)) do
          if x >= hit.x1 and x <= hit.x2 then pcall(onKey, hit.key) end
        end
      end
    end,
  }
  event.listen("key_down", h.key)
  event.listen("touch", h.touch)
  _G.__mcUiListeners = h
end

function M.stopListening()
  local h = rawget(_G, "__mcUiListeners")
  if not h then return end
  local ok, event = pcall(require, "event")
  if ok then
    event.ignore("key_down", h.key)
    event.ignore("touch", h.touch)
  end
  _G.__mcUiListeners = nil
end

-- ---- lamp

local function analyzeDown(f)
  local geo = f.component.isAvailable("geolyzer") and f.component.geolyzer
  if not geo then return nil end
  return geo.analyze(f.sides.down)
end

local function isLever(b) return b and tostring(b.name):lower():find("lever", 1, true) ~= nil end
local function isLamp(b) return b and tostring(b.name):lower():find("lamp", 1, true) ~= nil end

-- find the lever: the cached spot, the setup scan's spot, else the LAMP in
-- the cells around home and then the lamp's 4 cardinal sides. Returns
-- {x,z} or nil. The robot ends wherever it stopped.
local function locateLever(f)
  local seen = {}   -- "x,z" -> analyze result (false = unreachable)
  local function look(p)
    local k = p.x .. "," .. p.z
    if seen[k] == nil then
      seen[k] = f.nav.gotoXZ(p.x, p.z) and (analyzeDown(f) or false) or false
    end
    return seen[k]
  end
  local function leverAt(p, src)
    if p and isLever(look(p)) then
      f.out.dbg("[lamp] lever at (%d,%d) (%s)", p.x, p.z, src)
      return { x = p.x, z = p.z }
    end
  end
  local p = leverAt(S.lamp.pos, "cached") or leverAt(f.config.lampLeverPos, "setup scan")
  if p then return p end
  for _, c in ipairs(M.leverSearchCells(f.config.lampSearchRadius or 1)) do
    local b = look(c)
    if isLever(b) then return leverAt(c, "searched") end
    if isLamp(b) then
      f.out.dbg("[lamp] lamp at (%d,%d)", c.x, c.z)
      for _, n in ipairs(M.leverCandidates(c)) do
        p = leverAt(n, "next to the lamp")
        if p then return p end
      end
    end
  end
  f.out.dbg("[lamp] no lever found around home")
  return nil
end

-- fly to the lever, read it, flip it as the protocol says
local function lampVisit(f, why)
  if not S.lamp.pos then return end
  if not f.nav.gotoXZ(S.lamp.pos.x, S.lamp.pos.z) then
    f.out.dbg("[lamp] could not reach the lever (%s)", why); return
  end
  local b = analyzeDown(f)
  if not isLever(b) then
    f.out.dbg("[lamp] no lever at (%d,%d) any more", S.lamp.pos.x, S.lamp.pos.z)
    S.lamp.pos = nil; saveLamp(S.lamp); return
  end
  local on = M.leverIsOn(b.metadata)
  local N = require("mc.notices")
  local r = M.lampStep(S.lamp, pendingKeys(f.notices), on)
  for _, k in ipairs(r.ack) do N.ack(f.notices, k) end
  if #r.ack > 0 then f.out.say("lamp switched off by you: %d notice(s) acknowledged", #r.ack) end
  if r.flip then
    f.robot.useDown()
    local after = analyzeDown(f)
    local nowOn = after and M.leverIsOn(after.metadata)
    if nowOn ~= (r.flip == "on") then
      f.out.dbg("[lamp] flip %s did not take (meta %s -> %s)", r.flip, tostring(b.metadata),
        tostring(after and after.metadata))
      if r.flip == "on" then S.lamp.lit = false; S.lamp.litKeys = {} end
    else
      f.out.dbg("[lamp] lever %s (%s)", r.flip, why)
    end
  end
  saveLamp(S.lamp)
end

-- ---- honey

local function countChestHoney(f)
  local pos = f.config.honeyStoragePos
  if not pos then return nil, "no honey chest" end
  if not f.nav.gotoXZ(pos.x, pos.z) then return nil, "could not reach the honey chest" end
  local ic, down = f.component.inventory_controller, f.sides.down
  local n = 0
  local ok = pcall(function()
    local it = ic.getAllStacks(down)
    for _ = 1, it.count() do
      local st = it()
      if M.isHoney(st) then n = n + (st.size or 0) end
    end
  end)
  if not ok then
    n = 0
    for slot = 1, ic.getInventorySize(down) or 0 do
      local st = ic.getStackInSlot(down, slot)
      if M.isHoney(st) then n = n + (st.size or 0) end
    end
  end
  return n
end

local function honeyCheck(f, round)
  local lowAt = f.config.honeyLowAt or 32
  local cargo = (f.ctx and f.ctx.state and f.ctx.state.honeyCount) or 0
  if cargo >= lowAt then
    if require("mc.notices").remove(f.notices, "honey_low") then f.out.say("honey: stocked again") end
    return
  end
  -- cargo is low: look in the chest (not every round: it is a flight)
  if S.honeyCheckedRound and round - S.honeyCheckedRound < (f.config.honeyCheckRounds or 3) then return end
  S.honeyCheckedRound = round
  local chest, why = countChestHoney(f)
  if not chest then f.out.dbg("[honey] %s", why); return end
  -- TOP UP while here (user 2026-12-02, Molly: "why isn't it just taking
  -- out honey? why is it still 11?"): the cycle only restocked an EMPTY
  -- honey slot, so cargo sat at 11 < 32 and this check flew here every 3
  -- rounds just to count a chest of 64. Fill the slot from it now.
  local w = f.world
  if chest > 0 and w and w.refuelFromHoneyBarrel then
    local okR, r = pcall(w.refuelFromHoneyBarrel, f.ctx)
    local now = (f.ctx and f.ctx.state and f.ctx.state.honeyCount) or cargo
    f.out.dbg("[honey] topped up: %s", okR and tostring(r) or ("failed: " .. tostring(r)))
    if okR and now > cargo then chest, cargo = math.max(0, chest - (now - cargo)), now end
  end
  f.out.dbg("[honey] cargo %d + chest %d (low below %d)", cargo, chest, lowAt)
  local N = require("mc.notices")
  if M.honeyVerdict(cargo, chest, lowAt) == "low" then
    if N.add(f.notices, { key = "honey_low", kind = "honey_low",
        text = string.format("Honey is low: %d left (robot %d, chest %d)", cargo + chest, cargo, chest),
        todo = "Put honey drops or honeydew into the honey chest", reopen = true }, os.time()) then
      f.out.say("honey is low: refill the honey chest")
    end
  elseif N.remove(f.notices, "honey_low") then
    f.out.say("honey: stocked again")
  end
end

-- ---- clean flag

-- at startup: was the last run's end clean? (consumes the flag)
function M.consumeCleanFlag()
  local fs = fsx()
  if fs and fs.exists(M.CLEAN_FLAG) then fs.remove(M.CLEAN_FLAG); return true end
  return false
end

local function writeCleanFlag()
  local f = io.open(M.CLEAN_FLAG, "w")
  if f then f:write(tostring(os.time()), "\n"); f:close() end
end

local function readName()
  local s = readFile("/home/whoami.txt")
  return s and s:match("^([^\r\n]+)") or "Bee robot"
end

-- ---------------------------------------------------------------- hooks --

function M.startup(f)
  S = { name = readName(), status = "starting: scanning the pen", log = {}, lamp = loadLamp(),
    panelRows = 1, f = f }
  local g = gpu(f.component)
  if g then
    S.gpu = g
    S.W, S.H = g.getResolution()
    g.fill(1, 1, S.W, S.H, " ")
    f.out.configure({ screen = logLine })
  end
  local N = require("mc.notices")
  if M.consumeCleanFlag() then
    f.out.dbg("[ui] last shutdown was clean")
  else
    N.add(f.notices, { key = "dirty_shutdown", kind = "dirty_shutdown",
      text = "The robot was not shut down cleanly last time",
      todo = "Nothing to do if it is on its charger; press Q to shut down cleanly next time",
      reopen = true }, os.time())
  end
  local okB, text = pcall(readFile, M.BANK_FILE)
  S.bank = okB and text and M.parseBankReport(text) or nil
  listen()
  -- live "what it is doing" in the title row (legacy Status, e.g. "Walking to")
  local okSt, Status = pcall(require, "bee_keeper_status")
  if okSt and type(Status) == "table" then
    Status.onChange = function() pcall(setStatus, tostring(Status.step)) end
  end
  M.redraw(f)
  -- the lamp: find the lever once (robot is on the charger now), then sync
  if f.config.lamp ~= false then
    if not S.lamp.pos then
      S.lamp.pos = locateLever(f)
      saveLamp(S.lamp)
    end
    if S.lamp.pos then lampVisit(f, "startup") end
    f.nav.gotoHome()
  end
  f.out.say("%s: started%s", S.name, S.lamp.pos and "" or " (no lamp lever found)")
  M.redraw(f)
end

function M.roundEnd(f, round)
  if not S then return end
  S.f, S.round = f, round
  local C, N = require("mc.user_cmds"), require("mc.notices")
  for _, c in ipairs(C.takeFor(f.cmds, "ui")) do
    if c == "shutdown" and not S.stopRequested then
      S.stopRequested, S.stopping = true, true
      f.requestStop("shut down by the user")
      f.out.say("shutting down: finishing this round, then flying to the charger")
    end
  end
  local okB, text = pcall(readFile, M.BANK_FILE)
  if okB and text then S.bank = M.parseBankReport(text) end
  honeyCheck(f, round)
  if f.config.lamp ~= false and S.lamp.pos then
    local charging = f.world and f.world.needCharge and f.world.needCharge(f.ctx)
    local due, why = M.lampVisitDue(S.lamp, pendingKeys(f.notices), round, charging or S.stopRequested,
      f.config.lampCheckRounds)
    if due then lampVisit(f, why) end
  end
  N.prune(f.notices, os.time(), f.config.noticeKeepSeconds or 86400)
  setStatus("running")
  M.redraw(f)
end

function M.runEnd(f)
  if not S then return end
  S.f = f
  setStatus("going home")
  if f.config.lamp ~= false and S.lamp.pos and #pendingKeys(f.notices) > 0 then lampVisit(f, "run end") end
  local ok = f.nav.gotoHome()
  local below = analyzeDown(f)
  local onCharger = ok and below and tostring(below.name):lower():find("charger", 1, true)
  if onCharger then
    writeCleanFlag()
    setStatus(S.stopRequested and "SHUT DOWN - safe to switch off" or "finished - on the charger")
    f.out.say("on the charger: clean shutdown recorded")
  else
    setStatus("STOPPED - not on the charger")
    f.out.say("not on the charger (below: %s): put the robot on its charger", tostring(below and below.name))
  end
  M.stopListening()
  local okSt, Status = pcall(require, "bee_keeper_status")
  if okSt and type(Status) == "table" then Status.onChange = nil end
  M.redraw(f)
end

-- for mc/boot after mc/run returned (also when it died before runEnd)
function M.cleanup()
  M.stopListening()
  S = nil
end

return M
