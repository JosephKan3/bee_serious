--[[
  pb.lua -- the PERFECT-BEE loop (PB subgraph), from
  docs/rainbow_traitmax_flow.md:

    T7 -->|every donor banked| Visit3
    Visit3["visitApiary()"] --> PB
    subgraph PB["buildPerfectBee() = runQualitySite selection"]
      p1["traitList = coverable traits; census of every bee (cargo+storage)"]
      p1 --> p0{"a donor without drone surplus?"}
      p0 -->|yes| pbGrow["job = grow donor (pure x pure: princess returns pure)"]
      pbGrow --> pbFetch["fetch the grow pair"]
      p0 -->|no| p2["princess = apiary's own if unmated, else best spendable by purity"]
      p2 --> p3["drone = BB.selectBestDrone(princess, spendable drones)"]
    end
    PB --> Enq3["enqueueBreedingJob()"]
    Enq3 --> Chk3{"perfectBeeBanked()?"}

  Node shapes (same conventions as s1.lua / s2.lua):
    - Visit3/p1/pbGrow/pbFetch/p2/p3/Enq3: ACTION nodes.
    - p0: pure DECISION.
    - Chk3: pure DECISION, always a leaf: "not yet" redescends next tick
      (T11 -> T7 -> Visit3), "yes" also needs no edge because next tick's
      T11 routes to Reach (the spread loop).
  The genetics (purity, perfect, drone scoring) live in the world backend
  (legacy bee_breeding on hardware); the reserve rule and counting are in
  pb_core.lua.
--]]

local Registry = require("core.engine.registry")
local G = require("core.engine.guards")
local Visit = require("core.nodes.visit")
local ParentSpec = require("core.nodes.s1_parent_spec")

Registry.define({
  name = "Visit3",
  run = function(ctx)
    local steps = Visit.runToRest(ctx, "ex")
    return string.format("visitApiary complete (%d internal step(s))", steps)
  end,
  children = { { to = "p1", guard = G.always } },
})

Registry.define({
  name = "p1",
  run = function(ctx) return ctx.world.computePerfectTraits(ctx) end,
  children = { { to = "p0", guard = G.always } },
})

Registry.define({
  name = "p0",
  children = {
    { to = "pbGrow", guard = function(ctx) return ctx.state.pbGrowSpecies ~= nil end },
    { to = "p2", guard = function(ctx) return ctx.state.pbGrowSpecies == nil end },
  },
})

-- pure state: the grow job + its parent spec, exactly the S1 grow shape so
-- the existing fetch/enqueue (bank pair allowed for grow) handle it
Registry.define({
  name = "pbGrow",
  run = function(ctx)
    local job = { type = "grow", species = ctx.state.pbGrowSpecies }
    ctx.state.currentJob = job
    ctx.state.currentJobSpec = ParentSpec.jobParentSpec(job)
    return "job = grow " .. job.species .. " (donor needs a drone surplus before it can be spent)"
  end,
  children = { { to = "pbFetch", guard = G.always } },
})

Registry.define({
  name = "pbFetch",
  run = function(ctx) return ctx.world.fetchJobParents(ctx) end,
  children = { { to = "Enq3", guard = G.always } },
})

Registry.define({
  name = "p2",
  run = function(ctx) return ctx.world.selectQualityPrincess(ctx) end,
  children = { { to = "p3", guard = G.always } },
})

Registry.define({
  name = "p3",
  run = function(ctx) return ctx.world.selectQualityDrone(ctx) end,
  children = { { to = "Enq3", guard = G.always } },
})

Registry.define({
  name = "Enq3",
  run = function(ctx) return ctx.world.enqueueBreedingJob(ctx) end,
  children = { { to = "Chk3", guard = G.always } },
})

Registry.define({
  name = "Chk3",
  children = {},
})
