--[[
  mc/accept.lua -- record the one-time acceptance mc/run asks for, without
  the prompt: "a RUNNING GregTech machine sits under EVERY apiary" (needed by
  Machinist, the production-speed donor). Run on Billy: mc/accept
  Undo: delete /home/mc_accepted.txt (mc/run will ask again).
--]]
local TS = dofile("/home/mc/traitmax_settings.lua")
print(TS.KNOWN.gt_machine.prompt)
local f = io.open("/home/mc_accepted.txt", "r")
if f then
  for line in f:lines() do
    if line == "gt_machine" then f:close(); print("already accepted (/home/mc_accepted.txt)"); return end
  end
  f:close()
end
f = assert(io.open("/home/mc_accepted.txt", "a"))
f:write("gt_machine\n")
f:close()
print("accepted: saved to /home/mc_accepted.txt")
