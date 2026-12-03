package.path = "./?.lua;" .. package.path

local Stage = require("mc.stage")
local failures = 0

local function check(name, cond)
  if cond then
    print("OK   " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name)
  end
end

local function newConfig(stage)
  return {
    stage = stage,
    stageTargets = { "Imperial" },
    climbListData = {
      steps = {
        { result = "Imperial", princess = "Majestic", drone = "Common" },
        { result = "Rocky", princess = "Common", drone = "Forest" },
      },
      targets = { { species = "Imperial" }, { species = "Rocky" } },
      imports = {},
    },
  }
end

local apiary = newConfig(nil)
Stage.apply(apiary, false)
check("apiary-only run defaults to Imperial Stage 1",
  Stage.isStageOne(apiary) and #apiary.climbListData.steps == 1)

local alveary = newConfig(nil)
local message = Stage.apply(alveary, true)
check("Stage 2 alveary run defaults to full climb/spread",
  alveary.stage == 2 and not Stage.isStageOne(alveary) and #alveary.climbListData.steps == 2)
check("Stage 2 uses 1/16 banks and permits alveary foundation work",
  Stage.bankGoal(alveary, "Rocky") == nil and Stage.useFoundation(alveary)
    and message:find("1/16 traitmax bank") ~= nil)

local explicitStage1 = newConfig(1)
Stage.apply(explicitStage1, true)
check("explicit Stage 1 override is preserved for alveary runs",
  Stage.isStageOne(explicitStage1) and #explicitStage1.climbListData.steps == 1)

if failures > 0 then error(failures .. " stage test(s) failed") end
print("ALL PASS")
