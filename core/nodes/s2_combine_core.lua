--[[
  s2_combine_core.lua — pure serial-imprint combine planner, ported from
  legacy/bee_combine.lua. This is the logic behind S2's `q1` node (stage
  detection -> workingTrait) and the underlying convergence primitive the
  design doc's S2 subgraph is built around.

  opts = { target = <species>, traitOrder = {trait, ...},
           isGood = function(trait, val) -> bool,
           speciesKey = function(speciesVal) -> speciesKey }
  genotype g = { species = {active=,inactive=}, [trait] = {active=,inactive=} }
--]]

local M = {}

local function speciesGood(g, opts, which)
  return opts.speciesKey(g.species[which]) == opts.target
end
local function traitGood(g, trait, opts, which)
  return opts.isGood(trait, g[trait][which]) and true or false
end

-- Correct alleles a bee has over {species} + traits[1..n] (0/1/2 per locus).
function M.correctAlleles(g, n, opts)
  local s = 0
  if speciesGood(g, opts, "active") then s = s + 1 end
  if speciesGood(g, opts, "inactive") then s = s + 1 end
  for i = 1, n do
    local t = opts.traitOrder[i]
    if traitGood(g, t, opts, "active") then s = s + 1 end
    if traitGood(g, t, opts, "inactive") then s = s + 1 end
  end
  return s
end

function M.speciesHom(g, opts)
  return speciesGood(g, opts, "active") and speciesGood(g, opts, "inactive")
end
function M.traitHom(g, trait, opts)
  return traitGood(g, trait, opts, "active") and traitGood(g, trait, opts, "inactive")
end

-- Is this bee species-X-pure AND homozygous-good on traits[1..n]?
function M.meetsStage(g, n, opts)
  if not M.speciesHom(g, opts) then return false end
  for i = 1, n do
    if not M.traitHom(g, opts.traitOrder[i], opts) then return false end
  end
  return true
end

-- q1: the current STAGE over a pool -- the largest k for which some bee is
-- species-pure AND traits[1..k] all homozygous-good.
function M.stage(bees, opts)
  local best = 0
  for _, g in ipairs(bees or {}) do
    if M.speciesHom(g, opts) then
      local k = 0
      for i = 1, #opts.traitOrder do
        if M.traitHom(g, opts.traitOrder[i], opts) then k = i else break end
      end
      if k > best then best = k end
    end
  end
  return best
end

-- Whether a perfect bee exists.
function M.isDone(bees, opts)
  return M.stage(bees, opts) >= #opts.traitOrder
end

-- q1's actual output: the leftmost not-yet-fixed trait (workingTrait) --
-- stage+1, capped at the last trait. nil if already done.
function M.workingTrait(bees, opts)
  local s = M.stage(bees, opts)
  if s >= #opts.traitOrder then return nil end
  local working = math.min(s + 1, #opts.traitOrder)
  return opts.traitOrder[working], working, s
end

return M
