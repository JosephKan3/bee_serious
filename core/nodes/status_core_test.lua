--[[
  status_core_test.lua — ported from legacy/bee_keeper_ui_test.lua's
  bee_keeper_status.lua section, plus a new M.reset test (new in this
  port -- see status_core.lua's header note on why the singleton needs
  one).

  Run: lua core/nodes/status_core_test.lua
--]]

package.path = "./?.lua;" .. package.path

local Status = require("core.nodes.status_core")

local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

Status.reset()
check("status starts idle", Status.get().step == "idle")

Status.setStep("Doing a thing")
check("setStep updates step", Status.get().step == "Doing a thing")
check("setStep appends to history", Status.get().history[#Status.get().history] == "Doing a thing")

local changeCount = 0
Status.onChange = function() changeCount = changeCount + 1 end
Status.setStep("Another thing")
check("onChange fires on every setStep", changeCount == 1)
Status.onChange = nil

for i = 1, 20 do Status.setStep("step " .. i) end
check("history is capped at HISTORY_LIMIT", #Status.get().history == Status.HISTORY_LIMIT,
  "len=" .. #Status.get().history)
check("history keeps the MOST RECENT entries, not the oldest",
  Status.get().history[#Status.get().history] == "step 20")

Status.reset()
check("reset restores idle step", Status.get().step == "idle")
check("reset clears history", #Status.get().history == 0)
check("reset clears onChange", Status.onChange == nil)

print("")
if failures == 0 then
  print("ALL TESTS PASSED")
else
  print(failures .. " TEST(S) FAILED")
  os.exit(1)
end
