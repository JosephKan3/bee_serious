--[[
  agentd.lua -- a tiny command daemon for an OpenComputers machine, so
  commands can be issued WITHOUT the Minecraft GUI. An OC hard drive is a
  plain folder on the host disk, so the host writes a command file there
  and reads the output file back.

    agentd [dir]      (dir defaults to the current directory)

  Protocol (all files in <dir>):
    agent_cmd.txt   host -> OC: one shell command per line. agentd takes
                    the file (deletes it), runs each line in order.
    agent_out.log   OC -> host: "$ <cmd>", the command's printed output, then
                    "[agentd] exit <ok> <reason>" for each command (appended).
    agent_done.txt  OC -> host: "<seq> <os.time()>" after each batch, so the
                    host knows a batch has finished.
  A line "agentd stop" ends the daemon. Ctrl+C in the terminal does too.

  Start it once per machine from its terminal:  agentd
  (Billy: in /home; the Debug Card computer: in /home/manhat.)
  tools/world/agent.py is the host side.
--]]
local shell = require("shell")
local fs = require("filesystem")
local event = require("event")

local args = { ... }
local dir = args[1] or shell.getWorkingDirectory()
local CMD, OUT, DONE = dir .. "/agent_cmd.txt", dir .. "/agent_out.log", dir .. "/agent_done.txt"

local function append(line)
  local f = io.open(OUT, "a")
  if f then f:write(line, "\n"); f:close() end
end

local seq = 0
print("agentd: watching " .. CMD .. "  (Ctrl+C or 'agentd stop' to end)")
append("[agentd] started " .. tostring(os.time()))

while true do
  if fs.exists(CMD) then
    local f = io.open(CMD, "r")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    fs.remove(CMD)
    seq = seq + 1
    for line in text:gmatch("[^\r\n]+") do
      if line == "agentd stop" then
        append("[agentd] stopped")
        return
      end
      append("$ " .. line)
      print("agentd> " .. line)
      -- tee print into the log for the duration of the command; restore
      -- afterwards (mc/run replaces _G.print itself and never puts it back)
      local savedPrint = _G.print
      _G.print = function(...)
        savedPrint(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
        append(table.concat(parts, "\t"))
      end
      local ok, a, b = pcall(shell.execute, line)
      _G.print = savedPrint
      append(string.format("[agentd] exit %s %s %s", tostring(ok), tostring(a), tostring(b)))
    end
    local d = io.open(DONE, "w")
    if d then d:write(seq, " ", tostring(os.time()), "\n"); d:close() end
  end
  local ev = event.pull(2, "interrupted")
  if ev == "interrupted" then
    append("[agentd] interrupted")
    print("agentd: stopped")
    return
  end
end
