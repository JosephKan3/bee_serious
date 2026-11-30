-- dislocate_config.lua: Watson's foundation pen (world coordinates).
-- Watson starts on his charger facing WEST; every position below is a world
-- block coordinate (x, y, z) as the F3 screen / Debug Card shows it.
return {
  home = { -192, 79, -11 },     -- Watson's cell, on top of the charger
  cruiseY = 79,                 -- clear flight level (walls are one block high at y78)

  dislocator = { -193, 77, -16 },  -- Transvector Dislocator, facing south
  foundation = { -193, 77, -15 },  -- the block it swaps: under the apiary
  apiary = { -193, 78, -15 },      -- the designated apiary
  lever = { -193, 78, -17 },       -- floor lever that powers the dislocator

  -- where foundation blocks are kept (Watson looks at each from above and
  -- binds each from its north side, which must stay air).
  -- After a swap the old foundation block sits where the new one was, so
  -- blocks move between these cells and the foundation over time.
  storage = {
    { -189, 78, -14 },
    { -188, 78, -14 },
    { -187, 78, -14 },
  },

  -- block name (geolyzer) [+ metadata] for each foundation the bees need
  blocks = {
    clay = { name = "minecraft:clay" },
    aluminium = { name = "gregtech:gt.blockmetal1", meta = 1 },
    lapis = { name = "thaumicbases:genericSlab_full", meta = 7 },  -- the "lapis" block in the pen
  },
}
