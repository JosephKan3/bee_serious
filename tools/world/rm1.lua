-- rm1.lua <chest 1|2> <slot>: remove ONE item from a pen chest slot via the
-- Debug Card. Slots are 1-based (OC's removeItem subtracts 1), matching the
-- bank report's sN. Use this to delete a stack, NOT a setTileNBT rewrite:
-- Forestry's chest keeps slots that are missing from a written Items list
-- (in-game: a "deleted" Enderium princess was still there).
local w = require("component").debug.getWorld()
local a = { ... }
local CH = { { -221, 78, -11 }, { -221, 78, -12 } }
local c = CH[tonumber(a[1])]
print("removeItem", w.removeItem(c[1], c[2], c[3], tonumber(a[2]), 1))
