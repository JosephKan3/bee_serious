package.path = "./?.lua;" .. package.path

local Foundation = require("mc.stage2.foundation2")
local failures = 0

local function check(name, cond)
  if cond then
    print("OK   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name)
  end
end

local function alveary(id, kind, rigged)
  local a = {
    id = id,
    type = kind,
    rig = { expected = { dislocator = {}, lever = {}, air1 = {}, air2 = {} } },
  }
  if rigged then
    a.dislocator, a.lever, a.air1, a.air2 = {}, {}, {}, {}
  end
  return a
end

local rigs = Foundation.rigs({
  alvearies = {
    alveary(1, "pure", false),
    alveary(3, "cold", true),
    alveary(4, "hot", true),
    alveary(9, "warm", true),
  },
})

check("only alvearies with detected dislocator and lever rigs are usable",
  rigs[1] == nil and rigs[3] ~= nil and rigs[4] ~= nil and rigs[9] ~= nil)
check("Stage 2 site names resolve to their rigged alveary IDs",
  Foundation.siteId(rigs, { name = "alv3-cold" }) == 3
    and Foundation.siteId(rigs, { name = "alv1-pure" }) == nil)

if failures > 0 then error(failures .. " foundation test(s) failed") end
print("ALL PASS")
