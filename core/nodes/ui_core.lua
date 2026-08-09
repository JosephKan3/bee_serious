--[[
  ui_core.lua — the live grid dashboard's pure layout engine, ported from
  legacy/bee_keeper_ui.lua's M.renderBuffer/M.summarizeStack (already a
  pure, no-term/gpu function — see that file's own header on why it was
  built that way: testable without a real screen).

  ADAPTED, not verbatim: legacy's summarizeStack reads the legacy stack
  shape (`stack.individual.active.species`, a nested Forestry-genome
  table). This sim's world backends use a simpler shape throughout
  (`{name=, species=, pure=, alleles=, analyzed=}` — see
  sim/world/fake_world.lua and core/world/interface.md's stack
  convention), so summarizeStack is rewritten against THAT shape instead.
  Every other function (project/boundingBox/renderBuffer's layout math)
  is unchanged — pure grid geometry, no stack-shape dependency at all.

  M.renderBuffer is a PURE function: world state in, array-of-strings +
  placements out — no I/O. sim/ui_draw.lua is the thin terminal-writing
  wrapper (this module's equivalent of legacy M.draw), separated the same
  way legacy split them, so the actual layout/scaling/symbol logic stays
  testable without a real terminal.
--]]

local TraitConfig = require("core.nodes.trait_config")

local M = {}

M.SYMBOLS = {
  traitmax = "T",
  species = "S",
  rainbow = "R", -- this codebase's mode name for legacy's "mutation"
  mutation = "M", -- kept for any caller still using the legacy mode name
  storage = "$",
  bank = "B", -- this sim has a separate bank store legacy didn't
  trash = "X",
  charger = "C",
  drone = "@",
}

-- Packed 24-bit RGB, same format a real component.gpu.setForeground (or
-- an ANSI 24-bit escape, see sim/ui_draw.lua) expects.
M.COLORS = {
  apiary = 0xE0C000, -- yellow, ALL apiaries regardless of mode
  storage = 0x00CFCF, -- cyan
  bank = 0xFFA500, -- orange (distinct from working storage's cyan)
  trash = 0xFF00FF, -- magenta
  charger = 0x00E000, -- light green
  drone = 0xE03030, -- red
  default = 0x707070, -- dim grey for the map's empty "." cells
  text = 0xE0E0E0, -- header/footer/panel text
  -- Ported from legacy bee_keeper_sim.lua's dumpWorld color constants
  -- (COLOR_PRINCESS/COLOR_DRONE/COLOR_GOOD/COLOR_BAD) -- used by
  -- M.traitSegments/M.verboseStackSegments below, the full genotype
  -- diagnostics view (this codebase's equivalent of legacy's "verbose"
  -- dump, see sim/run.lua's diagnostics section).
  beePrincess = 0xFF69B4, -- pink
  beeDrone = 0xFFA030, -- orange (deliberately distinct from `bank`'s orange)
  traitGood = 0x00E000, -- green
  traitBad = 0xE00000, -- red
}

-- Short display abbreviation for each tracked quality trait -- ported
-- from legacy bee_keeper_sim.lua's TRAIT_ABBR table, so a genotype
-- summary line stays compact (fert=GG,life=Gb,... instead of the full
-- trait names).
M.TRAIT_ABBR = {
  fertility = "fert",
  lifespan = "life",
  flowering = "flwg",
  flowerProvider = "flpr",
  temperatureTolerance = "temp",
  humidityTolerance = "humid",
  nocturnal = "noct",
  tolerantFlyer = "tfly",
  caveDwelling = "cave",
}

-- Reserves this many rows for the action header (+ separator) at the top
-- and the position/charge footer (+ separator) at the bottom.
M.STATUS_ROWS = 4

-- How much of the width the map gets; the rest is the side panel.
M.MAP_WIDTH_FRACTION = 0.55

-- Cap on cargo lines in the side panel, so a full hold can't push the
-- storage section off the bottom of the screen.
M.MAX_CARGO_LINES = 6

local function padRight(s, width)
  if #s >= width then return s:sub(1, width) end
  return s .. string.rep(" ", width - #s)
end

-- Computes the (minX,minZ)-(maxX,maxZ) bounding box across every point of
-- interest, so the drone is always visible even if it's currently outside
-- the sites' own bounding box (e.g. flying home to charge).
local function boundingBox(points)
  local minX, maxX, minZ, maxZ = nil, nil, nil, nil
  for _, p in ipairs(points) do
    if minX == nil or p.x < minX then minX = p.x end
    if maxX == nil or p.x > maxX then maxX = p.x end
    if minZ == nil or p.z < minZ then minZ = p.z end
    if maxZ == nil or p.z > maxZ then maxZ = p.z end
  end
  return minX or 0, maxX or 0, minZ or 0, maxZ or 0
end

-- Maps a world (x,z) to a (col,row) within a mapWidth x mapHeight grid, ONE
-- CHARACTER PER BLOCK -- not stretched/scaled to fill the available area.
-- Clipped (not scaled) if the real area is larger than the available
-- space, so a huge area still degrades gracefully instead of erroring.
local function project(x, z, minX, minZ, mapWidth, mapHeight)
  local col = math.max(1, math.min(mapWidth, x - minX + 1))
  local row = math.max(1, math.min(mapHeight, z - minZ + 1))
  return col, row
end

-- One-line summary of an inventory stack for the cargo/storage panel:
-- plain species name for a PURE analyzed bee, or the full "A/B" allele
-- breakdown for a HYBRID/carrier (matching this sim's
-- {species=,pure=,alleles=} shape -- alleles=nil for a pure stack, since
-- there's only ever one real species to show; alleles={active,inactive}
-- for a hybrid, see fake_world.lua's rawGenotypeToStack), a generic
-- marker for an unanalyzed one, or the item's own name (honey, etc.)
-- otherwise.
function M.summarizeStack(stack)
  if not stack then return nil end
  -- A bee-shaped stack in this sim always has a `species` or `alleles`
  -- field (see sim/world/fake_world.lua's stacks) -- anything else (honey
  -- drops, etc.) falls through to the plain item-name case below.
  if stack.species ~= nil or stack.alleles ~= nil then
    if stack.analyzed == false then return "unanalyzed bee" end
    if stack.pure == false then
      -- Show the REAL allele breakdown (e.g. "Meadows/Forest"), not just
      -- the active species with a generic "*" marker -- a hybrid's whole
      -- point is carrying two different species/traits at once, and the
      -- panel should say which two, not just flag "hybrid, details
      -- unknown". Falls back to a "*" marker only if this hybrid somehow
      -- has no alleles pair recorded (shouldn't happen for anything this
      -- codebase itself produces, but stays defensive for a hand-seeded
      -- stack in a test/harness).
      if stack.alleles and stack.alleles[1] and stack.alleles[2] then
        return stack.alleles[1] .. "/" .. stack.alleles[2]
      end
      local species = stack.species or (stack.alleles and stack.alleles[1])
      return species and (species .. "*") or "bee*"
    end
    local species = stack.species
    if not species and stack.alleles then species = stack.alleles[1] end
    return species or "bee"
  end
  return stack.name or "item"
end

-- GG/Gb/bb per active/meaningful trait (excludes "any"-kind traits like
-- effect/territory/speed, which don't have a meaningful good/bad state
-- to show — see trait_config.lua's targets), each allele letter
-- individually colored green (good, "G") or red (bad, "b"). Returns an
-- array of { text=, color= } segments (a "line", not a plain string) so
-- a caller can paint each piece separately. Ported from legacy
-- bee_keeper_sim.lua's traitSegments -- same abbreviations/colors/
-- GG-Gb-bb classification, adapted to this codebase's genetics_core.lua
-- raw genotype shape ({[trait]={active=rawValue,inactive=rawValue}})
-- instead of legacy's already-normalized good/bad genotype (this
-- function does that normalization itself, via TraitConfig.isGoodValue,
-- so a caller only ever needs to pass the RAW genotype genetics_core.lua
-- already produces).
--
-- rawGenotype: { species={active=,inactive=}, [trait]={active=,inactive=} }
-- (nil-safe: an un-analyzed/unknown bee returns "unidentified").
-- targetSpecies: optional -- if given, also appends a "species=Gb"-style
-- segment scored against that target; otherwise appends the bee's plain
-- species name unscored (matches legacy's own "no target to score
-- against" fallback -- see that module's header note on why scoring
-- "bad" by default would be misleading with no real target).
function M.traitSegments(rawGenotype, targetSpecies)
  if not rawGenotype then
    return { { text = "unidentified", color = M.COLORS.default } }
  end

  local segments = {}
  local activeTraits = TraitConfig.activeTraits()
  for i, trait in ipairs(activeTraits) do
    if i > 1 then table.insert(segments, { text = ",", color = M.COLORS.default }) end
    table.insert(segments, { text = (M.TRAIT_ABBR[trait] or trait) .. "=", color = M.COLORS.default })
    local alleles = rawGenotype[trait]
    local activeGood = alleles and TraitConfig.isGoodValue(trait, alleles.active)
    local inactiveGood = alleles and TraitConfig.isGoodValue(trait, alleles.inactive)
    for _, isGood in ipairs({ activeGood, inactiveGood }) do
      table.insert(segments, { text = isGood and "G" or "b", color = isGood and M.COLORS.traitGood or M.COLORS.traitBad })
    end
  end

  table.insert(segments, { text = ",", color = M.COLORS.default })
  table.insert(segments, { text = "species=", color = M.COLORS.default })
  local speciesAlleles = rawGenotype.species
  local activeName = speciesAlleles and speciesAlleles.active and
    (type(speciesAlleles.active) == "table" and speciesAlleles.active.name or speciesAlleles.active)
  local inactiveName = speciesAlleles and speciesAlleles.inactive and
    (type(speciesAlleles.inactive) == "table" and speciesAlleles.inactive.name or speciesAlleles.inactive)
  if targetSpecies then
    for _, name in ipairs({ activeName, inactiveName }) do
      local isGood = name == targetSpecies
      table.insert(segments, { text = isGood and "G" or "b", color = isGood and M.COLORS.traitGood or M.COLORS.traitBad })
    end
  else
    table.insert(segments, { text = activeName or "?", color = M.COLORS.default })
  end

  return segments
end

-- Full verbose per-slot line for the diagnostics dump (sim/run.lua's
-- verbose mode) — this codebase's equivalent of legacy bee_keeper_sim.lua's
-- formatStackSegments. Item name colored pink for a princess, orange for
-- a drone; appends the full trait-state summary via M.traitSegments when
-- `showTraits` is true (cargo/storage always; an apiary's own princess/
-- drone slots specifically, but not its raw output slots — matches
-- legacy's own convention).
-- Real active/inactive species-name PAIR for a stack, e.g. "Meadows/Meadows"
-- for a pure bee or "Meadows/Forest" for a hybrid -- not just the single
-- active species name a plain summary shows. Prefers the REAL raw
-- genotype (stack._genotype.species.active/.inactive -- genetics_core's
-- shape, always present on both alleles even for a pure bee, since a
-- pure bee's active and inactive alleles are simply the same species)
-- when available, since that's the actual source of truth; falls back to
-- stack.species/stack.alleles (the simpler summary shape used before a
-- bee has a real genotype attached, or for a hand-seeded stack in a
-- test/harness) only if _genotype is missing.
local function speciesAllelePair(stack)
  local g = stack._genotype
  local speciesAlleles = g and g.species
  if speciesAlleles and speciesAlleles.active and speciesAlleles.inactive then
    local activeName = type(speciesAlleles.active) == "table" and speciesAlleles.active.name or speciesAlleles.active
    local inactiveName = type(speciesAlleles.inactive) == "table" and speciesAlleles.inactive.name or speciesAlleles.inactive
    if activeName and inactiveName then return activeName, inactiveName end
  end
  if stack.alleles and stack.alleles[1] and stack.alleles[2] then
    return stack.alleles[1], stack.alleles[2]
  end
  local plain = stack.species or (stack.alleles and stack.alleles[1])
  return plain, plain
end

function M.verboseStackSegments(stack, showTraits, targetSpecies)
  if not stack then return { { text = "empty", color = M.COLORS.default } } end

  local isPrincess = stack.name and stack.name:find("princess") ~= nil
  local isDrone = stack.name and stack.name:find("drone") ~= nil
  local nameColor = M.COLORS.default
  if isPrincess then nameColor = M.COLORS.beePrincess
  elseif isDrone then nameColor = M.COLORS.beeDrone end

  local segments = { { text = stack.name or "?", color = nameColor } }

  if stack.species ~= nil or stack.alleles ~= nil then
    -- Shows the REAL active/inactive PAIR (e.g. "Meadows/Meadows" pure,
    -- "Meadows/Forest" hybrid), not just the single active species name
    -- -- a bee's genome always carries two alleles for species, same as
    -- every other trait; showing only one hid which species a hybrid was
    -- actually carrying as its recessive/inactive allele.
    local activeName, inactiveName = speciesAllelePair(stack)
    local pairText = (activeName and inactiveName) and (activeName .. "/" .. inactiveName)
      or activeName or inactiveName or "?"
    table.insert(segments, {
      text = string.format(" x%s (%s)", tostring(stack.size or 1), pairText),
      color = M.COLORS.default,
    })
    if showTraits then
      table.insert(segments, { text = " {", color = M.COLORS.default })
      local traitSegs = M.traitSegments(stack._genotype, targetSpecies)
      for _, seg in ipairs(traitSegs) do table.insert(segments, seg) end
      table.insert(segments, { text = "}", color = M.COLORS.default })
    end
  else
    table.insert(segments, { text = string.format(" x%s", tostring(stack.size or 1)), color = M.COLORS.default })
  end

  return segments
end

-- Builds the full dashboard as an array of `height` strings, each exactly
-- `width` characters, PLUS a sparse list of colored cells to paint over
-- that base text. Pure -- no I/O -- so both are fully testable without a
-- real terminal.
--
-- sites: array of { name, x, z, mode }
-- dronePos: { x, z }
-- extras: optional { chargerPos={x,z}, storagePos={x,z}, bankPos={x,z},
--   trashPos={x,z} }
-- statusInfo: { step = string, history = {string, ...} }
-- chargePercent: 0..1 or nil
-- droneInventory: optional array of { slot = N, stack = rawStack } for
--   occupied cargo slots
-- storageInventory: optional, same shape, for the working store -- nil
--   means "not visited yet" (there's no way to know an inventory's
--   contents without physically being there)
--
-- Returns rows, placements, mapWidth. placements is an array of
-- { row, col, char, colorKey } -- row/col are 1-indexed positions within
-- `rows` (row already accounts for the header offset), colorKey indexes
-- M.COLORS.
function M.renderBuffer(sites, dronePos, extras, statusInfo, chargePercent, width, height, droneInventory, storageInventory)
  extras = extras or {}
  width = width or 50
  height = height or 16
  local contentHeight = math.max(1, height - M.STATUS_ROWS)
  local mapWidth = math.max(10, math.floor(width * M.MAP_WIDTH_FRACTION))
  local panelWidth = width - mapWidth - 1 -- 1-col gap between map and panel
  local rowOffset = 2 -- STEP + separator rows come before the map/panel row

  local points = { { x = dronePos.x, z = dronePos.z } }
  for _, s in ipairs(sites) do table.insert(points, { x = s.x, z = s.z }) end
  if extras.chargerPos then table.insert(points, extras.chargerPos) end
  if extras.storagePos then table.insert(points, extras.storagePos) end
  if extras.bankPos then table.insert(points, extras.bankPos) end
  if extras.trashPos then table.insert(points, extras.trashPos) end

  local minX, maxX, minZ, maxZ = boundingBox(points)

  local spanX = math.max(1, math.min(mapWidth, maxX - minX + 1))
  local spanZ = math.max(1, math.min(contentHeight, maxZ - minZ + 1))

  local grid = {}
  for r = 1, contentHeight do
    grid[r] = {}
    for c = 1, mapWidth do
      grid[r][c] = (r <= spanZ and c <= spanX) and "." or " "
    end
  end

  local placements = {}
  local function place(x, z, symbol, colorKey)
    local col, row = project(x, z, minX, minZ, spanX, spanZ)
    grid[row][col] = symbol
    table.insert(placements, { row = row + rowOffset, col = col, char = symbol, colorKey = colorKey })
  end

  if extras.storagePos then place(extras.storagePos.x, extras.storagePos.z, M.SYMBOLS.storage, "storage") end
  if extras.bankPos then place(extras.bankPos.x, extras.bankPos.z, M.SYMBOLS.bank, "bank") end
  if extras.trashPos then place(extras.trashPos.x, extras.trashPos.z, M.SYMBOLS.trash, "trash") end
  if extras.chargerPos then place(extras.chargerPos.x, extras.chargerPos.z, M.SYMBOLS.charger, "charger") end
  for _, s in ipairs(sites) do
    place(s.x, s.z, M.SYMBOLS[s.mode] or "?", "apiary")
  end
  place(dronePos.x, dronePos.z, M.SYMBOLS.drone, "drone")

  -- Side panel: per-apiary progress, then cargo, then storage.
  local panelLines = {}
  local function panelLine(text) table.insert(panelLines, padRight(text, panelWidth)) end

  panelLine("Apiaries:")
  for _, s in ipairs(sites) do
    local pct = s.progress and string.format("%3.0f%%", s.progress * 100) or "  --"
    panelLine(string.format(" %s %4s %-6s %s",
      M.SYMBOLS[s.mode] or "?", pct, s.name or "?", s.modeLabel or s.mode or "?"))
  end
  if #sites == 0 then panelLine(" (none)") end

  panelLine("")
  panelLine("Cargo:")
  local cargoShown = 0
  for _, entry in ipairs(droneInventory or {}) do
    if cargoShown >= M.MAX_CARGO_LINES then
      panelLine(string.format(" ...+%d more", #droneInventory - cargoShown))
      break
    end
    panelLine(string.format(" %2d: %s", entry.slot, M.summarizeStack(entry.stack) or "?"))
    cargoShown = cargoShown + 1
  end
  if not droneInventory or #droneInventory == 0 then
    panelLine(" (empty)")
  end

  panelLine("")
  panelLine("Storage:")
  if storageInventory == nil then
    panelLine(" (not visited yet)")
  elseif #storageInventory == 0 then
    panelLine(" (empty)")
  else
    for _, entry in ipairs(storageInventory) do
      panelLine(string.format(" %2d: %s", entry.slot, M.summarizeStack(entry.stack) or "?"))
    end
  end

  local rows = {}

  table.insert(rows, padRight("STEP: " .. (statusInfo and statusInfo.step or "idle"), width))
  table.insert(rows, padRight(string.rep("-", width), width))

  for r = 1, contentHeight do
    local mapText = table.concat(grid[r])
    local panelText = panelLines[r] or string.rep(" ", panelWidth)
    table.insert(rows, mapText .. " " .. panelText)
  end

  table.insert(rows, padRight(string.rep("-", width), width))
  local chargeText = chargePercent and string.format("%.0f%%", chargePercent * 100) or "?"
  table.insert(rows, padRight(string.format("Pos: (%d,%d)  Charge: %s", dronePos.x, dronePos.z, chargeText), width))

  return rows, placements, mapWidth
end

return M
