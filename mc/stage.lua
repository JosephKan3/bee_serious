--[[
  mc/stage.lua -- which breeding STAGE the pen runs (user, 2026-12-02).

    config.stage = 1        (default for apiary-only runs) STAGE 1: reach alvearies.
                            Climb -> traitmax -> gigamax -> spread onto the
                            stage targets only (default Imperial), until each
                            has a GIGAMAX bank: stagePrincesses (4) line
                            princesses + stageDrones (64) line drones, ONE
                            identical traitmax genome. Nothing else is spread
                            or climbed, and the transvector dislocator is
                            never used (foundation mutations are out).
    config.stage = 2        (default for a Stage 2 alveary sites file) use the
                            full climb list and spread every reachable species
                            to its 1/16 traitmax bank; alveary foundation rigs
                            remain available.
    config.stage = "full"   legacy alias for the full climb/spread behaviour.
                            Prefer stage 2 for alveary runs.

    config.stageTargets     = { "Imperial" }
    config.stagePrincesses  = 4
    config.stageDrones      = 64

  Pure Lua (no OC requires): mc/run calls M.apply after loading the climb
  list; robot_world asks M.isStageOne / M.isTarget / M.bankGoal.
--]]

local M = {}

M.DEFAULTS = { stage = 1, targets = { "Imperial" }, princesses = 4, drones = 64 }

function M.settings(config)
  config = config or {}
  local stage = config.stage
  if stage == nil then stage = M.DEFAULTS.stage end
  return {
    stage = stage,
    targets = config.stageTargets or M.DEFAULTS.targets,
    princesses = config.stagePrincesses or M.DEFAULTS.princesses,
    drones = config.stageDrones or M.DEFAULTS.drones,
  }
end

function M.isStageOne(config) return M.settings(config).stage == 1 end

-- the dislocator (foundation mutations) runs only past stage 1
function M.useFoundation(config) return not M.isStageOne(config) end

function M.isTarget(config, X)
  if not M.isStageOne(config) then return false end
  for _, t in ipairs(M.settings(config).targets) do if t == X then return true end end
  return false
end

-- the bank a stage target is DONE at: { P = line princesses, D = line drones }
-- (nil: not a stage target -> the normal 1/16 bank)
function M.bankGoal(config, X)
  if not M.isTarget(config, X) then return nil end
  local s = M.settings(config)
  return { P = s.princesses, D = s.drones }
end

-- a climb list cut down to the targets' trees: the listed steps that are the
-- targets or their ancestors (by each step's one recipe), targets = only the
-- stage targets; imports kept only when the tree uses them
function M.filterClimbList(list, targets)
  if not (list and list.steps) then return list end
  local byResult = {}
  for _, st in ipairs(list.steps) do byResult[st.result] = st end
  local need, queue = {}, {}
  for _, t in ipairs(targets) do queue[#queue + 1] = t end
  while #queue > 0 do
    local sp = table.remove(queue)
    if not need[sp] then
      need[sp] = true
      local st = byResult[sp]
      if st then queue[#queue + 1] = st.princess; queue[#queue + 1] = st.drone end
    end
  end
  local out = { steps = {}, targets = {}, imports = {} }
  for _, st in ipairs(list.steps) do
    if need[st.result] then out.steps[#out.steps + 1] = st end
  end
  local listed = {}
  for _, t in ipairs(list.targets or {}) do listed[t.species] = t end
  for _, t in ipairs(targets) do
    out.targets[#out.targets + 1] = listed[t] or { species = t, tier = "stage1" }
  end
  for _, sp in ipairs(list.imports or {}) do
    if need[sp] then out.imports[#out.imports + 1] = sp end
  end
  return out
end

-- startup: in stage 1, cut config.climbListData down to the targets' trees.
-- Returns a line for the log.
function M.apply(config, alvearyMode)
  config = config or {}
  if config.stage == nil and alvearyMode then config.stage = 2 end
  local s = M.settings(config)
  if s.stage == 2 then
    return "stage 2 (alvearies): full climb list, every reachable species to its 1/16 traitmax bank"
  end
  if s.stage ~= 1 then
    return "stage: " .. tostring(s.stage) .. " (legacy full climb/spread behavior)"
  end
  local before = config.climbListData and #(config.climbListData.steps or {}) or 0
  if config.climbListData then config.climbListData = M.filterClimbList(config.climbListData, s.targets) end
  local after = config.climbListData and #(config.climbListData.steps or {}) or 0
  return string.format("stage 1 (apiaries -> alvearies): targets %s, done at %dP/%dD gigamax; climb list %d -> %d steps; no dislocator",
    table.concat(s.targets, ","), s.princesses, s.drones, before, after)
end

return M
