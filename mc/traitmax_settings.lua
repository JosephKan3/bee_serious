--[[
  mc/traitmax_settings.lua -- user-facing traitmax settings, applied once at
  startup by mc/run (and tools/world/bankreport):

    config.traitmax = {
      prioritizeProduction = true,      -- make production SPEED a traitmax target
      speedTier = "fastest",            -- "fastest" (>= 1.7) or "blinding" (>= 2.0)
      speedDonor = "Light Blue",        -- preferred speed donor; nil = planner's pick
                                        -- (Machinist until 2026-12-02: needs a running GT machine)
    }

  - GregTech bees are missing from the source-parsed bee_templates.dat;
    bee_templates_gt.dat (tools/gt_bee_speeds.py, from the gregtech jar)
    adds their production speeds, so GT donors are visible to the planner.
  - speedDonor: every OTHER species' speed allele is dropped from the
    templates, so the planner can only cover speed through that donor (the
    greedy donor pick otherwise prefers whatever it likes, e.g. Apatite).
  - Special conditions the user has ACCEPTED (they set it up in the world)
    are treated as met instead of deferred; see acceptConditions().

  Pure Lua: config, the trait config module and the templates table are
  passed in (testable off-hardware).
--]]

local M = {}

M.DEFAULTS = { prioritizeProduction = true, speedTier = "fastest", speedDonor = "Light Blue" }
M.TIER = { fastest = 1.7, blinding = 2.0 }

local function canon(s) return (tostring(s):upper():gsub("[^A-Z0-9]", "")) end

local function settings(config)
  local t = config.traitmax or {}
  local out = {}
  for k, v in pairs(M.DEFAULTS) do out[k] = v end
  for k, v in pairs(t) do out[k] = v end
  return out
end
M.settings = settings

-- merge GT templates, set the speed target, pin the speed donor.
-- gtTemplates: the loaded bee_templates_gt.dat table (or nil)
-- Returns a one-line description for the log.
function M.apply(config, traitCfg, gtTemplates)
  local s = settings(config)
  local merged = 0
  if gtTemplates and config.templates then
    for k, v in pairs(gtTemplates) do
      if config.templates[k] == nil then config.templates[k] = v; merged = merged + 1 end
    end
  end
  -- Gendustry colour bees (mc/templates_gendustry.lua): Light Blue, the
  -- default speed donor since 2026-12-02, is one of them
  local okG, gdTemplates = pcall(require, "mc.templates_gendustry")
  if okG and type(gdTemplates) == "table" and config.templates then
    for k, v in pairs(gdTemplates) do
      if config.templates[k] == nil then config.templates[k] = v; merged = merged + 1 end
    end
  end
  if not s.prioritizeProduction then
    traitCfg.targets.speed = { kind = "any" }
    return string.format("traitmax: production speed NOT a target (prioritizeProduction=false); %d GT templates", merged)
  end
  local target = M.TIER[s.speedTier] or M.TIER.fastest
  traitCfg.targets.speed = { kind = "atLeast", target = target }
  local donorNote = "planner's choice"
  if s.speedDonor and config.templates then
    local want, found = canon(s.speedDonor), false
    for key, entry in pairs(config.templates) do
      if entry.traits and entry.traits.speed ~= nil then
        if canon(key) == want then found = true
        else entry.traits.speed = nil end -- only the preferred donor supplies speed
      end
    end
    donorNote = found and s.speedDonor or (s.speedDonor .. " (NOT FOUND in templates: speed uncoverable)")
  end
  return string.format("traitmax: production speed >= %.1f (%s), speed donor: %s; %d GT/Gendustry templates merged",
    target, s.speedTier, donorNote, merged)
end

-- ------------------------------------------------- special conditions
-- A special condition is ACCEPTED when the user confirmed it is set up in the
-- world (e.g. "a running GT machine under every apiary"). Accepted ones are
-- treated as met; anything else is deferred (logged), as before.
M.KNOWN = {
  plains_biome = {
    pattern = "Occurs within a plains biome",
    prompt = "The pen's apiaries stand in a Plains biome (Rural needs it to mutate).",
  },
  gt_machine = {
    pattern = "running GT Machine",
    prompt = "Machinist (the production-speed donor) only mutates with a RUNNING GregTech machine\n"
      .. "directly below the apiary. Put a running GT machine under EVERY apiary in the pen.",
  },
}

-- conds: list of condition strings for one mutation step
function M.allAccepted(conds, accepted)
  for _, c in ipairs(conds or {}) do
    local ok = false
    for id in pairs(accepted or {}) do
      local k = M.KNOWN[id]
      if k and tostring(c):find(k.pattern, 1, true) then ok = true end
    end
    if not ok then return false end
  end
  return true
end

return M
