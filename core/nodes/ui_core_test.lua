--[[
  ui_core_test.lua — ported from legacy/bee_keeper_ui_test.lua's
  renderBuffer/summarizeStack sections (parity check on the pure layout
  math), with summarizeStack's own cases rewritten against this sim's
  stack shape ({species=,pure=,alleles=,analyzed=} instead of legacy's
  {individual={active=...}}) — see ui_core.lua's header note.

  Run: lua core/nodes/ui_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local UI = require("core.nodes.ui_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ============================================================
-- renderBuffer: layout basics
-- ============================================================

do
  local sites = {
    { name = "site1", x = 0, z = 0, mode = "traitmax" },
    { name = "site2", x = 10, z = 0, mode = "species" },
    { name = "site3", x = 10, z = 10, mode = "rainbow" },
  }
  local dronePos = { x = 5, z = 5 }
  local extras = { chargerPos = { x = -2, z = -2 }, storagePos = { x = 12, z = 12 }, trashPos = { x = -5, z = 12 } }
  local status = { step = "Flying to (10,10)", history = { "a", "b", "c" } }

  local rows, placements = UI.renderBuffer(sites, dronePos, extras, status, 0.75, 40, 16)

  check("renderBuffer returns exactly `height` rows", #rows == 16, "rows=" .. #rows)
  for i, row in ipairs(rows) do
    check("row " .. i .. " is exactly `width` chars", #row == 40, "len=" .. #row)
  end

  local joined = table.concat(rows, "\n")
  check("map contains a traitmax symbol", joined:find("T", 1, true) ~= nil)
  check("map contains a species symbol", joined:find("S", 1, true) ~= nil)
  check("map contains a rainbow symbol", joined:find("R", 1, true) ~= nil)
  check("map contains the storage symbol", joined:find("%$") ~= nil)
  check("map contains the trash symbol", joined:find("X", 1, true) ~= nil)
  check("map contains the charger symbol", joined:find("C", 1, true) ~= nil)
  check("map contains the drone symbol", joined:find("@", 1, true) ~= nil)

  check("row 1 is the current step", rows[1]:find("Flying to %(10,10%)") ~= nil, rows[1])
  check("row 2 is a separator between the step and the grid", rows[2]:match("^%-+$") ~= nil, rows[2])

  check("footer shows position", rows[#rows]:find("Pos: %(5,5%)") ~= nil, rows[#rows])
  check("footer shows charge percent", rows[#rows]:find("75%%") ~= nil, rows[#rows])

  local byKey = {}
  local apiaryCount = 0
  for _, p in ipairs(placements) do
    byKey[p.colorKey] = p
    if p.colorKey == "apiary" then apiaryCount = apiaryCount + 1 end
  end
  check("all 3 sites are colored as plain apiaries, not per-mode", apiaryCount == 3, "apiaryCount=" .. apiaryCount)
  check("placements include storage", byKey.storage ~= nil)
  check("placements include trash", byKey.trash ~= nil)
  check("placements include charger", byKey.charger ~= nil)
  check("placements include the drone", byKey.drone ~= nil)

  check("drone, apiary, storage, trash, and charger each have a distinct color",
    UI.COLORS.drone ~= UI.COLORS.apiary and UI.COLORS.apiary ~= UI.COLORS.storage
    and UI.COLORS.storage ~= UI.COLORS.charger and UI.COLORS.charger ~= UI.COLORS.drone
    and UI.COLORS.trash ~= UI.COLORS.drone and UI.COLORS.trash ~= UI.COLORS.apiary
    and UI.COLORS.trash ~= UI.COLORS.storage and UI.COLORS.trash ~= UI.COLORS.charger)

  for _, p in ipairs(placements) do
    local rowText = rows[p.row]
    check("placement for " .. p.colorKey .. " points at its own symbol in the text grid",
      rowText:sub(p.col, p.col) == p.char,
      string.format("row=%d col=%d expected=%s got=%s", p.row, p.col, p.char, rowText:sub(p.col, p.col)))
  end
end

-- ============================================================
-- Test: bank position/symbol (new in this sim -- legacy had no separate bank store)
-- ============================================================

do
  local sites = {}
  local dronePos = { x = 0, z = 0 }
  local extras = { bankPos = { x = 3, z = 3 } }
  local rows, placements = UI.renderBuffer(sites, dronePos, extras, { step = "x" }, nil, 30, 12)
  local joined = table.concat(rows, "\n")
  check("map contains the bank symbol", joined:find("B", 1, true) ~= nil)
  local hasBank = false
  for _, p in ipairs(placements) do if p.colorKey == "bank" then hasBank = true end end
  check("placements include the bank", hasBank)
end

-- ============================================================
-- Test: summarizeStack (this sim's stack shape)
-- ============================================================

do
  check("summarizeStack: nil slot", UI.summarizeStack(nil) == nil)
  check("summarizeStack: unanalyzed bee", UI.summarizeStack({ species = "Forest", analyzed = false }) == "unanalyzed bee")
  check("summarizeStack: analyzed PURE bee shows plain species name",
    UI.summarizeStack({ species = "Forest", pure = true, analyzed = true }) == "Forest")
  check("summarizeStack: analyzed HYBRID bee with no alleles pair falls back to a carrier marker",
    UI.summarizeStack({ species = "Forest", pure = false, analyzed = true }) == "Forest*")
  check("summarizeStack: analyzed HYBRID bee shows the REAL allele breakdown, not just a '*' marker",
    UI.summarizeStack({ species = "Forest", alleles = { "Forest", "Meadows" }, pure = false, analyzed = true }) == "Forest/Meadows")
  check("summarizeStack: hybrid with only alleles (no species field) shows the full breakdown too",
    UI.summarizeStack({ alleles = { "Forest", "Meadows" }, pure = false, analyzed = true }) == "Forest/Meadows")
  check("summarizeStack: non-bee item shows its name", UI.summarizeStack({ name = "forestry:honey_drop" }) == "forestry:honey_drop")
end

-- ============================================================
-- Test: cargo/storage panel appears in the side panel, next to the map
-- ============================================================

do
  local sites = { { name = "site1", x = 0, z = 0, mode = "traitmax" } }
  local dronePos = { x = 0, z = 0 }
  local droneInventory = {
    { slot = 2, stack = { species = "Forest", pure = true, analyzed = true } },
    { slot = 5, stack = { name = "forestry:honey_drop" } },
  }
  local storageInventory = {
    { slot = 1, stack = { species = "Meadows", pure = true, analyzed = true } },
  }

  local rows = UI.renderBuffer(sites, dronePos, {}, { step = "x" }, nil, 60, 18, droneInventory, storageInventory)
  local joined = table.concat(rows, "\n")

  check("panel shows the Cargo header", joined:find("Cargo:", 1, true) ~= nil)
  check("panel shows a cargo slot's species", joined:find("2: Forest", 1, true) ~= nil, joined)
  check("panel shows a non-bee cargo item by name", joined:find("5: forestry:honey_drop", 1, true) ~= nil)
  check("panel shows the Storage header", joined:find("Storage:", 1, true) ~= nil)
  check("panel shows a storage slot's species", joined:find("1: Meadows", 1, true) ~= nil, joined)
end

do
  local rows = UI.renderBuffer({}, { x = 0, z = 0 }, {}, { step = "x" }, nil, 60, 18, {}, nil)
  local joined = table.concat(rows, "\n")
  check("unknown storage reads as 'not visited yet', not empty", joined:find("not visited yet", 1, true) ~= nil, joined)

  local rows2 = UI.renderBuffer({}, { x = 0, z = 0 }, {}, { step = "x" }, nil, 60, 18, {}, {})
  local joined2 = table.concat(rows2, "\n")
  check("a genuinely empty storage reads as '(empty)'", joined2:find("%(empty%)") ~= nil, joined2)
end

-- ============================================================
-- Test: per-apiary progress % in the side panel
-- ============================================================

do
  local sites = {
    { name = "apiary1", x = 0, z = 0, mode = "traitmax", progress = 0.75 },
    { name = "apiary2", x = 5, z = 5, mode = "traitmax", progress = 1.0 },
    { name = "apiary3", x = 9, z = 1, mode = "traitmax" },
  }
  local rows = UI.renderBuffer(sites, { x = 0, z = 0 }, {}, { step = "x" }, nil, 70, 20, {}, {})
  local joined = table.concat(rows, "\n")

  check("panel shows the Apiaries header", joined:find("Apiaries:", 1, true) ~= nil)
  check("panel shows a partial progress percent", joined:find("75%%") ~= nil, joined)
  check("panel shows 100%% for a fully purebred apiary", joined:find("100%%") ~= nil)
  check("panel names each apiary", joined:find("apiary1", 1, true) and joined:find("apiary3", 1, true) ~= nil)
  check("unvisited apiary shows '--' rather than 0%", joined:find("--", 1, true) ~= nil, joined)
  check("unvisited apiary does not falsely report 0%", joined:find("0%%%s+apiary3") == nil)
end

-- ============================================================
-- Test: cargo is capped so storage stays visible
-- ============================================================

do
  local bigCargo = {}
  for i = 1, 15 do
    table.insert(bigCargo, { slot = i, stack = { species = "Forest", pure = true, analyzed = true } })
  end
  local rows = UI.renderBuffer({}, { x = 0, z = 0 }, {}, { step = "x" }, nil, 70, 24, bigCargo, {})
  local joined = table.concat(rows, "\n")

  check("cargo list is truncated", joined:find("%.%.%.%+%d+ more") ~= nil, joined)
  check("storage section survives a full cargo hold", joined:find("Storage:", 1, true) ~= nil)
end

-- ============================================================
-- Test: drone always wins symbol placement when co-located with a site
-- ============================================================

do
  local sites = { { name = "site1", x = 3, z = 3, mode = "traitmax" } }
  local dronePos = { x = 3, z = 3 }
  local rows, placements = UI.renderBuffer(sites, dronePos, {}, { step = "x", history = {} }, nil, 20, 10)
  local joined = table.concat(rows, "\n")
  check("drone symbol overrides an overlapping site symbol", joined:find("@", 1, true) ~= nil)
  check("drone is placed last so it also wins the color, not just the character",
    placements[#placements].colorKey == "drone")
end

-- ============================================================
-- Test: the map is ONE CHARACTER PER BLOCK, not stretched to fill the
-- reserved map area.
-- ============================================================

do
  local sites = {
    { name = "site1", x = 0, z = 0, mode = "traitmax" },
    { name = "site2", x = 3, z = 5, mode = "traitmax" },
  }
  local dronePos = { x = 1, z = 1 }
  local rows = UI.renderBuffer(sites, dronePos, {}, { step = "x", history = {} }, nil, 60, 20)

  local dotCount = 0
  for _, row in ipairs(rows) do
    for _ in row:gmatch("%.") do dotCount = dotCount + 1 end
  end
  check("a small real area renders as a small patch of dots, not a screen-filling grid",
    dotCount <= 24, "dotCount=" .. dotCount)

  local mapWidth = 33
  local blankFound = false
  for i = 3, #rows - 2 do
    if rows[i]:sub(mapWidth, mapWidth) == " " then blankFound = true end
  end
  check("space beyond the real area is blank whitespace, not more dots", blankFound)
end

-- ============================================================
-- Test: degenerate layouts don't error
-- ============================================================

do
  local ok, rows = pcall(UI.renderBuffer, {}, { x = 0, z = 0 }, {}, { step = "idle", history = {} }, nil, 30, 12)
  check("renderBuffer handles zero sites without erroring", ok, tostring(rows))
  if ok then
    check("still produces the right row count with no sites", #rows == 12)
  end
end

do
  local sites = { { name = "only", x = 7, z = 7, mode = "traitmax" } }
  local ok, rows = pcall(UI.renderBuffer, sites, { x = 7, z = 7 }, {}, { step = "idle", history = {} }, nil, 30, 12)
  check("renderBuffer handles a single-point bounding box without erroring", ok, tostring(rows))
end

-- ============================================================
-- Test: missing charge percent renders as "?" rather than erroring
-- ============================================================

do
  local rows = UI.renderBuffer({}, { x = 0, z = 0 }, {}, { step = "idle", history = {} }, nil, 30, 12)
  local joined = table.concat(rows, "\n")
  check("nil chargePercent shows as '?' not a crash", joined:find("Charge: %?") ~= nil, joined)
end

-- ============================================================
-- Test: traitSegments -- ported from legacy dumpWorld's traitSegments,
-- adapted to genetics_core.lua's raw genotype shape.
-- ============================================================

do
  local segs = UI.traitSegments(nil, nil)
  check("traitSegments: nil genotype -> unidentified", segs[1].text == "unidentified")
end

do
  -- A fully-good genotype: every quality trait GG, species matches target.
  local g = {
    species = { active = { name = "Forest" }, inactive = { name = "Forest" } },
    fertility = { active = 4, inactive = 4 }, -- meets atLeast-4 target -> GG
    lifespan = { active = 5, inactive = 5 }, -- meets atMost-10 target -> GG
    flowering = { active = 35, inactive = 35 }, -- meets atLeast-35 -> GG
    flowerProvider = { active = "flowersVanilla", inactive = "flowersVanilla" }, -- "any" kind, excluded
    temperatureTolerance = { active = "BOTH_5", inactive = "BOTH_5" },
    humidityTolerance = { active = "BOTH_5", inactive = "BOTH_5" },
    nocturnal = { active = true, inactive = true },
    tolerantFlyer = { active = true, inactive = true },
    caveDwelling = { active = true, inactive = true },
  }
  local segs = UI.traitSegments(g, "Forest")
  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end

  check("traitSegments abbreviates fertility as 'fert'", joined:find("fert=", 1, true) ~= nil, joined)
  check("traitSegments shows GG for a fully-good trait", joined:find("fert=GG", 1, true) ~= nil, joined)
  check("traitSegments EXCLUDES flowerProvider (kind=any, no meaningful good/bad)",
    joined:find("flpr=", 1, true) == nil, joined)
  check("traitSegments shows species=GG when active/inactive both match the target", joined:find("species=GG", 1, true) ~= nil, joined)

  local fertColorGood = false
  for i, s in ipairs(segs) do
    if s.text == "G" and segs[i - 1] and segs[i - 1].text == "fert=" then fertColorGood = (s.color == UI.COLORS.traitGood) end
  end
  check("traitSegments colors a good allele letter traitGood (green)", fertColorGood)
end

do
  -- A mixed genotype: fertility Gb (one good, one bad allele).
  local g = { fertility = { active = 4, inactive = 1 } }
  local segs = UI.traitSegments(g, nil)
  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  check("traitSegments shows Gb for one good + one bad allele", joined:find("fert=Gb", 1, true) ~= nil, joined)
end

do
  -- No targetSpecies given: species shown unscored (plain name, not G/b).
  local g = { species = { active = { name = "Meadows" }, inactive = { name = "Meadows" } } }
  local segs = UI.traitSegments(g, nil)
  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  check("traitSegments with no targetSpecies shows the plain species name, unscored",
    joined:find("species=Meadows", 1, true) ~= nil, joined)
end

-- ============================================================
-- Test: verboseStackSegments -- ported from legacy formatStackSegments.
-- ============================================================

do
  local segs = UI.verboseStackSegments(nil, true, nil)
  check("verboseStackSegments: nil stack -> empty", segs[1].text == "empty")
end

do
  local stack = { name = "forestry:bee_princess", species = "Forest", pure = true, size = 1,
    _genotype = { species = { active = { name = "Forest" }, inactive = { name = "Forest" } } } }
  local segs = UI.verboseStackSegments(stack, true, "Forest")
  check("verboseStackSegments colors a princess item name pink (beePrincess)", segs[1].color == UI.COLORS.beePrincess)

  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  -- A PURE bee's active/inactive species alleles are the same name --
  -- shows the real "Forest/Forest" pair, not just a single "Forest" (see
  -- verboseStackSegments' own header note on why the full pair is shown
  -- for every bee, not just hybrids).
  check("verboseStackSegments includes the species allele pair and size",
    joined:find("x1 %(Forest/Forest%)") ~= nil, joined)
  check("verboseStackSegments with showTraits=true includes the trait braces", joined:find("{") and joined:find("}"))
end

do
  local stack = { name = "forestry:bee_drone", species = "Common", pure = false, size = 1,
    _genotype = { species = { active = { name = "Common" }, inactive = { name = "Forest" } } } }
  local segs = UI.verboseStackSegments(stack, true, nil)
  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  check("verboseStackSegments shows a HYBRID's real active/inactive pair, not just the active species",
    joined:find("x1 %(Common/Forest%)") ~= nil, joined)
end

do
  local stack = { name = "forestry:bee_drone", species = "Forest", pure = true, size = 3,
    _genotype = { species = { active = { name = "Forest" }, inactive = { name = "Forest" } } } }
  local segs = UI.verboseStackSegments(stack, false, nil)
  check("verboseStackSegments colors a drone item name orange (beeDrone)", segs[1].color == UI.COLORS.beeDrone)

  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  check("verboseStackSegments with showTraits=false omits trait braces", not joined:find("{"))
end

do
  local stack = { name = "forestry:honey_drop", size = 64 }
  local segs = UI.verboseStackSegments(stack, true, nil)
  local joined = ""
  for _, s in ipairs(segs) do joined = joined .. s.text end
  check("verboseStackSegments handles a non-bee item (no species/alleles) cleanly", joined == "forestry:honey_drop x64", joined)
end

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
  os.exit(1)
end
