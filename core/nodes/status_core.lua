--[[
  status_core.lua — shared "what is the drone doing right now" state,
  ported from legacy/bee_keeper_status.lua nearly verbatim (already a
  tiny pure module).

  Since `require` caches Lua modules, every caller in this codebase gets
  the SAME table -- no need to thread a status object through every
  function signature just to support an optional UI. sim/ui_draw.lua (or
  any future dashboard) polls M.get() each redraw; nothing here talks to
  a screen.

  DIFFERENCE FROM LEGACY (documented): legacy's M.setStep is called
  directly, imperatively, from deep inside bee_keeper_manager.lua's
  procedural functions at each action boundary. This codebase's node
  graph has no equivalent "deep inside a function" moment -- the natural
  boundary is EVERY Engine.step call (one node's `run`, one status
  string). core/nodes/cycle.lua (or sim/run.lua directly) calls
  M.setStep(result.status) once per Engine.step instead, giving the
  exact same "one entry per meaningful action" granularity without
  requiring every node file to import and call this module itself.
--]]

local M = {
  step = "idle",
  updatedAt = 0,
  history = {},
}

M.HISTORY_LIMIT = 8

-- Optional: set to a function() to be notified every time the step
-- changes -- a UI redraw loop uses this to refresh without any
-- threading (every M.setStep call already happens at a meaningful
-- action boundary -- see the header note above).
M.onChange = nil

-- Records the current action and appends it to a short rolling history
-- (shown as a log tail on the dashboard).
function M.setStep(text)
  M.step = text
  M.updatedAt = os.time()
  table.insert(M.history, text)
  while #M.history > M.HISTORY_LIMIT do
    table.remove(M.history, 1)
  end
  if M.onChange then
    M.onChange()
  end
end

function M.get()
  return { step = M.step, updatedAt = M.updatedAt, history = M.history }
end

-- Resets to the initial idle state -- tests need this since M is a
-- module-level singleton (require-cached), so state otherwise leaks
-- across test files/scenarios that both require this module.
function M.reset()
  M.step = "idle"
  M.updatedAt = 0
  M.history = {}
  M.onChange = nil
end

return M
