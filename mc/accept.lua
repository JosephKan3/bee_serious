--[[
  mc/accept.lua -- record a one-time acceptance mc/run asks for, without the
  prompt. mc/accept [id]; id = a key of traitmax_settings KNOWN:
    gt_machine    (default) a RUNNING GregTech machine under EVERY apiary
                  (Machinist, the production-speed donor, needs it)
    plains_biome  the pen is in a Plains biome (Rural's mutation)
  Undo: delete /home/mc_accepted.txt (mc/run will ask again).
--]]
local TS = dofile("/home/mc/traitmax_settings.lua")
local id = (...) or "gt_machine"
local known = TS.KNOWN[id]
if not known then
  local ids = {}
  for k in pairs(TS.KNOWN) do ids[#ids + 1] = k end
  print("unknown: " .. id .. " (known: " .. table.concat(ids, ", ") .. ")")
  return
end
print(known.prompt)
local f = io.open("/home/mc_accepted.txt", "r")
if f then
  for line in f:lines() do
    if line == id then f:close(); print("already accepted (/home/mc_accepted.txt)"); return end
  end
  f:close()
end
f = assert(io.open("/home/mc_accepted.txt", "a"))
f:write(id .. "\n")
f:close()
print("accepted " .. id .. ": saved to /home/mc_accepted.txt")
