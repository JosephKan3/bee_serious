--[[
  s1_parent_spec.lua — ported from legacy jobParentSpec
  (bee_keeper_manager.lua:1466). This is the `spec` node in
  docs/rainbow_traitmax_flow.md's S1 subgraph: turns a job (from
  s1_scheduler_core.lua) into WHAT the princess/drone parents must be —
  the census key to look them up by, and whether a carrier is an
  acceptable fallback. `dir`, S1's next node, is purely a documentation
  annotation in the chart (directionality: princess=allele1, drone=
  allele2) already encoded by which struct field is p* vs d* below — kept
  as a separate exported function anyway (M.direction) so the "every
  conditional/labeled step is its own unit-testable piece" requirement
  holds even for a node that's mostly documentation in the legacy code.

  Census key convention (matches legacy exactly):
    "P:<species>" — pure princess of species
    "D:<species>" — pure drone of species
    "V:<species>" — hybrid/carrier PRINCESS carrying that species' allele
    "W:<species>" — hybrid/carrier DRONE carrying that species' allele
--]]

local M = {}

-- spec node: job -> { pKey, pSpecies?, pAllele?, pVessel, pAllowCarrier?,
-- pAltKey?, dKey, dSpecies?, dAllele?, dVessel?, dAllowCarrier?, dAltKey? }
-- or nil for an unknown job type (done/blocked have no parents to fetch).
function M.jobParentSpec(job)
  if job.type == "mutate" then
    local spec = {
      pKey = "P:" .. job.princess, pSpecies = job.princess, pVessel = false,
      pAllowCarrier = true, pAltKey = "V:" .. job.princess,
      dKey = "D:" .. job.drone, dSpecies = job.drone,
      dAllowCarrier = true, dAltKey = "W:" .. job.drone,
    }
    -- no surplus pure parent of that species: the carrier ONLY (the pure one
    -- is the bank's reserve, s1_scheduler_core.mutateJob)
    if job.princessCarrierOnly then
      spec.pKey, spec.pAltKey, spec.pSpecies, spec.pAllele, spec.pVessel =
        "V:" .. job.princess, nil, nil, job.princess, true
    end
    if job.droneCarrierOnly then
      spec.dKey, spec.dAltKey, spec.dVessel = "W:" .. job.drone, nil, true
    end
    return spec
  elseif job.type == "grow" then
    return {
      pKey = "P:" .. job.species, pSpecies = job.species, pVessel = false,
      dKey = "D:" .. job.species, dSpecies = job.species,
    }
  elseif job.type == "growDrone" then
    return {
      pKey = "P:" .. job.species, pSpecies = job.species, pVessel = false,
      dKey = "W:" .. job.species, dSpecies = job.species, dVessel = true,
    }
  elseif job.type == "convert" then
    return {
      pKey = "V:" .. job.to, pAllele = job.to, pVessel = true,
      dKey = "D:" .. job.to, dSpecies = job.to,
    }
  elseif job.type == "fix" then
    return {
      pKey = "V:" .. job.species, pAllele = job.species, pVessel = true,
      dKey = "W:" .. job.species, dSpecies = job.species, dVessel = true,
    }
  elseif job.type == "seedDrone" then
    return {
      pKey = "V:" .. job.species, pAllele = job.species, pVessel = true,
      dKey = "D:" .. job.drone, dSpecies = job.drone,
    }
  elseif job.type == "seedCarrier" then
    -- a free HYBRID princess (carrying some other species) x X's drone:
    -- her offspring princess carries X (s1_scheduler_core.replenishJob rung 3)
    return {
      pKey = "V:" .. job.carrier, pAllele = job.carrier, pVessel = true,
      dKey = (job.pureDrone and "D:" or "W:") .. job.species, dSpecies = job.species,
      dVessel = not job.pureDrone, dAllowCarrier = true, dAltKey = "W:" .. job.species,
    }
  elseif job.type == "seedPrincess" then
    -- pureDrone: a surplus PURE X drone (replenishJob rung 2), else a W:X carrier
    return {
      pKey = "P:" .. job.princess, pSpecies = job.princess, pVessel = false,
      dKey = (job.pureDrone and "D:" or "W:") .. job.species, dSpecies = job.species,
      dVessel = not job.pureDrone, dAllowCarrier = job.pureDrone or nil,
      dAltKey = job.pureDrone and ("W:" .. job.species) or nil,
    }
  end
  return nil
end

-- dir node: reports the directionality the chart's `dir` node documents --
-- princess = allele1 (the spec's p-side), drone = allele2 (the spec's
-- d-side). Not a new decision (the fields already encode it); exposed so a
-- caller/log can assert/print it explicitly, matching the chart's own
-- explicit `dir` node rather than leaving it implicit.
function M.direction(spec)
  if not spec then return nil end
  return { allele1 = spec.pSpecies or spec.pAllele, allele2 = spec.dSpecies or spec.dAllele }
end

return M
