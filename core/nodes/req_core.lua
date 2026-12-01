--[[
  req_core.lua -- pure choice for the REQUEST grow (core/nodes/req.lua).

  User rule (2026-12-01): "Specialty mutation apiary should prioritize
  mutations, everything else can prio the request." So:
    - the foundation (special mutation) apiary never takes a request;
    - any other apiary takes the first pending request species that no other
      apiary is already raising (a species has one traitmax princess, so one
      apiary per species; different species run in parallel).
  requests: ordered list of species still short of their order.
  busy:     set of species another apiary is raising (world._busyElsewhere).
--]]
local M = {}

function M.pick(requests, busy, isFoundation)
  if isFoundation then return nil end
  busy = busy or {}
  for _, sp in ipairs(requests or {}) do
    if not busy[sp] then return sp end
  end
  return nil
end

return M
