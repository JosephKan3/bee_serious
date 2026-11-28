--[[
  robot_world_s1_cache_test.lua -- the same traitmax-climb parity test as
  robot_world_s1_test.lua, with robot_world's storage cache switched ON
  (opts.storageCache). Proves the cache-backed scan/census/fetch reach the
  identical first job and fetch as legacy's storage calls.

  Run from the repo root: lua mc/world/robot_world_s1_cache_test.lua
--]]
RW_S1_CACHE = true
dofile("mc/world/robot_world_s1_test.lua")
