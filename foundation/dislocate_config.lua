-- dislocate_config.lua: Watson's foundation pen (world coordinates, x y z as
-- the F3 screen / Debug Card shows them).
--
-- USER SETTING: put the dislocator's position and the way it faces here (or
-- run `dislocate setpos <x> <y> <z> <north|south|east|west>` on Watson, which
-- saves /home/dislocator_pos.txt and overrides these two lines). The
-- foundation cell (in front of it), the apiary (on that cell) and the lever
-- (on the floor behind it) are worked out from them; set foundation /
-- apiary / lever below only if your build differs.
return {
  dislocator = { -185, 77, 4 },
  facing = "south",

  home = { -183, 79, 7 },       -- Watson's cell, on top of the charger
  homeFacing = "west",          -- the way he faces there (mc/run's Nav frame)
  cruiseY = 79,                 -- clear flight level (pen walls are at y78)

  -- an AIR cell next to the foundation (not the dislocator side) that Watson
  -- can fly down into: after every swap he looks at the foundation from here
  -- and stops foundation work if it isn't the block he swapped in (a broken
  -- crystal cluster leaves the slot empty). (-185,78,6) above it is air too.
  view = { -185, 77, 6 },

  -- the foundation-block array (spawned by tools/world/foundations.lua).
  -- Watson reads each cell from the cell above it. A swap puts the old
  -- foundation where the new one was, so blocks move around over time.
  -- x = -186 is skipped: the terraformer focus sits at (-186, 79, 1). The
  -- crystal home cells are the east column (x = -184), with static stone
  -- supports beside them at x = -183.
  storage = {
    { -192, 78, 0 }, { -191, 78, 0 }, { -190, 78, 0 }, { -189, 78, 0 },
    { -188, 78, 0 }, { -187, 78, 0 }, { -185, 78, 0 }, { -184, 78, 0 },
    { -192, 78, -1 }, { -191, 78, -1 }, { -190, 78, -1 }, { -189, 78, -1 },
    { -188, 78, -1 }, { -187, 78, -1 }, { -185, 78, -1 }, { -184, 78, -1 },
  },

  -- foundation blocks: label = the block name in the mutation's condition
  -- ("Requires <label> as a foundation."), name/meta = the world block.
  -- GT checks most of these by ore dictionary (blockCopper ...), so GT's own
  -- metal blocks qualify. Sources: gregtech GTBeeDefinition + LoaderGTBlockFluid.
  --
  -- CRYSTAL CLUSTERS (Thaumcraft blockCrystal) drop unless the block they hang
  -- on is solid (BlockCrystal.onNeighborBlockChange; TileCrystal.orientation).
  -- Never bottom-mounted (the foundation cell has a GT cable under it) and
  -- never on the dislocator. Ours are orientation 4: they hang on the block
  -- to their EAST. In the foundation cell that is a stone support at
  -- (-184,77,5) (WEST of it is a GT cable, below a cable, north the
  -- dislocator, south the view cell); in their HOME cells (the east column
  -- of the array, x = -184) static stone supports at x = -183. `homeCell` =
  -- the cell a crystal always returns to before anything else is swapped in,
  -- so it never sits next to the dislocator or on a block that moves.
  -- tools/world/foundations.lua places the supports and mounts the crystals.
  blocks = {
    clay      = { label = "Clay", name = "minecraft:clay" },
    coal      = { label = "Block of Coal", name = "minecraft:coal_block" },
    redstone  = { label = "Block of Redstone", name = "minecraft:redstone_block" },
    lapis     = { label = "Lapis Lazuli Block", name = "minecraft:lapis_block" },
    iron      = { label = "Block of Iron", name = "minecraft:iron_block" },
    copper    = { label = "Copper Block", name = "gregtech:gt.blockmetal2", meta = 7 },
    tin       = { label = "Tin Block", name = "gregtech:gt.blockmetal7", meta = 7 },
    nickel    = { label = "Block of Nickel", name = "gregtech:gt.blockmetal5", meta = 4 },
    zinc      = { label = "Block of Zinc", name = "gregtech:gt.blockmetal8", meta = 6 },
    aluminium = { label = "Block of Aluminum", name = "gregtech:gt.blockmetal1", meta = 1 },
    titanium  = { label = "Block of Titanium", name = "gregtech:gt.blockmetal7", meta = 9 },
    salt      = { label = "Block of Salt", name = "harvestcraft:spamcompressedsaltBlockalt" },
    slime     = { label = "Congealed Green Slime", name = "TConstruct:slime.gel", meta = 1 },
    rubber    = { label = "Rubber Wood", name = "IC2:blockRubWood" },
    order     = { label = "Order Crystal Cluster", name = "Thaumcraft:blockCrystal", meta = 4,
                  homeCell = { -184, 78, -1 } },
    entropy   = { label = "Entropy Crystal Cluster", name = "Thaumcraft:blockCrystal", meta = 5,
                  homeCell = { -184, 78, 0 } },
  },
}
