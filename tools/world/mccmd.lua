-- mccmd.lua <command...>: run a server command via the Debug Card
local d = require("component").debug
local cmd = table.concat({ ... }, " ")
print(cmd, d.runCommand(cmd))
