--[[
  req.lua -- the REQUEST branch in front of Mode (MVP, user 2026-12-01):

    Req{"a pending drone request this apiary may take? (req_core.pick)"}
    Req -->|yes| VisitR["visitApiary()"] --> rGrow["job = grow X, traitmax x traitmax"]
    rGrow --> rFetch["fetch X's traitmax princess + drones"] --> EnqR["enqueueBreedingJob()"]
    Req -->|no| Mode

  ctx.state.requestGrow (set each round by mc/features/requests.lua) lists
  the species whose orders still need drones. The grow's offspring are all
  traitmaxed X drones; the feature hands them out once a full stack is
  above the bank reserve. The foundation apiary never takes a request.
--]]
local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local Visit = require("core.nodes.visit")
local ParentSpec = require("core.nodes.s1_parent_spec")
local RC = require("core.nodes.req_core")

local function pickFor(ctx)
  local list = ctx.state.requestGrow
  if not (list and #list > 0) then return nil end
  local w = ctx.world
  local site = ctx.state.currentSite
  local isF = w.isFoundationSite and w.isFoundationSite(ctx, site) or false
  local busy = w._busyElsewhere and w._busyElsewhere(ctx) or {}
  return RC.pick(list, busy, isF)
end

Registry.define({
  name = "Req",
  children = {
    { to = "VisitR", guard = function(ctx)
      ctx.state.requestSpecies = pickFor(ctx)
      return ctx.state.requestSpecies ~= nil
    end },
    { to = "Mode", guard = function(ctx) return ctx.state.requestSpecies == nil end },
  },
})

Registry.define({
  name = "VisitR",
  run = function(ctx)
    local steps = Visit.runToRest(ctx, "ex")
    return string.format("visitApiary complete (%d internal step(s))", steps)
  end,
  -- a queen / committed pair here: nothing to load, so don't fetch parents
  -- for it (in-game Fister fetched Blue P+16D for a breeding apiary). The
  -- request waits for a free apiary; this one's descent ends.
  children = {
    { to = "BusyR", guard = function(ctx)
      local w = ctx.world
      ctx.state.requestBusy = w.apiaryBusy and w.apiaryBusy(ctx) or nil
      return ctx.state.requestBusy ~= nil
    end },
    { to = "rGrow", guard = function(ctx) return ctx.state.requestBusy == nil end },
  },
})

Registry.define({
  name = "BusyR",
  run = function(ctx) return "request waits: " .. tostring(ctx.state.requestBusy) end,
  children = {},
})

Registry.define({
  name = "rGrow",
  run = function(ctx)
    local job = { type = "grow", species = ctx.state.requestSpecies, traitmaxOnly = true }
    ctx.state.currentJob = job
    ctx.state.currentJobSpec = ParentSpec.jobParentSpec(job)
    return "job = request grow " .. job.species .. " (traitmax x traitmax)"
  end,
  children = { { to = "rFetch", guard = G.always } },
})

Registry.define({
  name = "rFetch",
  run = function(ctx) return ctx.world.fetchJobParents(ctx) end,
  children = { { to = "EnqR", guard = G.always } },
})

Registry.define({
  name = "EnqR",
  run = function(ctx) return ctx.world.enqueueBreedingJob(ctx) end,
  children = {},
})
