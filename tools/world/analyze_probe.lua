-- analyze_probe.lua: run ON THE ROBOT. Lists every cargo bee that is not
-- analyzed and tries beekeeper.analyze on it, printing the raw result
-- (diagnoses bees the analyzer silently skips).
local component = require("component")
local robot = require("robot")
local ic = component.inventory_controller
local bk = component.beekeeper
local config = dofile("/home/bee_keeper_manager_config.lua")
local honey = config.honeySlot or 1
local h = ic.getStackInInternalSlot(honey)
print("honey slot " .. honey .. ": " .. tostring(h and h.label) .. " x" .. tostring(h and h.size))
for slot = 1, robot.inventorySize() do
  local st = ic.getStackInInternalSlot(slot)
  if st and st.name and (st.name:find("bee") or st.name:find("Bee")) then
    local ind = st.individual
    local an = ind and ind.isAnalyzed
    if not an then
      robot.select(slot)
      local ok, err = bk.analyze(honey)
      local after = ic.getStackInInternalSlot(slot)
      print(string.format("slot %d %s (%s): individual=%s analyze -> %s %s ; now analyzed=%s",
        slot, tostring(st.label), tostring(st.name), tostring(ind ~= nil), tostring(ok), tostring(err),
        tostring(after and after.individual and after.individual.isAnalyzed)))
    end
  end
end
robot.select(1)
