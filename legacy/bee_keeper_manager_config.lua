--[[
  Config for bee_keeper_manager.lua / bee_keeper_manager_run.lua. Plain Lua
  table (not a serialized data file), so it can have comments and be
  hand-edited directly.

  Site POSITIONS come from bee_keeper_setup.lua's area scan (persisted to
  bee_keeper_sites.dat) -- you don't list them here. What you DO configure
  here is what each discovered site should be doing (siteOverrides, keyed
  by the "siteN" name the scan assigned) -- anything left unassigned
  defaults to "traitmax".
--]]

return {
  -- Slot holding honey/honeydew stock for beekeeper.analyze(). Absolute
  -- last resort only -- M.analyzeWorkingSlots searches cargo for honey
  -- by item name first, and if cargo genuinely has none, automatically
  -- flies to honeyStoragePos (or storagePos, below) and fetches more.
  honeySlot = 1,

  -- Honeydew is kept SEPARATE from bee storage, in its own drawer. This is the
  -- {x,z} above that drawer (accessed side=down). M.restockHoney flies here and
  -- pulls honeydew into honeySlot when cargo runs dry; the drawer is NEVER used
  -- for bees (that's storagePositions) and bees are never dropped into it.
  -- Probed drawer: getInventoryName = "tile.fullDrawers1", item "Forestry:honeydew"
  -- (label "Honeydew"). restockHoney scans every slot and matches by name, so the
  -- drawer's slot layout doesn't matter. Leave nil to just reuse general storage.
  honeyStoragePos = nil,

  -- Slots used as the live candidate-bee pool (the agent's own cargo).
  -- Leave nil -- M.resolveWorkingSlots auto-derives this as "every slot
  -- from 1 to the robot's real inventory size except honeySlot" via
  -- getInventorySize(), so it actually uses every slot an Inventory
  -- Upgrade gives you instead of a fixed guess. Only set this list
  -- explicitly if you need to reserve additional slots (equipment, etc.)
  -- beyond just honeySlot.
  workingSlots = nil,

  -- Cargo-resident working set (genebank/mutation/traitmax/rainbow sites). The
  -- robot no longer banks everything and refetches one pair every cycle; it keeps
  -- a working set in cargo, breeds straight from it, and only visits storage when
  -- a parent is missing or cargo is too full to extract. Tunables (all optional):
  --   fetchDroneStack     -- how many drones to pull per fetch (default 64, a full
  --                          stack) so probabilistic mutation retries run from
  --                          cargo without another storage trip.
  --   extractReserve      -- keep at least this many free cargo slots for
  --                          extracting offspring; drop below it and the robot
  --                          offloads surplus to storage (default 3).
  --   workingDroneStacks  -- how many drone stacks to keep resident when offloading
  --                          under pressure (the largest are kept -- i.e. the
  --                          freshly-fetched donor stack survives) (default 4).
  -- Resident princesses are auto-sized to min(#apiaries, floor(usableCargo/2)).
  fetchDroneStack = nil,
  extractReserve = nil,
  workingDroneStacks = nil,

  -- Where an apiary's offspring/product output (combs, drones, the
  -- replacement princess) lives. Leave nil -- M.harvestSite auto-derives
  -- this as "every slot from 3 to the apiary's real reported size" via
  -- getInventorySize(), which is what actually matches real hardware
  -- (confirmed via probeInventoryBelow(): the old hardcoded 7-15 guess,
  -- inherited from beeManager.lua's Transposer-based version, was wrong
  -- -- product was actually sitting in slots 3-6). Only set this if you
  -- need to override the auto-derived range for some reason.
  productSlots = nil,

  -- Forwarded to bee_breeding.lua's planGeneration -- how many independent
  -- drone-sources of a good allele to keep on hand per trait (default 2 if
  -- omitted). See bee_breeding.lua's shouldBank docs.
  minCopies = 2,

  -- Optional: what to do with a drone the algorithm doesn't want to keep.
  -- If left nil, discarded drones are automatically flown to trashPos (if
  -- set) or storagePos otherwise, and dropped there (see M.dumpToTrash /
  -- M.dumpToStorage) -- trash is preferred when both are known, since a
  -- breeding program generates a steady stream of unwanted drones that
  -- would otherwise slowly fill up a finite storage chest. Set this to a
  -- function(bee) to route them elsewhere instead (sampler/furnace).
  onDiscard = nil,

  -- Fallback slot count for a storage inventory when getInventorySize() can't
  -- report it (it almost always can, and is preferred -- this is just a floor).
  -- Storage is TYPE-AGNOSTIC: any inventory block works -- plain chests, barrels,
  -- Storage Drawers, Forestry Apiarist's Chests (125 slots) -- the code addresses
  -- them by position and asks each for its real size.
  storageSlotCount = 27,

  -- Trash cans (e.g. Extra Utilities' Trash Can) typically expose a
  -- single always-empty inventory slot -- anything dropped in is voided
  -- immediately.
  trashSlotCount = 1,

  -- Autoscan block classification (bee_keeper_setup.lua). Apiaries and trash are
  -- matched by geolyzer.analyze(sides.down).name; storage is autodetected as ANY
  -- inventory the robot can address (getInventorySize > 0), so you don't have to
  -- enumerate every chest/barrel type. "Forestry:apiculture" confirmed via
  -- probeBlockBelow() -- note the capital F and "apiculture" not "apiary". If you
  -- also use an Alveary/Industrial Apiary, probe one and add its name too.
  apiaryBlockNames = {
    "Forestry:apiculture",
  },
  -- Optional extra geolyzer names to FORCE-classify as bee storage even if the
  -- inventory check misses them. Not usually needed (autodetect handles chests,
  -- barrels-used-as-chests, apiarist chests, etc.).
  storageBlockNames = {
    "minecraft:chest",
    "minecraft:trapped_chest",
  },
  -- HONEY storage is kept separate: any block whose registry OR inventory name
  -- contains one of these substrings becomes the honeydew drawer (honeyStoragePos)
  -- instead of bee storage -- so "the barrel is always honey". Matched
  -- case-insensitively against both names (drawer reports "tile.fullDrawers1").
  honeyStoreNames = { "barrel", "drawer" },
  trashBlockNames = {
    "ExtraUtilities:trashcan",
  },
  -- PRODUCT DUMP blocks (setup scan -> productPositions in the sites file):
  -- harvested non-bee items (combs, pollen, royal jelly, ...) are ejected
  -- into them; what doesn't fit goes to the trash. Must NOT be a block used
  -- for bee storage (minecraft:chest is bee storage above).
  productBlockNames = {
    "IronChest:BlockIronChest",
  },

  -- Whether bee_keeper_setup.lua flies the 4 corners (with a light flash)
  -- before scanning, in addition to the printed ASCII preview. Costs a
  -- little travel time up front.
  showBorderPreview = true,

  -- Charger position (dead-reckoned x,z, same origin as Nav.setHome) and
  -- whether to auto-return there when low on charge each cycle.
  needCharge = true,
  chargeThreshold = 0.2, -- 0.3 tried 2026-12-01, back to 0.2 (user: hold off)
  chargerPos = { x = 0, z = 0 },

  -- Genebank: per-species purebred reserves that keep a breeding program from
  -- ever losing a species (see bee_genebank.lua / docs). Opt-in -- set this table
  -- to enable reserve gating in mutation mode; leave nil for the plain flow.
  genebank = {
    minPrincesses = 1,   -- purebred princesses kept per species (never spent)
    minDrones = 16,      -- purebred drones kept per species: the 1/16 bank (user, 11-29)
    recoveryDrones = 2,  -- min drones to safely re-purify after spending a princess

    -- Naturally-spawning "spare" princesses used to breed WORKING princesses of
    -- a species (converted against that species' bank drones), so the bank's own
    -- purebred princess is never spent/converted. Only these are consumed as
    -- fodder. (Provided by the user; expand as needed.)
    breederSpecies = {
      "Unusual", "Forest", "Modest", "Tropical", "Wintry",
      "Marshy", "Sorcerous", "Mystical", "Rocky", "Ocean",
    },

    -- Only PRISTINE princesses/queens may be used as breeders/spares -- ignoble
    -- ones degrade (lower lifetime, can't sustain a line), so they're never used
    -- as fodder. (Detection of pristine vs ignoble is a TODO -- pending the
    -- dominance/genome probe showing how the OC API surfaces it.)
    pristineOnly = true,
  },

  -- DEPRECATED / unused: mutation recipes now come from the committed
  -- bee_mutations.dat dump, loaded into config.mutationGraph at startup by
  -- bee_keeper_manager_run.lua (see M.loadMutationGraph). Left here only so
  -- old configs don't error; nothing reads it anymore.
  mutationFallback = {},

  -- What each discovered site (by the name the scan assigned -- "site1",
  -- "site2", ...) should be doing. Anything not listed here defaults to
  -- traitmax. Run bee_keeper_setup once first to find out what your sites
  -- are actually named, then fill this in.
  siteOverrides = {
    -- ["site1"] = { mode = "species", targetSpecies = "Sticky" },
    -- ["site2"] = { mode = "mutation", targetSpecies = "SomeNewSpecies" },
  },

  -- storagePos/trashPos get filled in by bee_keeper_setup.lua's scan
  -- automatically (see bee_keeper_manager_run.lua) -- leave nil here.
  storagePos = nil,
  trashPos = nil,

  -- The bee STORAGE network: one or more inventory blocks the robot flies
  -- between, filling one before spilling into the next. Spans ANY storage block
  -- -- plain chests, barrels, Storage Drawers, Forestry Apiarist's Chests (125
  -- slots) -- freely mixed; each is an {x,z} accessed side=down, and its real
  -- slot count is queried per block. When EVERY store is full and a bee still
  -- has nowhere to go, the robot STOPS and BEEPS (M.onStorageFull) instead of
  -- dropping bees -- add/empty a store and poke it to resume. Honeydew is NOT
  -- kept here (see honeyStoragePos). Leave nil to fall back to the single
  -- storagePos above.
  --   storagePositions = { { x = -6, z = -6 }, { x = -6, z = -8 }, { x = -6, z = -10 } },
  storagePositions = nil,

  -- The dedicated BANK store(s): a subset of the storage network (same {x,z}
  -- shape, must also appear in storagePositions) reserved for the inviolable
  -- purebred BANK -- the reserve pures the climb must never spend. Deposit tops
  -- these up to the per-species reserve (minPrincesses + minDrones) FIRST; every
  -- surplus pure and every hybrid goes to the WORKING stores instead. The climb
  -- fetches parents only from the working stores; the one job that reads the bank
  -- is `grow` (breed the bank pair to mint surplus drones into the working area,
  -- returning the pristine princess to the bank). Leave nil to keep the older
  -- count-only reserve protection with no physical separation.
  --   bankStoragePositions = { { x = -6, z = -6 } },
  bankStoragePositions = nil,

  -- mc/ backend BANK CHEST (user, 2026-11-29): which storage chest holds the
  -- bank, by its number in the saved storagePositions list (the setup scan's
  -- order; the bank report calls them storage1, storage2, ...). Billy lays it
  -- out ONE ROW PER SPECIES: the bank princess in column 1 and her drones (one
  -- clean stack of identical line drones) beside her. Nothing else is kept
  -- there; new bees always go to the other (working) chests. nil = no bank
  -- chest. bankStoragePositions above wins when set.
  bankStore = 2,
  bankSyncMovesPerRound = 16, -- stack moves per round while sorting the bank chest

  -- mc/ backend TRAITMAX BREED (user, 2026-11-30; tools/traitmax_sim.lua,
  -- results in docs/traitmax_sim_results.md):
  -- RESCUE: a spare princess with no X allele and no X-carrying drone left
  -- gets a PURE X drone; it may dip this many drones into X's 1/16 bank (the
  -- bank cross regrows them next). A fertility-1 X: down to 1 drone.
  rescueFromBank = 2,
  -- LINE TIEBREAK: up to this much added to a drone's score when its
  -- non-target chromosomes match the princess's (the bank then stacks). 0 = off.
  lineTiebreak = 0.4,
  -- "wiki" = the GTNH wiki trait-transfer method for the X traitmax breed
  -- (robot_world._wikiTraitmaxJob, user 2026-12-01); nil = the sim-tuned breed
  traitmaxMethod = nil,

  -- Eject harvested PRODUCTS (every non-bee item: combs, pollen, royal
  -- jelly, ...; they can't go into Apiarist's Chests and fill the robot's
  -- cargo): true = drop them into the product dump (productPositions), and
  -- what doesn't fit / everything without a dump into the trash block at
  -- trashPos, under cargo pressure and at the end of each round.
  -- false = keep them (cargo fills up).
  trashCombs = true,

  -- TIMING diagnostics (mc/world/timing.lua): one [timing] block per round
  -- in the log: wall time, the slowest world steps, the slowest hardware
  -- calls (flight, slot reads, harvests, sleeps) and pure-Lua time.
  timing = true,

  -- DEBUG output on the robot's screen: true = every diagnostic line shows
  -- (as before the MVP UI); false = only what the user needs. The full log
  -- always goes to /home/mc_run.log.
  debug = false,

  -- DISCARD drones that aren't part of a bank (into the trash at trashPos):
  --   discardJunkDrones   true = trash them from cargo each round and purge
  --                       up to purgeStacksPerRound stacks from the chests
  --   keepWorkingDrones   true = keep hybrids carrying a species the climb /
  --                       spread is working on, and perfect drones (they are
  --                       what those loops breed from); false = only pure
  --                       drones and the perfect line survive
  -- Never discarded: princesses, pure drones (banks), the perfect line.
  discardJunkDrones = true,
  keepWorkingDrones = true,
  purgeStacksPerRound = 24,
  -- per species keep the BANK STACK (one identical genome) + the traitmax
  -- line, and pure drones up to pureDroneKeep in all (the bank's 16 + 4 to
  -- spend), plus one carrier per good allele the kept drones lack; surplus
  -- pure drones are discarded (nil = minDrones + 4; minDrones 2026-11-30 ->
  -- 12-01: every spent drone re-triggered a build; false = keep every one)
  pureDroneKeep = 20,

  -- TRAITMAX settings (read by mc/run via mc/traitmax_settings.lua):
  --   prioritizeProduction  make production SPEED a traitmax target
  --   speedTier             "fastest" (>= 1.7) or "blinding" (>= 2.0, GregTech:
  --                         Enderium / Stardust / Trinium, a much longer climb)
  --   speedDonor            preferred speed donor species (nil = the planner's
  --                         pick). Machinist (Fastest) is 9 steps from Forest +
  --                         Meadows and needs a RUNNING GT machine under the
  --                         apiary: mc/run asks you to confirm that once.
  traitmax = {
    prioritizeProduction = true,
    speedTier = "fastest",
    speedDonor = "Machinist",
  },

  -- sites gets filled in by bee_keeper_manager_run.lua from the persisted
  -- scan + siteOverrides above (see M.loadSites) -- leave nil here.
  sites = nil,
}
