-- honeyfill: top up every test pen's honeydew drawer (the robots' analyze
-- fuel) with the Debug Card. A robot with no honeydew can't analyze, its
-- cargo fills with unanalyzed bees and every load fails (Billy, 2026-11-30).
-- Pen 1 (-220,78,-11), pen 2 (-220,78,-21), pen 3 (-220,78,-31), Watson (-185,78,7).
local w = require("component").debug.getWorld()
for _, d in ipairs({ { -220, 78, -11 }, { -220, 78, -21 }, { -220, 78, -31 }, { -185, 78, 7 } }) do
  -- insert far more than fits; insertItem keeps going until the drawer is full
  local ok, err = w.insertItem("Forestry:honeydew", 4096, 0, "", d[1], d[2], d[3], 1)
  print(string.format("drawer %d,%d,%d: %s %s", d[1], d[2], d[3], tostring(ok), tostring(err or "")))
end
