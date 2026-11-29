-- genomeprobe.lua: print the chromosome allele UIDs of the first bee of a
-- species in the pen chests (read-only), e.g. `genomeprobe Meadows`.
local w = require("component").debug.getWorld()
local want = "species" .. ((...) or "meadows"):lower()
for _, c in ipairs({ { -221, 78, -11 }, { -221, 78, -12 } }) do
  local nbt = w.getTileNBT(c[1], c[2], c[3])
  for _, item in ipairs((nbt and nbt.value.Items and nbt.value.Items.value) or {}) do
    local tag = item.value.tag
    local g = tag and tag.value.Genome
    local chs = g and g.value.Chromosomes and g.value.Chromosomes.value
    if chs and chs[1].value.UID0.value:lower():find(want, 1, true) then
      print("item id", item.value.id.value, "slot", item.value.Slot.value)
      for k, v in pairs(tag.value) do if k ~= "Genome" then print(" tag." .. k, v.type, tostring(v.value)) end end
      for _, ch in ipairs(chs) do
        local s = ch.value.Slot and ch.value.Slot.value
        print(string.format("  chr %s: %s | %s", tostring(s), ch.value.UID0.value, ch.value.UID1.value))
      end
      return
    end
  end
end
print("none found")
