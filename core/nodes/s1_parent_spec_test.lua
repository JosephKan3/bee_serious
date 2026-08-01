--[[
  s1_parent_spec_test.lua — unit tests for core/nodes/s1_parent_spec.lua.

  Run: lua core/nodes/s1_parent_spec_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Spec = require("core.nodes.s1_parent_spec")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

-- ---- jobParentSpec: one case per job type ----

do
  local s = Spec.jobParentSpec({ type = "mutate", princess = "Forest", drone = "Wintry", result = "Common" })
  check("mutate: pKey/dKey", s.pKey == "P:Forest" and s.dKey == "D:Wintry")
  check("mutate: allows carrier fallback on both sides", s.pAllowCarrier == true and s.dAllowCarrier == true)
  check("mutate: alt keys are the carrier census keys", s.pAltKey == "V:Forest" and s.dAltKey == "W:Wintry")
  check("mutate: princess is not a vessel", s.pVessel == false)
end

do
  local s = Spec.jobParentSpec({ type = "grow", species = "Common" })
  check("grow: pure pair, both same species", s.pKey == "P:Common" and s.dKey == "D:Common")
  check("grow: no carrier fallback", s.pAllowCarrier == nil and s.dAllowCarrier == nil)
end

do
  local s = Spec.jobParentSpec({ type = "growDrone", species = "Common" })
  check("growDrone: pure princess x carrier drone (vessel)", s.pKey == "P:Common" and s.dKey == "W:Common")
  check("growDrone: drone side is a vessel", s.dVessel == true)
end

do
  local s = Spec.jobParentSpec({ type = "convert", to = "Forest" })
  check("convert: carrier princess (vessel) x pure drone", s.pKey == "V:Forest" and s.dKey == "D:Forest")
  check("convert: princess side is a vessel keyed by allele", s.pVessel == true and s.pAllele == "Forest")
end

do
  local s = Spec.jobParentSpec({ type = "fix", species = "Common" })
  check("fix: carrier princess x carrier drone, both vessels", s.pKey == "V:Common" and s.dKey == "W:Common")
  check("fix: both sides are vessels", s.pVessel == true and s.dVessel == true)
end

do
  local s = Spec.jobParentSpec({ type = "seedDrone", species = "Common", drone = "Wintry" })
  check("seedDrone: carrier princess (vessel) x pure parent drone", s.pKey == "V:Common" and s.dKey == "D:Wintry")
end

do
  local s = Spec.jobParentSpec({ type = "seedPrincess", species = "Common", princess = "Forest" })
  check("seedPrincess: pure parent princess x carrier drone (vessel)", s.pKey == "P:Forest" and s.dKey == "W:Common")
  check("seedPrincess: drone side is a vessel", s.dVessel == true)
end

check("unknown job type returns nil", Spec.jobParentSpec({ type = "done" }) == nil)
check("blocked job type returns nil", Spec.jobParentSpec({ type = "blocked", need = "x" }) == nil)

-- ---- direction ----

do
  local s = Spec.jobParentSpec({ type = "mutate", princess = "Forest", drone = "Wintry", result = "Common" })
  local dir = Spec.direction(s)
  check("direction: allele1 is the princess species (mutate)", dir.allele1 == "Forest")
  check("direction: allele2 is the drone species (mutate)", dir.allele2 == "Wintry")
end

do
  local s = Spec.jobParentSpec({ type = "convert", to = "Forest" })
  local dir = Spec.direction(s)
  check("direction: falls back to pAllele when pSpecies is nil (convert)", dir.allele1 == "Forest")
end

check("direction of nil spec is nil", Spec.direction(nil) == nil)

print()
if failures == 0 then
  print("All s1_parent_spec tests passed.")
else
  print(failures .. " s1_parent_spec test(s) FAILED.")
  os.exit(1)
end
