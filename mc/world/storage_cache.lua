--[[
  storage_cache.lua -- one in-memory map of every storage chest slot, so the
  robot stops re-reading whole chests.

  Why: legacy re-reads all 125 slots of a chest for EVERY bee it deposits
  (traced in-game: 125 getStackInSlot per bee, 15,008 slot reads for 120
  apiary loads). In the test pen the robot is the only thing that changes
  these chests, so the contents can be read ONCE per run and then kept
  current from the robot's own moves.

  The map is the single source of truth for storage:
    - census()   derives the per-species counts + the fetch index from it
                 (no I/O), in exactly legacy's census shape;
    - deposit()  picks a target slot from the map, inserts, and confirms
                 with ONE read of that slot;
    - withdraw() takes from a slot the map already knows, confirms with one
                 read.

  Safety net: every confirming read is compared with what the map expected.
  A mismatch means something else changed the chest (you edited it by hand,
  a legacy path deposited behind our back): that chest is re-read in full
  and the operation retried once.

  Stacking can't be predicted exactly: Minecraft merges only items with
  byte-identical NBT (allele ORDER, Health, GEN...), while OC only shows the
  expressed (active) / inactive genome. So a look-alike stack is a MAYBE:
  on refusal the slot is remembered as "won't take this genome" and the
  next candidate is tried, ending with empty slots.

  Dependencies (all injected, see new()):
    io.gotoXZ(x, z) -> bool          fly over a store
    io.size()      -> n              inventory size below the robot
    io.get(slot)   -> stack|nil      read one chest slot (below)
    io.drop(slot)  -> ok, why        insert the SELECTED cargo stack
    io.suck(slot, n) -> ok           take n from a chest slot into SELECTED
    io.select(cargoSlot)
    io.cargoGet(cargoSlot) -> stack|nil
    classify(stack) -> nil | { role="princess"|"drone", pure=bool,
                               species=, alleles={[sp]=true}, size= }
    isBank(storeIndex) -> bool       (optional)
--]]

local M = {}
M.__index = M

local function isEmpty(stack)
  -- Apiarist's Chest returns a nameless size-0 phantom for unfilled slots
  return stack == nil or stack.name == nil
end
M.isEmpty = isEmpty

-- Genome signature from what OC exposes: item name + every active and
-- inactive trait. Two stacks with different signatures can never merge;
-- equal signatures MAY merge (hidden NBT can still differ).
local function valueKey(v)
  if type(v) == "table" then return tostring(v.uid or v.name or "?") end
  return tostring(v)
end
local function traitsKey(t)
  if type(t) ~= "table" then return "" end
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. valueKey(t[k]) end
  return table.concat(parts, ",")
end
function M.signature(stack)
  if isEmpty(stack) then return nil end
  local ind = stack.individual
  if not ind then return stack.name .. "|" .. tostring(stack.damage or 0) end
  return table.concat({ stack.name, tostring(ind.isAnalyzed), traitsKey(ind.active),
    traitsKey(ind.inactive) }, "|")
end

-- MEMORY (2026-12-02, Kenny + Molly "not enough memory" at ~115 bee stacks,
-- ~5 KiB each, the 2 MB running out as the bank grew): every cached stack
-- kept the Forestry driver's whole individual -- 6 nested tables, ~60 fields
-- -- most of them identical across bees (a species table, a pure bee's
-- active == inactive chromosome). INTERN: identical read-only tables are
-- shared (weak pool, so unused ones still go). SLIM: individual fields
-- nothing reads are dropped. Nothing writes into these tables.
local pool = setmetatable({}, { __mode = "v" })
local function deepKey(v)
  local tv = type(v)
  if tv ~= "table" then return tv:sub(1, 1) .. tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local parts = {}
  for i, k in ipairs(keys) do parts[i] = tostring(k) .. "=" .. deepKey(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
function M.intern(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = type(v) == "table" and M.intern(v) or v end
  local key = deepKey(out)
  local hit = pool[key]
  if hit then return hit end
  pool[key] = out
  return out
end
local DROP = { ident = true, generation = true, health = true, maxHealth = true, isAlive = true,
  canSpawn = true, hasEffect = true, isSecret = true }
function M.slimIndividual(ind)
  if type(ind) ~= "table" then return ind end
  local out = {}
  for k, v in pairs(ind) do
    if not DROP[k] then out[k] = (k == "active" or k == "inactive") and M.intern(v) or v end
  end
  return out
end

function M.new(opts)
  assert(opts and opts.stores and opts.io and opts.classify, "storage_cache.new: stores, io, classify")
  local self = setmetatable({
    stores = {},           -- [i] = { x=, z=, size=, slots = { [s] = stack|false }, refused = {[s]={[sig]=true}} }
    io = opts.io,
    classify = opts.classify,
    isBank = opts.isBank or function() return false end,
    stats = { reads = 0, drops = 0, sucks = 0, rescans = 0, mismatches = 0, refusedMerges = 0 },
    log = opts.log or function() end,
  }, M)
  for i, pos in ipairs(opts.stores) do
    self.stores[i] = { x = pos.x, z = pos.z, size = 0, slots = {}, refused = {}, scanned = false }
  end
  return self
end

function M:_read(slot)
  self.stats.reads = self.stats.reads + 1
  local st = self.io.get(slot)
  if isEmpty(st) then return false end
  -- shallow copy: never alias a table the inventory API might mutate
  local c = {}
  for k, v in pairs(st) do c[k] = v end
  if c.individual then c.individual = M.slimIndividual(c.individual) end
  return c
end

-- Read one store completely (the robot must be able to fly there).
function M:scanStore(i)
  local st = self.stores[i]
  if not self.io.gotoXZ(st.x, st.z) then return false end
  st.size = self.io.size() or 0
  st.slots, st.refused = {}, {}
  for s = 1, st.size do st.slots[s] = self:_read(s) end
  st.scanned = true
  return true
end

function M:scanAll()
  local ok = 0
  for i = 1, #self.stores do if self:scanStore(i) then ok = ok + 1 end end
  return ok
end

function M:_rescan(i, why)
  self.stats.rescans = self.stats.rescans + 1
  self.log(string.format("[storage-cache] store %d changed behind the cache (%s): re-reading it", i, why))
  return self:scanStore(i)
end

-- ------------------------------------------------------------------ census
-- Same buckets as legacy newCensus: P:/D: pure princess/drone counts,
-- V:/W: carrier princesses/drones per allele, slotsByKey fetch index
-- ({pos=<store>, slot=, bank=}).
function M:census()
  local c = { summary = {}, convertible = {}, convertibleDrones = {}, slotsByKey = {} }
  local function rec(sp)
    c.summary[sp] = c.summary[sp] or { purePrincesses = 0, pureDrones = 0 }
    return c.summary[sp]
  end
  local function add(key, i, s, bank)
    c.slotsByKey[key] = c.slotsByKey[key] or {}
    table.insert(c.slotsByKey[key], { pos = i, slot = s, bank = bank or nil })
  end
  for i, st in ipairs(self.stores) do
    local bank = self.isBank(i)
    for s = 1, st.size do
      local stack = st.slots[s]
      local bee = stack and self.classify(stack)
      if bee then
        if bee.role == "princess" and bee.pure then
          rec(bee.species).purePrincesses = rec(bee.species).purePrincesses + bee.size
          add("P:" .. bee.species, i, s, bank)
        elseif bee.role == "princess" then
          for a in pairs(bee.alleles) do
            c.convertible[a] = (c.convertible[a] or 0) + bee.size
            add("V:" .. a, i, s, bank)
          end
        elseif bee.role == "drone" and bee.pure then
          rec(bee.species).pureDrones = rec(bee.species).pureDrones + bee.size
          add("D:" .. bee.species, i, s, bank)
        elseif bee.role == "drone" then
          for a in pairs(bee.alleles) do
            c.convertibleDrones[a] = (c.convertibleDrones[a] or 0) + bee.size
            add("W:" .. a, i, s, bank)
          end
        end
      end
    end
  end
  return c
end

function M:freeSlots(i)
  local n, st = 0, self.stores[i]
  for s = 1, st.size do if not st.slots[s] then n = n + 1 end end
  return n
end

-- ----------------------------------------------------------------- deposit
-- Candidate slots in one store for `incoming`, from the map only:
-- look-alike stacks with room (not known to refuse this genome), then
-- empty slots. No I/O.
function M:_candidates(i, incoming)
  local st, sig = self.stores[i], M.signature(incoming)
  local merges, empties = {}, {}
  for s = 1, st.size do
    local have = st.slots[s]
    if not have then
      if not (st.refused[s] and st.refused[s][sig]) then empties[#empties + 1] = s end
    elseif M.signature(have) == sig and (have.size or 1) < (have.maxSize or 64)
        and not (st.refused[s] and st.refused[s][sig]) then
      merges[#merges + 1] = s
    end
  end
  local out = {}
  for _, s in ipairs(merges) do out[#out + 1] = { slot = s, merge = true } end
  for _, s in ipairs(empties) do out[#out + 1] = { slot = s, merge = false } end
  return out
end

-- Try one store. Returns moved-count (>0) or 0. `retried` guards the
-- one-rescan-then-retry safety net.
function M:_depositInto(i, cargoSlot, incoming, retried)
  local st = self.stores[i]
  local cands = self:_candidates(i, incoming)
  if #cands == 0 then return 0 end
  if not self.io.gotoXZ(st.x, st.z) then return 0 end
  local sig = M.signature(incoming)
  self.io.select(cargoSlot)
  for _, c in ipairs(cands) do
    local before = st.slots[c.slot]
    local beforeSize = before and (before.size or 0) or 0
    local ok = self.io.drop(c.slot)
    self.stats.drops = self.stats.drops + 1
    local after = self:_read(c.slot)
    if ok then
      local left = self.io.cargoGet(cargoSlot)
      local leftN = isEmpty(left) and 0 or (left.size or 0)
      local moved = (incoming.size or 1) - leftN
      st.slots[c.slot] = after
      st.refused[c.slot] = nil
      if not after or (after.size or 0) ~= beforeSize + moved then
        -- the slot didn't hold what the map said: someone else touched it
        self.stats.mismatches = self.stats.mismatches + 1
        self:_rescan(i, "slot " .. c.slot .. " after deposit")
      end
      return moved
    end
    -- refused: refresh what we know about this slot
    local changed = (before and not after) or (after and not before)
      or (before and after and (M.signature(before) ~= M.signature(after) or beforeSize ~= after.size))
    st.slots[c.slot] = after
    if changed then
      self.stats.mismatches = self.stats.mismatches + 1
      if retried then return 0 end
      self:_rescan(i, "slot " .. c.slot .. " refused and differed")
      return self:_depositInto(i, cargoSlot, incoming, true)
    end
    -- remember "this slot won't take this genome" (a look-alike merge whose
    -- hidden NBT differs, or a slot the block itself refuses) until the
    -- slot's content changes; then move on to the next candidate
    if c.merge then self.stats.refusedMerges = self.stats.refusedMerges + 1 end
    st.refused[c.slot] = st.refused[c.slot] or {}
    st.refused[c.slot][sig] = true
  end
  return 0
end

-- Deposit the whole stack in `cargoSlot`. `order` = store indices to try,
-- in order (default: all, in configured order). Returns total moved and
-- the store/slot of the last placement, or 0 + reason.
function M:deposit(cargoSlot, order)
  local incoming = self.io.cargoGet(cargoSlot)
  if isEmpty(incoming) then return 0, "cargo_slot_empty" end
  if not order then
    order = {}
    for i = 1, #self.stores do order[#order + 1] = i end
  end
  local total = 0
  for _, i in ipairs(order) do
    local moved = self:_depositInto(i, cargoSlot, incoming)
    if moved > 0 then
      total = total + moved
      incoming = self.io.cargoGet(cargoSlot)
      if isEmpty(incoming) then return total end
    end
  end
  return total, (total > 0) and "partial" or "no_room"
end

-- Drop the stack in cargoSlot into ONE chosen slot of store i (the bank
-- chest's fixed layout). An identical stack there merges; a different one
-- refuses. Returns moved count (0 = refused / unreachable).
function M:placeInto(i, slot, cargoSlot)
  local st = self.stores[i]
  local incoming = self.io.cargoGet(cargoSlot)
  if isEmpty(incoming) then return 0, "cargo_slot_empty" end
  local have = st.slots[slot]
  if have and M.signature(have) ~= M.signature(incoming) then return 0, "slot_holds_other" end
  if not self.io.gotoXZ(st.x, st.z) then return 0, "unreachable" end
  self.io.select(cargoSlot)
  local beforeSize = have and (have.size or 0) or 0
  self.io.drop(slot)
  self.stats.drops = self.stats.drops + 1
  local after = self:_read(slot)
  local left = self.io.cargoGet(cargoSlot)
  local moved = (incoming.size or 1) - (isEmpty(left) and 0 or (left.size or 0))
  st.slots[slot] = after
  st.refused[slot] = nil
  if moved > 0 and (not after or (after.size or 0) ~= beforeSize + moved) then
    self.stats.mismatches = self.stats.mismatches + 1
    self:_rescan(i, "slot " .. slot .. " after place")
  end
  if moved <= 0 then self.stats.refusedMerges = self.stats.refusedMerges + 1 end
  return moved
end

-- ---------------------------------------------------------------- withdraw
-- Take `n` (or the whole stack if nil) from store i slot s into cargoSlot.
function M:withdraw(i, s, n, cargoSlot)
  local st = self.stores[i]
  local before = st.slots[s]
  if not before then return 0, "cache_says_empty" end
  if not self.io.gotoXZ(st.x, st.z) then return 0, "unreachable" end
  self.io.select(cargoSlot)
  local beforeSize = before.size or 1
  local want = n or beforeSize
  local ok = self.io.suck(s, want)
  self.stats.sucks = self.stats.sucks + 1
  local after = self:_read(s)
  local moved = beforeSize - (after and after.size or 0)
  if after and M.signature(after) ~= M.signature(before) then moved = 0 end
  st.slots[s] = after
  st.refused[s] = nil
  if not ok or moved <= 0 then
    self.stats.mismatches = self.stats.mismatches + 1
    self:_rescan(i, "slot " .. s .. " on withdraw")
    return 0, "withdraw_failed"
  end
  return moved, before
end

return M
