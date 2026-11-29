--[[
  agentd_test.lua -- runs tools/world/agentd.lua against fake OpenOS
  modules in a temp folder: a queued command file is executed, its prints
  land in agent_out.log, agent_done.txt is written, _G.print is restored
  even when a command replaces it (like mc/run), and "agentd stop" ends it.

  Run from the repo root: lua tools/world/agentd_test.lua <tempdir>
--]]
local dir = assert(arg[1], "usage: lua tools/world/agentd_test.lua <tempdir>")
local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end
local function slurp(p) local f = io.open(p, "r"); if not f then return "" end local s = f:read("*a"); f:close(); return s end
local function exists(p) local f = io.open(p, "r"); if f then f:close(); return true end return false end
for _, n in ipairs({ "agent_out.log", "agent_done.txt", "agent_cmd.txt" }) do os.remove(dir .. "/" .. n) end

local executed, pulls = {}, 0
local realPrint = print
package.loaded["shell"] = {
  getWorkingDirectory = function() return dir end,
  execute = function(line)
    executed[#executed + 1] = line
    if line == "hijack" then _G.print = function() error("closed log file") end; return true end
    if line == "boom" then error("program crashed") end
    print("output of " .. line)
    return true
  end,
}
package.loaded["filesystem"] = { exists = exists, remove = os.remove }
package.loaded["event"] = {
  pull = function()
    pulls = pulls + 1
    if pulls == 1 then
      local f = io.open(dir .. "/agent_cmd.txt", "w")
      f:write("penstate list\nhijack\nboom\necho after\n"); f:close()
    elseif pulls == 2 then
      local f = io.open(dir .. "/agent_cmd.txt", "w")
      f:write("agentd stop\n"); f:close()
    elseif pulls > 5 then
      return "interrupted"
    end
    return nil
  end,
}

local chunk = assert(loadfile("tools/world/agentd.lua"))
chunk(dir)

local out = slurp(dir .. "/agent_out.log")
check("all queued commands ran in order", table.concat(executed, ",") == "penstate list,hijack,boom,echo after",
  table.concat(executed, ","))
check("command output is captured in agent_out.log", out:find("output of penstate list", 1, true) ~= nil)
check("a command that replaces _G.print can't break the next one",
  out:find("output of echo after", 1, true) ~= nil)
check("a crashing command is logged, not fatal", out:find("[agentd] exit false", 1, true) ~= nil)
check("agent_done.txt marks the finished batch", slurp(dir .. "/agent_done.txt"):match("^1 ") ~= nil,
  slurp(dir .. "/agent_done.txt"))
check("'agentd stop' ends the daemon", out:find("[agentd] stopped", 1, true) ~= nil and not exists(dir .. "/agent_cmd.txt"))
check("print restored after the daemon", print == realPrint)

print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
