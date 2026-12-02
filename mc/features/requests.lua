--[[
  mc/features/requests.lua -- OWNED BY THE COORDINATOR SESSION (MVP, 2026-12-01).

  User design:
    - MENU chest: one traitmaxed drone token per finished bank (a species
      with a traitmaxed princess and more traitmaxed drones than the bank
      reserve). A token the user takes away is replaced from surplus.
    - REQUEST chest: the user moves tokens there and queues
      `fulfil_requests` in the UI. The robot reads the chest, puts the tokens
      back in the menu and queues one order per token.
    - An order = ONE STACK (64) of traitmaxed drones of that species into the
      OUTPUT chest (drones only: users make princesses themselves).
    - Production: core/nodes/req.lua grows the species traitmax x traitmax in
      every apiary except the special-mutation (foundation) one, different
      species in parallel; a stack is handed out once it sits ABOVE the bank
      reserve (the reserve is never spent).
  State: /home/requests.dat = { queue = { {species=, want=} ... }, menu = {X=true} }
  Hooks: roundEnd (see mc/features.lua). Inactive until the pen has menu,
  request and output chests (config.menuPos / requestPos / outputPos).
--]]
local M = {}

M.STACK = 64
M.FILE = "/home/requests.dat"
M.MENU_CHECK_EVERY = 10 -- rounds between menu-chest reads when nothing changed

-- PURE: what to do this round.
--   state.queue  ordered orders { species, want }
--   stock        world.traitmaxStock: X -> { princesses, drones }
--   reserveD     the bank's drone reserve per species
--   menu         set of species that have a token in the menu chest
-- returns { deliver = { {species, n, index} }, menuAdd = {X...}, grow = {X...} }
function M.plan(state, stock, reserveD, menu)
  local out = { deliver = {}, menuAdd = {}, grow = {} }
  local left = {}
  for sp, s in pairs(stock or {}) do left[sp] = (s.drones or 0) - reserveD end
  -- menu tokens first (one surplus drone each), sorted for a stable order
  local eligible = {}
  for sp, s in pairs(stock or {}) do
    if (s.princesses or 0) >= 1 and (left[sp] or 0) >= 1 then eligible[#eligible + 1] = sp end
  end
  table.sort(eligible)
  for _, sp in ipairs(eligible) do
    if not (menu and menu[sp]) then
      out.menuAdd[#out.menuAdd + 1] = sp
      left[sp] = left[sp] - 1
    end
  end
  local growing = {}
  for i, o in ipairs(state.queue or {}) do
    local have = left[o.species] or 0
    if have >= o.want then
      out.deliver[#out.deliver + 1] = { species = o.species, n = o.want, index = i }
      left[o.species] = have - o.want
    elseif not growing[o.species] then
      growing[o.species] = true
      out.grow[#out.grow + 1] = o.species
    end
  end
  return out
end

-- PURE: orders from the request chest's stacks (one order per token stack)
function M.ordersFrom(tokens, want)
  local q = {}
  for _, t in ipairs(tokens) do
    if t.species and t.role == "drone" then q[#q + 1] = { species = t.species, want = want or M.STACK } end
  end
  return q
end

local function ser() return require("serialization") end

function M.load(io_)
  io_ = io_ or io
  local f = io_.open(M.FILE, "r")
  if not f then return { queue = {}, menu = {} } end
  local s = f:read("*a"); f:close()
  local ok, t = pcall(ser().unserialize, s)
  if ok and type(t) == "table" then
    t.queue, t.menu = t.queue or {}, t.menu or {}
    return t
  end
  return { queue = {}, menu = {} }
end

function M.save(t, io_)
  local ok, text = pcall(ser().serialize, t)
  if not ok then return nil, tostring(text) end
  return require("mc.notices").writeAtomic(M.FILE, text, io_)
end

local function active(cfg) return cfg.menuPos and cfg.requestPos and cfg.outputPos end

-- read the menu chest: the set of species with a token there
local function readMenu(f)
  local w, ctx = f.world, f.ctx
  local stacks = w.chestStacks(ctx, f.config.menuPos)
  if not stacks then return nil end
  local set = {}
  for _, e in ipairs(stacks) do
    local sp = w.beeSpeciesOf(ctx, e.stack)
    if sp then set[sp] = true end
  end
  return set
end

-- user command fulfil_requests: take the tokens, queue the orders, put the
-- tokens back in the menu
local function scanRequests(f, state)
  local w, ctx, out = f.world, f.ctx, f.out
  local stacks, why = w.chestStacks(ctx, f.config.requestPos)
  if not stacks then out.say("Requests: can't read the request chest (%s)", tostring(why)); return end
  local tokens, slots = {}, {}
  for _, e in ipairs(stacks) do
    local sp, role = w.beeSpeciesOf(ctx, e.stack)
    if sp and role == "drone" then
      local cs = w.suckChestSlot(ctx, e.slot)
      if cs then
        tokens[#tokens + 1] = { species = sp, role = role }
        slots[#slots + 1] = cs
      end
    end
  end
  local orders = M.ordersFrom(tokens, M.STACK)
  for _, o in ipairs(orders) do state.queue[#state.queue + 1] = o end
  if #slots > 0 then
    local _, rest = w.dropCargoAt(ctx, f.config.menuPos, slots)
    if #rest > 0 then out.dbg("[requests] %d token(s) didn't fit back in the menu (kept in cargo)", #rest) end
  end
  state.menuCheck = 0 -- re-read the menu next
  local names = {}
  for _, o in ipairs(orders) do names[#names + 1] = o.species end
  if #orders == 0 then out.say("Requests: the request chest has no drone tokens")
  else out.say("Requests: ordered %d stack(s): %s", #orders, table.concat(names, ", ")) end
end

function M.roundEnd(f, round)
  local cfg = f.config
  if not active(cfg) then return end
  local Cmds = require("mc.user_cmds")
  local Notices = require("mc.notices")
  local w, ctx, out = f.world, f.ctx, f.out
  local state = M.load()
  for _, c in ipairs(Cmds.takeFor(f.cmds, "requests")) do
    if c == "fulfil_requests" then scanRequests(f, state) end
  end

  local stock = w.traitmaxStock(ctx)
  local reserveD = w.reserveDrones(ctx)
  -- the menu chest is read on change or every MENU_CHECK_EVERY rounds
  state.menuCheck = (state.menuCheck or 0) - 1
  if state.menuCheck <= 0 then
    local m = readMenu(f)
    if m then state.menu = m end
    state.menuCheck = M.MENU_CHECK_EVERY
  end
  local p = M.plan(state, stock, reserveD, state.menu)

  -- deliveries (largest first is not needed: orders are served in order)
  local served = {}
  for _, d in ipairs(p.deliver) do
    local slots, got = w.withdrawTraitmaxDrones(ctx, d.species, d.n, reserveD)
    if got > 0 then
      local moved, rest = w.dropCargoAt(ctx, cfg.outputPos, slots)
      if #rest > 0 then
        Notices.add(f.notices, { key = "output_full", kind = "output_full", reopen = true,
          text = "The output chest is full", todo = "Empty the output chest" }, os.time())
      end
      if moved >= d.n then
        served[d.index] = true
        Notices.add(f.notices, { key = "request:" .. d.species .. ":" .. tostring(os.time()),
          kind = "request_done", text = string.format("%d traitmaxed %s drones are ready", moved, d.species),
          todo = "Collect them from the output chest" }, os.time())
        out.say("Requests: delivered %d %s drones", moved, d.species)
      elseif moved > 0 then
        d.n = d.n - moved
        state.queue[d.index].want = d.n
        out.dbg("[requests] %s: %d delivered, %d still owed", d.species, moved, d.n)
      end
    end
  end
  if next(served) then
    local q = {}
    for i, o in ipairs(state.queue) do if not served[i] then q[#q + 1] = o end end
    state.queue = q
  end

  -- menu upkeep: one surplus traitmaxed drone per finished bank
  for _, sp in ipairs(p.menuAdd) do
    local slots, got = w.withdrawTraitmaxDrones(ctx, sp, 1, reserveD)
    if got > 0 then
      local moved = w.dropCargoAt(ctx, cfg.menuPos, slots)
      if moved > 0 then state.menu[sp] = true; out.dbg("[requests] menu: added a %s token", sp) end
    end
  end

  -- what core/nodes/req.lua grows next round (still-short orders)
  local again = M.plan(state, w.traitmaxStock(ctx), reserveD, state.menu)
  ctx.state.requestGrow = again.grow
  if #again.grow > 0 then out.dbg("[requests] growing: %s", table.concat(again.grow, ", ")) end
  M.save(state)
end

-- (no startup hook: storage isn't scanned yet then; roundEnd sets
-- ctx.state.requestGrow for the next round)

return M
