--[[
  storage_cache_test.lua -- off-hardware checks for mc/world/storage_cache.lua
  against a fake pen: two chests that merge stacks only when their HIDDEN
  nbt matches (like Minecraft), a robot cargo, and hooks to change a chest
  behind the cache's back (like a player editing it by hand).

  Run: lua mc/world/storage_cache_test.lua
--]]
package.path = "./?.lua;" .. package.path
local SC = require("mc.world.storage_cache")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ------------------------------------------------------------- fake pen
local function bee(sp, role, n, hidden, sp2)
  return {
    name = role == "princess" and "Forestry:beePrincessGE" or "Forestry:beeDroneGE",
    label = sp .. (role == "princess" and " Princess" or " Drone"), size = n or 1, maxSize = 64,
    hidden = hidden or "h0", -- stands in for NBT OC can't see (allele order, Health...)
    individual = { isAnalyzed = true, active = { species = { uid = sp } },
                   inactive = { species = { uid = sp2 or sp } } },
  }
end
local function copy(st)
  if not st then return nil end
  local c = {}
  for k, v in pairs(st) do c[k] = v end
  return c
end

local function newPen(sizes)
  local pen = { chests = {}, at = nil, cargo = {}, sel = 1, gotos = 0 }
  local positions = {}
  for i, n in ipairs(sizes) do
    pen.chests[i] = { size = n, slots = {} }
    positions[i] = { x = 0, z = i + 2 }
  end
  local function chest() return pen.at and pen.chests[pen.at] end
  pen.io = {
    gotoXZ = function(x, z)
      pen.gotos = pen.gotos + 1
      for i, p in ipairs(positions) do if p.x == x and p.z == z then pen.at = i end end
      return true
    end,
    size = function() return chest().size end,
    get = function(s) return copy(chest().slots[s]) end,
    select = function(s) pen.sel = s end,
    cargoGet = function(s) return copy(pen.cargo[s]) end,
    drop = function(s)
      local c, inc = chest(), pen.cargo[pen.sel]
      if not inc then return false, "nothing selected" end
      local have = c.slots[s]
      if not have then c.slots[s] = inc; pen.cargo[pen.sel] = nil; return true end
      if have.name == inc.name and have.hidden == inc.hidden
          and have.individual.active.species.uid == inc.individual.active.species.uid
          and have.individual.inactive.species.uid == inc.individual.inactive.species.uid then
        local room = have.maxSize - have.size
        if room <= 0 then return false, "inventory full/invalid slot" end
        local n = math.min(room, inc.size)
        have.size = have.size + n
        inc.size = inc.size - n
        if inc.size == 0 then pen.cargo[pen.sel] = nil end
        return true
      end
      return false, "inventory full/invalid slot"
    end,
    suck = function(s, n)
      local c = chest()
      local have = c.slots[s]
      if not have then return false end
      local take = math.min(n, have.size)
      local into = pen.cargo[pen.sel]
      if into then into.size = into.size + take else
        into = copy(have); into.size = take; pen.cargo[pen.sel] = into end
      have.size = have.size - take
      if have.size == 0 then c.slots[s] = nil end
      return true
    end,
  }
  pen.positions = positions
  return pen
end

local function classify(st)
  local ind = st.individual
  if not ind then return nil end
  local a, i = ind.active.species.uid, ind.inactive.species.uid
  return { role = st.name:find("Princess") and "princess" or "drone", pure = a == i,
           species = a, alleles = { [a] = true, [i] = true }, size = st.size }
end

local function newCache(pen)
  return SC.new({ stores = pen.positions, io = pen.io, classify = classify })
end

-- ---------------------------------------------------------- 1. one scan
do
  local pen = newPen({ 125, 125 })
  pen.chests[1].slots[1] = bee("Forest", "princess", 1)
  pen.chests[1].slots[2] = bee("Forest", "drone", 64)
  pen.chests[1].slots[5] = bee("Common", "drone", 3, "h0", "Noble")
  pen.chests[2].slots[1] = bee("Meadows", "princess", 2)
  local c = newCache(pen)
  c:scanAll()
  check("scanAll reads every slot exactly once", c.stats.reads == 250, tostring(c.stats.reads))
  local cen = c:census()
  check("census: pure counts from the map",
    cen.summary.Forest.purePrincesses == 1 and cen.summary.Forest.pureDrones == 64
    and cen.summary.Meadows.purePrincesses == 2)
  check("census: hybrid drone counted as W: carrier of both alleles",
    cen.convertibleDrones.Common == 3 and cen.convertibleDrones.Noble == 3
    and cen.slotsByKey["W:Noble"][1].slot == 5)
  local r0 = c.stats.reads
  c:census(); c:census()
  check("census() does no I/O", c.stats.reads == r0)
end

-- ------------------------------------- 2. deposit merges, cheaply
do
  local pen = newPen({ 125, 125 })
  pen.chests[1].slots[2] = bee("Forest", "drone", 10)
  local c = newCache(pen); c:scanAll()
  pen.cargo[7] = bee("Forest", "drone", 5)
  local r0 = c.stats.reads
  local moved = c:deposit(7)
  check("deposit merges into the matching stack", moved == 5 and pen.chests[1].slots[2].size == 15,
    tostring(moved))
  check("...with ONE chest read (was 125 in legacy)", c.stats.reads - r0 == 1, tostring(c.stats.reads - r0))
  check("...and the map stays exact", c.stores[1].slots[2].size == 15)
end

-- -------------- 3. look-alike refused (hidden NBT differs) -> empty slot
do
  local pen = newPen({ 125, 125 })
  pen.chests[1].slots[69] = bee("Common", "drone", 5, "hA", "Noble")
  local c = newCache(pen); c:scanAll()
  pen.cargo[14] = bee("Common", "drone", 3, "hB", "Noble")
  local moved = c:deposit(14)
  check("look-alike merge refused -> falls back to an empty slot (the in-game bug)",
    moved == 3 and pen.chests[1].slots[1] and pen.chests[1].slots[1].size == 3, tostring(moved))
  check("...the refusal is counted", c.stats.refusedMerges == 1)
  -- the same hidden-different genome again: slot 69 must not be retried, and
  -- slot 1 (same hidden as the new bee) is now the right merge target
  pen.cargo[15] = bee("Common", "drone", 2, "hB", "Noble")
  local d0 = c.stats.drops
  moved = c:deposit(15)
  check("second deposit: skips the remembered refusal, merges on the first try",
    moved == 2 and c.stats.drops - d0 == 1 and pen.chests[1].slots[1].size == 5,
    string.format("moved=%s drops=%d", tostring(moved), c.stats.drops - d0))
end

-- ------------------------ 4. full store skipped without flying there
do
  local pen = newPen({ 2, 125 })
  pen.chests[1].slots[1] = bee("Forest", "princess", 1)
  pen.chests[1].slots[2] = bee("Meadows", "princess", 1)
  local c = newCache(pen); c:scanAll()
  pen.cargo[3] = bee("Common", "princess", 1)
  local g0 = pen.gotos
  local moved = c:deposit(3)
  check("store 1 known full -> straight to store 2", moved == 1 and pen.chests[2].slots[1] ~= nil)
  check("...one flight, not two", pen.gotos - g0 == 1, tostring(pen.gotos - g0))
end

-- --------------- 5. chest edited by hand -> detected, re-read, retried
do
  local pen = newPen({ 125 })
  local c = newCache(pen); c:scanAll()
  -- player drops something into slot 1 behind the cache's back
  pen.chests[1].slots[1] = bee("Noble", "princess", 1)
  pen.cargo[4] = bee("Forest", "drone", 8)
  local moved = c:deposit(4)
  check("cache thought slot 1 empty, it wasn't -> mismatch noticed",
    c.stats.mismatches >= 1 and c.stats.rescans == 1, string.format("mm=%d rs=%d", c.stats.mismatches, c.stats.rescans))
  check("...after the re-read the bee still lands, and the map knows the Noble",
    moved == 8 and c:census().summary.Noble.purePrincesses == 1, tostring(moved))
end

-- ----------------------------------------------- 6. withdraw
do
  local pen = newPen({ 125 })
  pen.chests[1].slots[2] = bee("Forest", "drone", 64)
  pen.chests[1].slots[3] = bee("Forest", "princess", 2)
  local c = newCache(pen); c:scanAll()
  local r0 = c.stats.reads
  local moved = c:withdraw(1, 3, 1, 9)
  check("withdraw 1 princess: one read to confirm", moved == 1 and c.stats.reads - r0 == 1
    and pen.cargo[9].size == 1 and c.stores[1].slots[3].size == 1)
  moved = c:withdraw(1, 2, nil, 10)
  check("withdraw whole drone stack -> slot empty in the map", moved == 64 and c.stores[1].slots[2] == false)
  check("census follows withdrawals", (c:census().summary.Forest or {}).pureDrones == nil
    or c:census().summary.Forest.pureDrones == 0)
  -- someone emptied a slot by hand: withdraw notices instead of trusting the map
  pen.chests[1].slots[3] = nil
  moved = c:withdraw(1, 3, 1, 11)
  check("withdraw from a slot emptied by hand -> 0 + re-read", moved == 0 and c.stats.rescans == 1)
end

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
