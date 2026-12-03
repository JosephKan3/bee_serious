--[[
  mc/run.lua — run the core/ node graph on the REAL robot, against
  mc/world/robot_world.lua (legacy hardware functions underneath).

  Deployed into the robot's home by tools/world/deploy_mc.py alongside the
  legacy program (which it reuses for hardware I/O). Run from /home:

      mc/run            -- probe: Start -> Scan -> Init, then the VISIT
                           subgraph once per site, then fly home. NO breeding,
                           NO discards.
      mc/run cycle N    -- BREEDS: Start -> Scan -> Init, then N rounds of the
                           full Mode descent per site (traitmax: T11 -> T7 ->
                           Climb -> Visit1 -> S1 -> fetch -> Enq1), with the
                           Cycle bookkeeping (consolidate, charge) between
                           rounds. Rainbow/species/S2 still stubbed.
                           Mutations needing a special condition are
                           DEFERRED (logged); add "interactive" as a 3rd
                           arg for legacy's beep-and-wait instead.
      ... nocache       -- (any mode) storage through legacy's calls instead
                           of the slot cache (mc/world/storage_cache.lua)

  Writes:
      mc_run.log    -- every print + one "[step]" line per engine step
                       (node path -> next : status), for diffing against a
                       dumpstate snapshot and against sim/run.lua's trace
      mc_state.txt  -- serialized summary of ctx.state at the end
--]]

package.path = "/home/?.lua;" .. package.path

-- OpenOS keeps package.loaded across programs in one boot. Without this, a
-- second `mc/run` re-defines every node into the still-populated Registry
-- ("node 'Start' is already registered") and reuses legacy's config table
-- with a STALE cached census (_bankCensus). Start every run clean.
for name in pairs(package.loaded) do
  if name:match("^core%.") or name:match("^mc%.") or name:match("^bee_") or name:match("^foundation%.") then
    package.loaded[name] = nil
  end
end

-- tee print() into mc_run.log (same idea as legacy bee_keeper_manager_run)
-- LOG ROTATION: the robot's 4 MB drive filled up (in-game 2026-11-29:
-- mc_run.log 1.3 MB + agent_out.log 1 MB; every write then failed silently,
-- bank_report.txt came out empty). mc_run.log keeps ONE older generation;
-- agent_out.log (agentd's tee of the same prints) is just emptied. Checked
-- inside the tee: a single 80-round run writes ~200 KiB.
local LOG, OLD, AOUT = "/home/mc_run.log", "/home/mc_run.log.old", "/home/agent_out.log"
local LOG_CAP = 64 * 1024
local okFs, fsys = pcall(require, "filesystem")
if not (okFs and fsys and fsys.size) then fsys = nil end
local logFile, logBytes, lineCount = nil, 0, 0
local function openLog()
  if fsys and (fsys.size(LOG) or 0) > LOG_CAP then
    fsys.remove(OLD)
    fsys.rename(LOG, OLD)
  end
  logBytes = fsys and (fsys.size(LOG) or 0) or 0
  logFile = io.open(LOG, "a")
end
openLog()
-- MVP (mc/out): print() is now a DIAGNOSTIC (out.dbg): always logged, on the
-- screen only with config.debug (everything shows until config is read).
-- Lines meant for the user go through out.say.
local realPrint = print
local Out = require("mc.out")
local function logLine(line)
  if logFile then
    logFile:write(line, "\n")
    logFile:flush()
    logBytes = logBytes + #line + 1
    if logBytes > LOG_CAP then
      logFile:close()
      openLog()
    end
    lineCount = lineCount + 1
    if fsys and lineCount % 50 == 0 and (fsys.size(AOUT) or 0) > LOG_CAP then
      local f = io.open(AOUT, "w")
      if f then f:close() end
    end
  end
end
Out.configure({ sink = logLine, screen = realPrint, debug = true })
_G.print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
  Out.dbg(table.concat(parts, "\t"))
end

local args = { ... }
-- "nocache" anywhere in the args: use legacy's storage calls instead of the
-- storage cache (mc/world/storage_cache.lua)
local useCache = true
for i = #args, 1, -1 do
  if args[i] == "nocache" then useCache = false; table.remove(args, i) end
end

-- set when the robot finds itself off the charger at home: the failsafe must
-- not fly it anywhere
local LOST = false

local function main()
  local writeBankReport -- set in cycle mode (bank_report.txt)
  local mode = args[1] or "probe"
  local rounds = tonumber(args[2] or "") or 1
  print(string.format("===== mc/run %s %s started %s =====", mode,
    mode == "cycle" and rounds or "", tostring(os.time())))
  -- MEMORY (user 2026-12-02, allowBytecode=true): our modules keep only
  -- their stripped copy (no line numbers / local names, ~28% less code
  -- memory). Before any require; nothing changes where bytecode is refused
  do
    local okS, SL = pcall(require, "mc.stripload")
    if okS then
      local on, why = SL.install()
      print("[mem] stripped modules: " .. (on and "on" or "off") .. " (" .. tostring(why) .. ")")
    end
  end
  local component = require("component")
  local serialization = require("serialization")
  local robotLib = require("robot")
  -- let the GC reclaim the previous program's garbage before the big file
  -- loads (a back-to-back run died in loadfile: "not enough memory for
  -- buffer allocation" with 1.2 MB free a minute later)
  for _ = 1, 10 do os.sleep(0.05) end

  local Engine = require("core.engine.engine")
  local Context = require("core.state.context")
  require("core.nodes.init_scan")
  local Visit = require("core.nodes.visit")
  if mode == "cycle" then
    require("core.nodes.mode")
    require("core.nodes.s1")
    require("core.nodes.pb")
    require("core.nodes.s2") -- spread loop (T11 -> Reach -> Sel2); world methods still stubs
    require("core.nodes.req") -- MVP drone requests: Req -> VisitR -> rGrow -> rFetch -> EnqR, else Mode
  end
  local RobotWorld = require("mc.world.robot_world")

  -- STAGE 2 (an alveary pen, mc/setup2's sites file): an obstacle-aware Nav
  -- that reaches each alveary from its side (mc/stage2/runtime)
  -- OpenOS keeps package.loaded between programs (agentd): a re-deployed
  -- stage 2 module must load fresh (the nav instance with it)
  for k in pairs(package.loaded) do
    if k:match("^mc%.stage2%.") then package.loaded[k] = nil end
  end
  local Stage2 = require("mc.stage2.runtime")
  local stage2 = Stage2.peek()
  if stage2 then Stage2.installNav(stage2) end
  local L = require("bee_keeper_manager")
  local Nav = require("bee_keeper_nav")
  local config = require("bee_keeper_manager_config")

  -- same config resolution as legacy bee_keeper_manager_run, minus the
  -- interactive Setup.run prompt (sites come straight from the saved scan)
  local f = assert(io.open("/home/bee_keeper_sites.dat", "r"),
    "no bee_keeper_sites.dat -- run the legacy setup scan once first")
  local saved = serialization.unserialize(f:read("*a"))
  f:close()
  config.sites = L.loadSites(stage2 and Stage2.sites(saved) or saved.sites, config.siteOverrides)
  if stage2 then
    print(Stage2.configure(saved, config))
    -- the slot cache must wrap the REAL proxies before the remap captures
    -- their methods (else the remapped sucks/drops bypass its invalidation)
    require("mc.world.slot_cache").install(config.slotCache ~= false)
    -- the breeding code reaches housings "below"; at an alveary that is ahead
    require("mc.stage2.side_remap").install(component, robotLib, Nav)
  end
  config.storagePositions = config.storagePositions or saved.storagePositions
  config.bankStoragePositions = config.bankStoragePositions or saved.bankStoragePositions
  -- config.bankStore = N: the Nth saved storage chest is the BANK CHEST
  if not config.bankStoragePositions and config.bankStore and config.storagePositions then
    local pos = config.storagePositions[tonumber(config.bankStore)]
    if pos then config.bankStoragePositions = { { x = pos.x, z = pos.z } } end
  end
  config.storagePos = config.storagePos or saved.storagePos
  config.honeyStoragePos = config.honeyStoragePos or saved.honeyStoragePos
  config.trashPos = config.trashPos or saved.trashPos
  -- MVP chest roles picked at setup (legacy/bee_keeper_setup ROLE_KEYS) and
  -- the lamp lever it found; each {x,z} or nil. Used by mc/features/*.
  for _, k in ipairs({ "outputPos", "inputPos", "menuPos", "requestPos", "lampLeverPos" }) do
    config[k] = config[k] or saved[k]
  end
  config.workingSlots = L.resolveWorkingSlots(config)
  Out.configure({ debug = config.debug == true })
  print(string.format("sites=%d storages=%d honey=%s trash=%s",
    #config.sites, #(config.storagePositions or {}),
    tostring(config.honeyStoragePos and (config.honeyStoragePos.x .. "," .. config.honeyStoragePos.z)),
    tostring(config.trashPos and (config.trashPos.x .. "," .. config.trashPos.z))))

  -- Nav is pure dead reckoning from the charger, in the frame of the setup
  -- scan's facing (config.homeFacing, west in every pen). Never ASSUME the
  -- facing: a robot re-placed on its charger after a restart can face any
  -- way (2026-12-01: Watson started rotated and flew out of his pen).
  -- mc/world/orient probes the world facing (one step off the charger and
  -- back, geolyzer scans) and turns to the home facing; no charger below or
  -- an ambiguous probe -> refuse to start. config.orientProbe = false skips.
  if config.orientProbe ~= false then
    assert(component.isAvailable("geolyzer"), "startup: no geolyzer to check the facing with")
    local ok, why = require("mc.world.orient").faceHome(robotLib, component.geolyzer,
      require("sides"), config.homeFacing or "west")
    if not ok then
      pcall(function() require("computer").beep(200, 1) end)
      error("startup: " .. tostring(why) .. " -- put the robot back on its charger; not starting", 0)
    end
    print("[orient] " .. why)
  end
  Nav.setHome(nil)

  -- RE-ANCHOR at every charge (2026-12-01: Watson drifted mid-run, flew
  -- "home" to a cell with no charger and waited there forever). Home must
  -- be the charger: below him = charger means the position is exact again,
  -- so re-probe the facing and restart dead reckoning there. Not on the
  -- charger = lost: stop where he is (never fly on a broken frame).
  local function anchorAtHome()
    if not Nav.gotoHome() then return false, "nav: could not get home" end
    if config.orientProbe == false then return true, "no probe (config.orientProbe = false)" end
    -- what Nav believes (its facing 1 = the home facing, clockwise) vs what
    -- the probe finds: arriving home facing the last leg's way is normal,
    -- a MISMATCH is real rotation drift (diagnostic for the drift bug)
    local O = require("mc.world.orient")
    local homeW = O.BY_NAME[config.homeFacing or "west"]
    local believed = (homeW + (Nav.getFacing() - 1)) % 4
    local ok, why, found = O.faceHome(robotLib, component.geolyzer, require("sides"), config.homeFacing or "west")
    if not ok then return false, why end
    why = string.format("%s; nav believed %s -> %s", why, O.NAMES[believed],
      found == believed and "MATCH" or "DRIFT (rotated " .. ((found - believed) % 4) * 90 .. " deg)")
    Nav.setHome(nil)
    return true, why
  end

  if mode == "cycle" then
    -- Special conditions: legacy's hardware default BEEPS and BLOCKS the
    -- whole robot until poked. Unattended, that freezes every site, so
    -- defer the step instead (logged; the site just tries again next
    -- round). Pass "interactive" as a 3rd arg for legacy's beep-and-wait.
    -- Conditions the user ACCEPTED (set up in the world) count as met; see
    -- the acceptance prompt below and mc/traitmax_settings.lua.
    local TS = require("mc.traitmax_settings")
    local accepted = {}
    do
      local af = io.open("/home/mc_accepted.txt", "r")
      if af then
        for line in af:lines() do if line ~= "" then accepted[line] = true end end
        af:close()
      end
    end
    if args[3] ~= "interactive" then
      config.confirmCondition = function(conds, sub)
        if TS.allAccepted(conds, accepted) then
          print(string.format("[special condition] '%s': accepted by the user (%s)", tostring(sub),
            table.concat(conds, "; ")))
          return true
        end
        print(string.format("[special condition] deferring '%s': needs %s", tostring(sub),
          table.concat(conds, "; ")))
        return false
      end
    end
    -- Storage full: legacy beeps and waits for a poke (any signal, so in
    -- practice an inventory event ends the wait). The cycle-60 run hit it 12
    -- times while store 2 still had 60+ empty slots, so log WHICH cargo bees
    -- were refused (slot, label, size, or "slot empty") and carry on; the bees
    -- just stay in cargo for the next offload.
    if args[3] ~= "interactive" then
      config.onStorageFull = function(_, pending)
        local ic = component.inventory_controller
        local parts = {}
        for _, e in ipairs(pending or {}) do
          local st = ic.getStackInInternalSlot(e._slot)
          parts[#parts + 1] = st and string.format("s%d:%s x%d", e._slot, tostring(st.label), st.size or 0)
            or string.format("s%d:<slot empty>", e._slot)
        end
        print(string.format("[storage full] %d bee(s) refused by every store (kept in cargo): %s",
          #(pending or {}), table.concat(parts, ", ")))
      end
    end
    local g, gerr = L.loadMutationGraph(config)
    print("mutation graph: " .. (g and "loaded" or ("MISSING " .. tostring(gerr))))
    -- config.climbList = "plains": climb a FIXED list (mc/plains_targets.lua,
    -- tools/plains_targets.py) instead of the BFS frontier
    if config.climbList then
      local okL, list = pcall(require, "mc." .. config.climbList .. "_targets")
      config.climbListData = okL and list or nil
      print("climb list: " .. (okL and (config.climbList .. " (" .. #list.steps .. " steps, "
        .. #list.targets .. " targets)") or ("MISSING " .. tostring(list))))
    end
    -- Stage 1 is the apiary-only Imperial climb; Stage 2 alveary sites default
    -- to the full climb/spread policy unless the user explicitly overrides it.
    print(require("mc.stage").apply(config, stage2 ~= nil))
    local t, terr = L.loadTemplates(config)
    print("templates: " .. (t and "loaded" or ("MISSING " .. tostring(terr))))
    -- traitmax settings (config.traitmax): GT speed templates, the speed
    -- target and the preferred speed donor
    local gtChunk = loadfile("/home/bee_templates_gt.dat")
    print(TS.apply(config, require("bee_trait_config"), gtChunk and gtChunk() or nil))
    -- REQUIRED one-time acceptance: Machinist's mutation needs a running
    -- GT machine under the apiary (special-condition handling is basic
    -- for now: the user sets it up, the robot trusts it)
    local ts = TS.settings(config)
    if ts.prioritizeProduction and ts.speedDonor and ts.speedDonor:lower() == "machinist"
        and not accepted.gt_machine then
      print("")
      print("==== ACTION REQUIRED ====")
      print(TS.KNOWN.gt_machine.prompt)
      -- re-ask on an empty / unclear line (a stray Enter used to abort the run)
      local ok = false
      for attempt = 1, 3 do
        io.write("Type 'yes' once that is in place ('no' aborts; also: mc/accept): ")
        local answer = ((io.read() or ""):gsub("^%s+", ""):gsub("%s+$", "")):lower()
        print(string.format("  received: %q", answer))
        if answer == "yes" or answer == "y" then ok = true; break end
        if answer == "no" or answer == "n" then break end
      end
      if not ok then
        print("not accepted: aborting (run mc/accept, or set config.traitmax.prioritizeProduction = false)")
        error("special condition not accepted by the user", 0)
      end
      local af = io.open("/home/mc_accepted.txt", "a")
      if af then af:write("gt_machine\n"); af:close() end
      accepted.gt_machine = true
      print("accepted: saved to /home/mc_accepted.txt (delete that file to be asked again)")
    end
  end

  -- Watson's transvector dislocator (foundation/dislocator.lua): present when
  -- /home/foundation/dislocate_config.lua is. Foundation mutations then run
  -- only at the apiary on the dislocator's cell, with the block swapped in
  -- right before the load.
  local foundation
  -- STAGE 1 (mc/stage.lua) never uses it: foundation mutations are past it
  if mode == "cycle" and require("mc.stage").useFoundation(config)
      and require("filesystem").exists("/home/foundation/dislocate_config.lua")
      and component.isAvailable("geolyzer") then
    local D = require("foundation.dislocator")
    local dcfg = D.config()
    foundation = {
      cfg = dcfg, core = require("foundation.dislocator_core"), site = D.siteOf(dcfg),
      ensure = function(key)
        if D.current() == key then return true, "already" end
        if not Nav.gotoHome() then return false, "nav: could not get home" end
        local ops = D.new(dcfg, { robot = robotLib, geo = component.geolyzer, sides = require("sides"),
                                  facing = D.worldFacing(dcfg, Nav.getFacing()) })
        return ops.ensure(key)
      end,
    }
    print(string.format("foundation: dislocator %s, apiary site (%d,%d), now %s", table.concat(dcfg.dislocator, " "),
      foundation.site.x, foundation.site.z, tostring(D.current() or "unknown")))
  end
  -- an ALVEARY pen (stage 2 sites file): every specialty alveary with a
  -- dislocator rig is a foundation site (mc/stage2/foundation2; user
  -- 2026-12-02 "Is transvector dislocation working?" -> "build it")
  if mode == "cycle" and not foundation and stage2 and component.isAvailable("geolyzer") then
    local F2 = require("mc.stage2.foundation2")
    local f2 = F2.new(saved, { nav = Nav, robot = robotLib, geo = component.geolyzer,
      sides = require("sides"), ic = component.inventory_controller })
    local ids = {}
    for id in pairs(f2.rigs) do ids[#ids + 1] = id end
    table.sort(ids)
    if #ids > 0 then
      foundation = f2.forWorld()
      local st = f2.load()
      local parts = {}
      for _, id in ipairs(ids) do parts[#parts + 1] = "alv" .. id .. "=" .. tostring(st.under[id] or "filler") end
      print("foundation: alveary dislocator rigs " .. table.concat(parts, ", "))
    end
  end

  local world = RobotWorld.new({
    foundation = foundation,
    legacy = L, nav = Nav, config = config,
    ic = component.inventory_controller, robotLib = robotLib,
    beekeeper = component.beekeeper, sides = require("sides"),
    traitmax = require("bee_traitmax"), traitCfg = require("bee_trait_config"),
    storageCache = useCache,
    breeding = require("bee_breeding"),
  })
  print("storage: " .. (useCache and "slot cache (mc/world/storage_cache)" or "legacy calls (nocache)"))
  local ctx = Context.new(world, { config = { chargeThreshold = config.chargeThreshold } })

  -- MVP features (mc/features.lua): each session's code hooks in here
  local Notices, Cmds = require("mc.notices"), require("mc.user_cmds")
  local Features = require("mc.features")
  local features = Features.load(config)
  local stopWhy
  local fx = { config = config, world = world, ctx = ctx, nav = Nav, robot = robotLib,
    component = component, sides = require("sides"), out = Out,
    notices = Notices.load(), cmds = Cmds.load(),
    requestStop = function(why) stopWhy = why or "requested" end }
  for _, e in ipairs(features) do
    if e.broken then print("[features] " .. e.name .. " failed to load: " .. e.broken) end
  end
  local function runHook(hook, ...)
    fx.notices, fx.cmds = Notices.load(), Cmds.load()
    for _, err in ipairs(Features.call(features, hook, fx, ...)) do print("[features] " .. err) end
    -- never let a save (out of memory, full disk) kill the run
    local okS1, r1, w1 = pcall(Notices.save, fx.notices)
    local okS2, r2, w2 = pcall(Cmds.save, fx.cmds)
    if not (okS1 and r1) then print("[features] notices not saved: " .. tostring(okS1 and w1 or r1)) end
    if not (okS2 and r2) then print("[features] commands not saved: " .. tostring(okS2 and w2 or r2)) end
  end
  runHook("startup")

  Engine.onStep = function(r)
    print(string.format("[step] %s -> %s : %s",
      table.concat(r.path, ">"), tostring(r.next), tostring(r.status)))
  end

  -- Start -> Scan -> Init (Init's own "next" is Cycle, which is not run yet)
  local name = "Start"
  while name and name ~= "Cycle" do
    name = Engine.step(ctx, name).next
  end
  do
    local computer = require("computer")
    os.sleep(0)
    print(string.format("[mem] after scan: free %d KiB of %d", computer.freeMemory() // 1024,
      computer.totalMemory() // 1024))
  end

  if mode == "cycle" then
    -- the Mode descent for one site, to its first rest (Enq1/Chk1 or a
    -- decision leaf). Fresh per-site decision state each time, like
    -- legacy's per-site runGenebankSchedule call.
    local SITE_KEYS = { "currentJob", "currentJobSpec", "currentJobDirection",
                        "currentClimbTarget", "climbSteps", "s1BaseJob", "parentsReady",
                        "donorsBanked", "pb", "pbGrowSpecies", "pbPrincess", "pbBlocked", "s1",
                        "currentSpreadTarget", "combinePool", "combinePoolFull", "combineOpts",
                        "workingTrait", "workingIndex", "combineStage", "imprintPrincess",
                        "imprintDrone", "imprintSeedX", "spreadIdle", "fetchRefusal" }
    local function clearSiteState()
      for _, k in ipairs(SITE_KEYS) do ctx.state[k] = nil end
    end
    -- TIME WASTERS (user 2026-12-02, Kenny: "visiting a bunch of alvearies it
    -- knows has nothing, and lingering at them doing nothing"):
    --  * a housing whose queen is working: harvest, then on to the next one
    --    (no census / climb plan / parent fetch for a load that can't happen)
    --  * a housing left EMPTY last time, with nothing changed since (same
    --    cargo contents = same bees anywhere: storage only changes through
    --    the cargo), is not even flown to; every IDLE_RECHECK rounds anyway
    local IDLE_RECHECK = config.idleRecheckRounds or 10
    ctx.state.idleSites = ctx.state.idleSites or {}
    local curRound = 0
    local function siteKey(site) return site.name or (site.x .. ":" .. site.z) end
    local function stamp()
      RobotWorld.readCargo(ctx) -- slot cache: free unless something moved
      return ctx.state.cargoGen or 0
    end
    local function descend(site)
      ctx.state.currentSite = site
      clearSiteState()
      local key = siteKey(site)
      local idle = ctx.state.idleSites[key]
      if idle and idle.gen == stamp() and curRound - idle.round < IDLE_RECHECK then
        print(string.format("[skip] %s: empty, nothing changed since round %d", key, idle.round))
        return
      end
      ctx.state.idleSites[key] = nil
      ctx.state.loadedHere = nil
      local an = world.analyzePending(ctx)
      if an then print("[analyze] " .. an) end
      -- NO EXPECTED OUTPUT, NO FLIGHT (user 2026-12-02: "shouldn't visit
      -- unless there is an expected output"): a housing found empty with
      -- nothing loaded since has nothing to harvest. Plan for it from here;
      -- only an actual load flies there (enqueue navigates itself).
      local known = RobotWorld.knownEmpty(ctx, site)
      if known then
        print(string.format("[visit] %s: empty since round %s, not flown to", key, tostring(known.round)))
        ctx.state.visitedSite = key
      else
        -- visit first (harvest + analyze), then look at the queen slot
        ctx.state.visitedSite = nil
        Visit.runToRest(ctx, "ex")
        ctx.state.visitedSite = key
        -- the queen slot as seen on this visit (envcheck's stuck-queen check
        -- reads it at the round end instead of flying round every housing)
        ctx.state.seenQueen = ctx.state.seenQueen or {}
        do
          local okQ, q = pcall(world.ic.getStackInSlot, world.sides.down, 1)
          -- her tolerance alleles too: the stuck-queen check judges a hybrid
          -- by her own genes (Kenny 2026-12-02: a Normal-only hybrid queen in
          -- the Warm/Damp alveary passed on her species template)
          if okQ then
            local a = q and type(q.individual) == "table" and q.individual.active
            ctx.state.seenQueen[key] = q and { label = q.label, individual = type(a) == "table" and {
              isAnalyzed = q.individual.isAnalyzed,
              active = { temperatureTolerance = a.temperatureTolerance, humidityTolerance = a.humidityTolerance } }
              or nil } or false
          end
        end
        local busy = world.apiaryBusy and world.apiaryBusy(ctx)
        if busy then
          print("[visit] " .. tostring(busy))
          ctx.state.visitedSite = nil
          return
        end
      end
      -- a job whose princess this housing's climate refuses (known before
      -- any trip) puts its step off here for the round: plan again, so the
      -- next step / lookahead / bank stack gets the housing instead of idling
      local replans = 0
      repeat
        ctx.state.replanHere = nil
        local n, name = 0, "Req"
        while name and n < 40 do
          local r = Engine.step(ctx, name)
          n = n + 1
          -- Enq1 is the act of this descent (load, or an honest refusal);
          -- Chk1/Bank only matter once a donor is banked, which T7 already
          -- accounts for on the next round
          if r.node == "Enq1" or r.node == "Enq2" or r.node == "Enq3" or r.node == "EnqR" or r.node == "Cross2" then break end
          name = r.next
        end
        local again = ctx.state.replanHere and replans < 12
        if again then
          replans = replans + 1
          print(string.format("[replan] %s: %s, planning again", key, tostring(ctx.state.fetchRefusal or "climate")))
          clearSiteState()
        end
      until not again
      -- [s1-diag]: when the scheduler concedes, dump exactly what it saw
      -- (plan steps + P/D/V/W per species in them), like legacy's sched-diag
      local job, s1 = ctx.state.currentJob, ctx.state.s1
      if job and job.type == "blocked" and s1 and not tostring(job.need):find("^idle") then
        local seen, parts, steps = {}, {}, {}
        for _, st in ipairs(s1.steps or {}) do
          steps[#steps + 1] = string.format("%s=%sx%s", st.result, st.princess, st.drone)
          seen[st.result], seen[st.princess], seen[st.drone] = true, true, true
        end
        for sp in pairs(seen) do
          local b = (s1.banks or {})[sp] or {}
          parts[#parts + 1] = string.format("%s{P=%d D=%d V=%d W=%d}", sp, b.purePrincesses or 0,
            b.pureDrones or 0, (s1.convertible or {})[sp] or 0, (s1.convertibleDrones or {})[sp] or 0)
        end
        table.sort(parts)
        local pend = {}
        for s, sp in pairs(ctx.state.pendingGrowQueens or {}) do pend[#pend + 1] = s .. ":" .. sp end
        print(string.format("[s1-diag] %s target=%s steps={%s} census: %s pendingGrow={%s}",
          tostring(site.name), tostring(s1.target), table.concat(steps, ", "),
          table.concat(parts, " "), table.concat(pend, ",")))
      end
      ctx.state.visitedSite = nil
      -- nothing went in (no claim = no load this descent): remember it idle
      -- until the cargo changes, and EMPTY (no flight) until a load. No
      -- apiaryBusy here: it flew back from storage just to look.
      if ctx.state.loadedHere ~= key and not (ctx.state.siteJobs and ctx.state.siteJobs[key]) then
        ctx.state.idleSites[key] = { gen = stamp(), round = curRound }
        RobotWorld.markEmpty(ctx, site, curRound)
      end
      -- free the per-visit state now (the S2 pool alone is ~190 genome
      -- tables; kept alive until the next visit it ran the round-end purge
      -- out of RAM)
      clearSiteState()
    end
    local os_ = require("os")
    -- [memtrace] checkpoints (find what eats the 2 MB between rounds)
    -- min over a few yields: the incremental GC finishes a cycle across
    -- them, so the reading approaches the LIVE set (one yield read mostly
    -- uncollected garbage: 4 KiB "free" one moment, 146 KiB the next)
    local function memMark(tag)
      local computer = require("computer")
      local best = 0
      for _ = 1, 6 do os_.sleep(0.05); best = math.max(best, computer.freeMemory()) end
      print(string.format("[memtrace] %s: %d KiB free", tag, best // 1024))
    end
    -- bank report: /home/bank_report.txt (full, overwritten) + a [bank]
    -- summary line in mc_run.log, every round and at the end
    writeBankReport = function()
      os.sleep(0) -- yield first so OC can collect this round's garbage
      local free = require("computer").freeMemory()
      if free < 250 * 1024 then
        -- a nice-to-have: never risk the run for it (Billy has 2 MB)
        print(string.format("[bank] report skipped this round (low memory: %d KiB free)", free // 1024))
        return
      end
      local f = io.open("/home/bank_report.txt", "w")
      if not f then return end
      local ok, _, summary = pcall(RobotWorld.bankReport, ctx, function(l) f:write(l, "\n") end)
      f:close()
      if not ok then print("[bank] report failed: " .. tostring(_)); return end
      print(summary)
    end
    for round = 1, rounds do
      Out.say("== round %d/%d", round, rounds)
      curRound = round
      ctx.state.failedThisRound = nil
      ctx.state.princessTakenThisRound = nil
      ctx.state.siteSkip = nil
      for _, site in ipairs(Nav.orderByProximity(config.sites)) do
        print(string.format("-- %s (%d,%d) mode=%s", tostring(site.name), site.x, site.z,
          tostring(site.mode)))
        descend(site)
        memMark("after " .. tostring(site.name))
      end
      do local an = world.analyzePending(ctx); if an then print("[analyze] " .. an) end end
      print("[cycle] " .. world.consolidateCargo(ctx))
      memMark("after consolidate")
      if config.trashCombs then print("[cycle] " .. world.trashCombs(ctx)) end
      if config.discardJunkDrones then
        print("[cycle] " .. world.discardSurplus(ctx))
        memMark("after discard")
        print("[cycle] " .. world.purgeStorage(ctx))
        memMark("after purge")
      end
      print("[cycle] " .. world.syncBankChest(ctx))
      memMark("after bank sync")
      do
        local computer = require("computer")
        os_.sleep(0)
        print(string.format("[mem] free %d KiB of %d", computer.freeMemory() // 1024, computer.totalMemory() // 1024))
      end
      writeBankReport()
      runHook("roundEnd", round)
      if world.needCharge(ctx) and not config.reanchorOnCharge then
        -- user rule (2026-12-01): the re-anchor stays Watson-only unless the
        -- drift shows up elsewhere -> config.reanchorOnCharge (his config)
        print("[cycle] " .. world.chargeAtHome(ctx))
      elseif world.needCharge(ctx) then
        local ok, why = anchorAtHome()
        if not ok then
          LOST = true
          pcall(function() require("computer").beep(200, 1) end)
          error("LOST: went home to charge, " .. tostring(why) .. " -- stopped where he is", 0)
        end
        print("[cycle] re-anchored on the charger: " .. why)
        print("[cycle] " .. world.chargeAtHome(ctx))
      end
      -- STOP between rounds: create /home/mc_stop (e.g. from the host) to end
      -- the run cleanly after this round; the file is removed
      local fs = require("filesystem")
      if fs.exists("/home/mc_stop") then
        fs.remove("/home/mc_stop")
        Out.say("[cycle] mc_stop found: stopping after round %d/%d", round, rounds)
        break
      end
      if stopWhy then
        Out.say("stopping after round %d (%s)", round, stopWhy)
        break
      end
      if round < rounds then os_.sleep(5) end
    end
  else
    -- probe: one VISIT per site (what Visit1/Visit2 do inside S1/S2)
    for _, site in ipairs(config.sites) do
      ctx.state.currentSite = site
      print(string.format("-- VISIT %s (%d,%d) mode=%s", tostring(site.name), site.x, site.z,
        tostring(site.mode)))
      Visit.runToRest(ctx, "ex")
    end
  end

  if writeBankReport then writeBankReport() end
  runHook("runEnd")
  local ok, reason = Nav.gotoHome()
  Out.say("returned home: " .. tostring(ok) .. " " .. tostring(reason or ""))
  -- Nav.gotoHome restores position but NOT facing, and the next run's
  -- Nav.setHome assumes the startup facing (internal 1). Turn back so a
  -- restart without re-placing the robot keeps dead reckoning valid.
  local delta = (1 - Nav.getFacing()) % 4
  if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
  print("restored startup facing (" .. delta .. " turn(s))")

  -- end-of-run summary (kept small: no full genomes)
  local cargo = {}
  for slot, st in pairs(ctx.state.cargo or {}) do
    local sp = st.individual and st.individual.displayName or st.label
    cargo[#cargo + 1] = string.format("s%d:%s x%d", slot, tostring(sp), st.size or 0)
  end
  table.sort(cargo)
  local summary = {
    cargoSize = ctx.state.cargoSize, honeyCount = ctx.state.honeyCount,
    cargo = cargo, storageCensus = ctx.state.storage and ctx.state.storage.census,
    apiaries = ctx.state.apiaries, mcCalls = ctx.state.mcCalls, mcTodo = ctx.state.mcTodo,
    slotQueries = world.stats.slotQueries,
  }
  local out = io.open("/home/mc_state.txt", "w")
  out:write(serialization.serialize(summary))
  out:close()
  print("mc_state.txt written; " .. #cargo .. " cargo stacks")
  local st = RobotWorld._storage(ctx)
  if st then
    local s = st.stats
    print(string.format("[storage-cache] chest reads=%d drops=%d sucks=%d refusedMerges=%d mismatches=%d rescans=%d",
      s.reads, s.drops, s.sucks, s.refusedMerges, s.mismatches, s.rescans))
  end
end

local ok, err = xpcall(main, debug.traceback)
if not ok then
  Out.say("mc/run FAILED: " .. tostring(err):match("^[^\n]*"))
  print(tostring(err))
  -- never strand the robot: Nav (dead reckoning) is still loaded, so fly
  -- home and restore the startup facing, or the next run's Nav.setHome
  -- would start from the wrong place (tools/world/gohome.lua does the same
  -- by hand)
  local Nav = package.loaded["bee_keeper_nav"]
  if LOST then
    Out.say("failsafe: robot is LOST (not on the charger at home): not moving it")
  elseif Nav then
    local hok, hres = pcall(Nav.gotoHome)
    Out.say("failsafe: returned home: " .. tostring(hok and hres))
    if hok and hres then
      local robotLib = require("robot")
      local delta = (1 - Nav.getFacing()) % 4
      if delta == 3 then robotLib.turnLeft() else for _ = 1, delta do robotLib.turnRight() end end
      print("failsafe: restored startup facing (" .. delta .. " turn(s))")
    end
  end
end
-- stage 2's down->front wrappers are globals: never leave them installed
pcall(function() require("mc.stage2.side_remap").restore(require("component"), require("robot")) end)
if logFile then logFile:close() end
-- OC globals outlive the program: give the shell its own print back
_G.print = realPrint
