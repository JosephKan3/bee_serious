--[[
  mc/stage2/layout_scan.lua -- the STAGE 2 (alveary pen) setup scan (user,
  2026-12-02). mc/setup2.lua is the command; the rules live in
  mc/stage2/layout_core.lua (frame + drawing in its header).

  1. SWEEP the box at the flight layer, reading the block below every cell:
     chests / drawers ask for their role (the same keys as mc/setup: h honey,
     p products, s free bee storage, b bee bank, o output, i input, m menu,
     r request), the redstone lamp and its lever are remembered, and every
     other block is kept with its name (the mutation-block stock; stone is
     filler) so later code can react to whatever is there.
  2. BUMP: a step that hits a block asks the geolyzer what it is. An alveary
     block starts a TRACE: the robot circles the alveary (right hand on it)
     until it is back where it started; the footprint is the box of the
     alveary blocks it touched. Other blocks are just marked as obstacles
     and the path is re-planned around them.
  3. TYPE: at every alveary the robot rises 1 next to it (the flight layer
     only touches ExtraBees stimulators), checks it reaches the alveary's
     inventory, beeps and asks the user which kind it is
     (p pure breeder, c icy/cold, h hot/arid/nether, w warm/damp) -- unless
     the last stage 2 scan already answered for that footprint. The robot
     does not walk round reading the climate blocks (user 2026-12-02: "just
     prompt the user").
  4. RIG: behind every alveary it drops 2 below the flight layer into Air1,
     looks for the transvector dislocator, steps right into Air2 and looks
     for the lever.

  hw = { robot = OC robot library, geo = geolyzer, ic = inventory_controller,
         sides = sides, beep = function(freq, secs), energy = function() 0..1,
         readLine = function() -> string, print = print, sleep = os.sleep }
--]]
local C = require("mc.stage2.layout_core")

local M = {}

function M.new(hw, opts)
  opts = opts or {}
  local R, S = hw.robot, hw.sides
  local say = hw.print or print
  local sleep = hw.sleep or function() end
  local o = {
    box = opts.box, pos = { x = 0, z = 0, dy = 0, dir = 0 },
    blocked = {},       -- flight-layer obstacles: key -> block name
    alvearies = {}, roles = {}, stock = {}, fillers = {}, levers = {},
    skipped = {}, log = {},
  }

  local function note(fmt, ...)
    local line = string.format(fmt, ...)
    o.log[#o.log + 1] = line
    say(line)
  end
  o.note = note

  local function isBlocked(x, z)
    if o.blocked[C.key(x, z)] then return true end
    for _, a in ipairs(o.alvearies) do if C.inFootprint(a.fp, x, z) then return true end end
    return false
  end
  o.isBlocked = isBlocked

  -- ---------------------------------------------------------- movement
  local function turnTo(d)
    local delta = (d - o.pos.dir) % 4
    if delta == 3 then R.turnLeft()
    else for _ = 1, delta do R.turnRight() end end
    o.pos.dir = d
  end
  o.turnTo = turnTo

  -- what is in front: nil = free, else the block name ("entity" for a mob or
  -- a player that stays in the way)
  local function probe(side)
    side = side or S.front
    for _ = 1, 4 do
      local det = side == S.front and R.detect or side == S.up and R.detectUp or R.detectDown
      local hit, kind = det()
      if not hit then return nil end
      if kind ~= "entity" then
        local a = hw.geo.analyze(side)
        return (a and a.name) or tostring(kind), a and a.metadata
      end
      sleep(1)
    end
    return "entity"
  end
  o.probe = probe

  local function forward()
    for _ = 1, 4 do
      if R.forward() then
        o.pos.x, o.pos.z = C.step(o.pos.x, o.pos.z, o.pos.dir)
        return true
      end
      local name = probe(S.front)
      if name and name ~= "entity" then return false, name end
      sleep(1)
    end
    return false, "entity"
  end

  local function vertical(up)
    for _ = 1, 4 do
      if (up and R.up or R.down)() then
        o.pos.dy = o.pos.dy + (up and 1 or -1)
        return true
      end
      local name = probe(up and S.up or S.down)
      if name and name ~= "entity" then return false, name end
      sleep(1)
    end
    return false, "entity"
  end
  o.up = function() return vertical(true) end
  o.down = function() return vertical(false) end

  local function toFlightLayer()
    while o.pos.dy > 0 do if not o.down() then return false end end
    while o.pos.dy < 0 do if not o.up() then return false end end
    return true
  end
  o.toFlightLayer = toFlightLayer

  -- ---------------------------------------------------------- alveary trace
  local function inKnownAlveary(x, z)
    for _, a in ipairs(o.alvearies) do if C.inFootprint(a.fp, x, z) then return a end end
  end

  -- the robot faces an alveary block at (ax, az): circle it, right hand on it
  function o.trace(ax, az, name)
    local cells, seen = { { ax, az } }, { [C.key(ax, az)] = true }
    local function record(x, z, n)
      o.blocked[C.key(x, z)] = n
      if C.isAlveary(n) and not seen[C.key(x, z)] then
        seen[C.key(x, z)] = true; cells[#cells + 1] = { x, z }
      end
    end
    o.blocked[C.key(ax, az)] = name
    local sx, sz = o.pos.x, o.pos.z
    note("bump: %s at (%d,%d) -- circling the alveary", tostring(name), ax, az)
    turnTo((o.pos.dir + 3) % 4)
    local moves, ok = 0, false
    for _ = 1, 120 do
      -- right hand: is the cell on the right still part of the wall?
      local rd = (o.pos.dir + 1) % 4
      local rx, rz = C.step(o.pos.x, o.pos.z, rd)
      local rightWall = not C.inBox(o.box, rx, rz) or o.blocked[C.key(rx, rz)]
      if not rightWall then
        turnTo(rd)
        local n = probe(S.front)
        if n then record(rx, rz, n); rightWall = true; turnTo((rd + 3) % 4) end
      end
      if not rightWall then
        -- the wall turned away: follow it round the corner
        local okF, n = forward()
        if not okF then record(rx, rz, n) else moves = moves + 1 end
      else
        local fx, fz = C.step(o.pos.x, o.pos.z, o.pos.dir)
        if not C.inBox(o.box, fx, fz) or o.blocked[C.key(fx, fz)] then
          turnTo((o.pos.dir + 3) % 4)
        else
          local okF, n = forward()
          if okF then moves = moves + 1
          else record(fx, fz, n); turnTo((o.pos.dir + 3) % 4) end
        end
      end
      if moves > 0 and o.pos.x == sx and o.pos.z == sz then ok = true; break end
    end
    local fp = C.footprint(cells)
    local a = { id = #o.alvearies + 1, fp = fp, cells = #cells, closed = ok }
    o.alvearies[#o.alvearies + 1] = a
    note("alveary %d: x %d..%d, z %d..%d (%dx%d, %d blocks touched%s)", a.id, fp.minX, fp.maxX,
      fp.minZ, fp.maxZ, fp.w, fp.d, #cells, ok and "" or ", trace did NOT close")
    if fp.w ~= 3 or fp.d ~= 3 then note("  WARNING: an alveary is 3x3; check this one") end
    return a
  end

  -- ---------------------------------------------------------- go to a cell
  -- flight layer only. Re-plans around every bump (tracing new alvearies).
  function o.go(tx, tz)
    if not toFlightLayer() then return false, "cannot reach the flight layer" end
    local tmp = {}
    for _ = 1, 40 do
      if isBlocked(tx, tz) then return false, "target blocked" end
      local p = C.path(o.box, o.pos.x, o.pos.z, tx, tz, function(x, z)
        return isBlocked(x, z) or tmp[C.key(x, z)] end)
      if not p then return false, "no path" end
      if #p == 0 then return true end
      local bumped = false
      for _, c in ipairs(p) do
        turnTo(C.dirTo(o.pos.x, o.pos.z, c[1], c[2]))
        local okF, name = forward()
        if not okF then
          bumped = true
          if name == "entity" then tmp[C.key(c[1], c[2])] = true
          elseif C.isAlveary(name) and not inKnownAlveary(c[1], c[2]) then o.trace(c[1], c[2], name)
          else o.blocked[C.key(c[1], c[2])] = name end
          break
        end
        if hw.onStep then hw.onStep(o) end
      end
      if not bumped then return true end
    end
    return false, "gave up re-planning"
  end

  function o.home()
    local ok, why = o.go(0, 0)
    turnTo(0)
    return ok, why
  end

  function o.chargeIfLow()
    if not hw.energy or hw.energy() >= (opts.chargeAt or 0.3) then return end
    note("energy %.0f%%: charging", hw.energy() * 100)
    o.home()
    for _ = 1, 600 do
      if hw.energy() >= 0.95 then break end
      sleep(2)
    end
  end

  -- ---------------------------------------------------------- prompts
  local function ask(question)
    if hw.beep then
      for _ = 1, 3 do hw.beep(1000, 0.2); sleep(0.15) end
    end
    say(question)
    local line = hw.readLine and hw.readLine() or ""
    o.log[#o.log + 1] = "  > " .. tostring(line)
    return line
  end
  o.ask = ask

  -- ---------------------------------------------------------- 1. sweep
  function o.sweep(Setup, config)
    local cells = C.sweepOrder(o.box)
    note("sweep: %d cells", #cells)
    for i, cell in ipairs(cells) do
      local x, z = cell[1], cell[2]
      if not isBlocked(x, z) then
        o.chargeIfLow()
        local ok, why = o.go(x, z)
        if ok then o.readBelow(Setup, config)
        elseif not isBlocked(x, z) then o.skipped[#o.skipped + 1] = { x, z, why } end
      end
      if i % 25 == 0 then
        note("swept %d/%d: %d alvearies, %d chests, %d stock blocks", i, #cells,
          #o.alvearies, #o.roles, #o.stock)
      end
    end
  end

  function o.readBelow(Setup, config)
    local x, z = o.pos.x, o.pos.z
    local a = hw.geo.analyze(S.down) or {}
    local name, meta = a.name, a.metadata
    local okS, size = pcall(hw.ic.getInventorySize, S.down)
    size = okS and size or nil
    local cls = C.classifyBelow(name, size)
    if cls == "inventory" then
      local okN, invName = pcall(hw.ic.getInventoryName, S.down)
      invName = okN and invName or nil
      local guess = (Setup and Setup.classifyBlock(config or {}, name, invName, size)) or "storage"
      if guess == "apiary" or guess == "trash" or guess == "lever" then guess = "storage" end
      -- only ask when required: the last scan's answer for this spot, or a
      -- drawer / barrel (honey) while no honey store is known yet
      local role, how = C.prevRole(opts.prev, x, z), "kept from the last scan"
      if not role and guess == "honey" then
        local have = false
        for _, r in ipairs(o.roles) do if r.role == "honey" then have = true end end
        if not have then role, how = "honey", "a drawer: the honey store" end
      end
      if role then
        o.roles[#o.roles + 1] = { x = x, z = z, role = role, name = name, size = size }
        note("  chest (%d,%d) = %s (%s)", x, z, role, how)
        return cls, name
      end
      repeat
        role = C.parseRole(
          ask(string.format("Chest at (%d,%d): %s [%s, %d slots], guess %s.\n" ..
            "  Role? h=honey p=products s=free bee storage b=bee bank o=output i=input m=menu r=request (Enter = guess): ",
            x, z, tostring(invName or name), tostring(name), size, guess)), guess)
      until role
      o.roles[#o.roles + 1] = { x = x, z = z, role = role, name = name, size = size }
      note("  chest (%d,%d) = %s", x, z, role)
    elseif cls == "trash" then
      o.trash = o.trash or { x = x, z = z }
      note("  trash can (%d,%d)", x, z)
    elseif cls == "lever" then
      o.levers[#o.levers + 1] = { x = x, z = z, dy = -1 }
      o.lampLever = o.lampLever or { x = x, z = z }
    elseif cls == "lamp" then
      o.lamp = o.lamp or { x = x, z = z, dy = -1 }
    elseif cls == "stock" then
      o.stock[#o.stock + 1] = { x = x, z = z, dy = -1, name = name, meta = meta }
    elseif cls == "filler" then
      o.fillers[#o.fillers + 1] = { x = x, z = z, dy = -1, name = name }
    end
    return cls, name
  end

  -- ---------------------------------------------------------- 3. type
  function o.typeAlvearies()
    for _, a in ipairs(o.alvearies) do
      o.chargeIfLow()
      local where
      for _, c in ipairs(C.accessCells(a.fp)) do
        if C.inBox(o.box, c[1], c[2]) and not isBlocked(c[1], c[2]) and o.go(c[1], c[2]) then
          where = where or { x = c[1], z = c[2] }
          if o.up() then
            turnTo(c[3])
            local okS, size = pcall(hw.ic.getInventorySize, S.front)
            local an = hw.geo.analyze(S.front) or {}
            if okS and size and size > 0 then
              a.access = { x = c[1], z = c[2], dy = 1, dir = c[3], slots = size, name = an.name }
              break
            end
            note("  alveary %d: no inventory from (%d,%d)+1 facing %d (%s)", a.id, c[1], c[2], c[3], tostring(an.name))
          end
          toFlightLayer()
        end
      end
      if not a.access and where then o.go(where.x, where.z) end
      local prevT = C.prevType(opts.prev, a.fp)
      local t, how
      if prevT then t, how = prevT, "kept from the last scan"
      else
        repeat
          t = C.parseType(ask(string.format(
            "Alveary %d (x %d..%d, z %d..%d)%s: which kind is it?\n" ..
            "  p=pure breeder c=icy/cold h=hot/arid/nether w=warm/damp (Enter = pure breeder): ",
            a.id, a.fp.minX, a.fp.maxX, a.fp.minZ, a.fp.maxZ,
            a.access and "" or " [NO inventory access found]")))
        until t
        how = "answered"
      end
      a.type, a.typeSource = t, how
      note("  alveary %d = %s [%s]%s", a.id, C.TYPE_LABEL[t], how, a.access and
        string.format(", inventory from (%d,%d)+1 facing %d (%d slots)", a.access.x, a.access.z, a.access.dir, a.access.slots) or "")
      toFlightLayer()
    end
  end

  -- ---------------------------------------------------------- 4. rig
  function o.findRigs()
    for _, a in ipairs(o.alvearies) do
      o.chargeIfLow()
      local rig = C.backRig(a.fp)
      a.rig = { expected = rig }
      local a1 = rig.air1
      local reached = C.inBox(o.box, a1.x, a1.z) and not isBlocked(a1.x, a1.z) and o.go(a1.x, a1.z)
      if reached then
        local depth = 0
        while o.pos.dy > -2 and o.down() do depth = depth + 1 end
        if o.pos.dy == -2 then
          turnTo(2)
          local n = probe(S.front)
          if C.isDislocator(n) then a.dislocator = rig.dislocator; a.air1 = rig.air1 end
          -- Air2: one step to the right (seen from behind = -x)
          turnTo(3)
          local okF = forward()
          if okF then
            turnTo(2)
            local l = probe(S.front)
            if C.isLever(l) then a.lever = rig.lever; a.air2 = rig.air2 end
            if not a.dislocator and C.isDislocator(l) then a.dislocatorAt = rig.lever end
          end
        end
        if not toFlightLayer() and o.pos.x ~= a1.x then
          -- Air2's column is capped: step back into Air1's (the way down)
          turnTo(1)
          forward()
          toFlightLayer()
        end
      end
      if a.dislocator and a.lever then
        a.foundation = rig.foundation
        note("  alveary %d (%s): dislocator (%d,%d,%d) + lever (%d,%d,%d) found", a.id,
          tostring(a.type), a.dislocator.x, a.dislocator.z, a.dislocator.dy, a.lever.x, a.lever.z, a.lever.dy)
      elseif a.type and a.type ~= "pure" then
        note("  WARNING alveary %d (%s): dislocator %s, lever %s (expected behind it, 2 below%s)", a.id,
          a.type, a.dislocator and "found" or "MISSING", a.lever and "found" or "MISSING",
          reached and "" or "; Air1 unreachable")
      else
        note("  alveary %d (%s): no dislocator rig (fine for a pure breeder)", a.id, tostring(a.type))
      end
    end
  end

  function o.result()
    local list = {}
    for k, n in pairs(o.blocked) do
      local x, z = k:match("^(-?%d+),(-?%d+)")
      list[#list + 1] = { x = tonumber(x), z = tonumber(z), name = n }
    end
    table.sort(list, function(p, q) return p.x < q.x or (p.x == q.x and p.z < q.z) end)
    return { box = o.box, alvearies = o.alvearies, roles = o.roles, stock = o.stock,
      fillers = o.fillers, lamp = o.lamp, lampLever = o.lampLever, trash = o.trash, blockedList = list,
      skipped = o.skipped }
  end

  return o
end

-- the whole setup: sweep, type, rig, home. Returns the saved table.
function M.run(hw, opts, Setup, config)
  local o = M.new(hw, opts)
  o.note("stage 2 setup: box x %d..%d, z %d..%d (x = right, z = forward of the charger)",
    opts.box.minX, opts.box.maxX, opts.box.minZ, opts.box.maxZ)
  o.sweep(Setup, config)
  o.note("sweep done: %d alvearies, %d chests, %d stock blocks, %d fillers, lamp %s, lamp lever %s",
    #o.alvearies, #o.roles, #o.stock, #o.fillers, o.lamp and "found" or "not found",
    o.lampLever and "found" or "not found")
  o.typeAlvearies()
  o.findRigs()
  o.home()
  local saved = C.buildSaved(o.result())
  return saved, o
end

return M
