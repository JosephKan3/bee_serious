--[[
  mc/features.lua -- SHARED CONTRACT (MVP, 2026-12-01). Owner: coordinator.

  mc/run calls the MVP features through these hooks, so each feature lives in
  ONE file its session owns and nobody edits mc/run.lua's round loop:
    mc/features/ui.lua        UI, debug-only diagnostics, clean/dirty restart,
                              lamp + lever, honey chest        (session: UI)
    mc/features/envcheck.lua  unbreedable-mutation detection -> output chest,
                              input chest scan             (session: envcheck)
    mc/features/requests.lua  menu + request chests, drone orders (coordinator)

  A feature module returns a table with any of these (all optional):
    startup(f)          after the world is built, before round 1
    roundEnd(f, round)  after bank sync, before charging / the stop check;
                        the place for chest trips, notices and user commands
    runEnd(f)           after the last round, before flying home
  `f` (built by mc/run, one per run):
    f.config, f.world, f.ctx, f.nav, f.robot, f.component, f.sides
    f.out                mc/out (say / dbg)
    f.notices            the notice table (mc/notices); saved after each hook
    f.cmds               the user command queue (mc/user_cmds); take yours with
                         require("mc.user_cmds").takeFor(f.cmds, "<owner>")
    f.requestStop(why)   end the run after this round (clean shutdown)
  A hook that errors is logged and switched off for the rest of the run; it
  never stops the breeding. config.features = { envcheck = false } turns a
  feature off.
--]]
local M = {}

M.NAMES = { "ui", "envcheck", "requests" }

function M.load(config, req)
  req = req or require
  local on = (config and config.features) or {}
  local list = {}
  for _, name in ipairs(M.NAMES) do
    if on[name] ~= false then
      local ok, mod = pcall(req, "mc.features." .. name)
      if ok and type(mod) == "table" then list[#list + 1] = { name = name, mod = mod }
      else list[#list + 1] = { name = name, broken = tostring(mod) } end
    end
  end
  return list
end

-- run one hook on every feature; returns a list of "name: error" strings
function M.call(list, hook, f, ...)
  local errs = {}
  for _, e in ipairs(list) do
    local fn = not e.broken and not e.off and e.mod[hook]
    if fn then
      local ok, err = pcall(fn, f, ...)
      if not ok then
        e.off = true
        errs[#errs + 1] = e.name .. "." .. hook .. ": " .. tostring(err)
      end
    end
  end
  return errs
end

return M
