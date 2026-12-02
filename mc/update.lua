--[[
  mc/update.lua -- update the bee robot from GitHub.

    mc/update          check, ask, then download the new version
    mc/update check    only say whether an update exists
    mc/update force    reinstall even when up to date

  Uses the branch saved by install (/home/bee_branch.txt). Runs the newest
  install.lua, so your config, area scan, bank and notices are kept.
  Version check pattern from Level-Maintainer's updater.lua.
--]]
package.path = "/home/?.lua;" .. package.path
local shell = require("shell")
local fs = require("filesystem")

local M = {}
M.REPO = "https://raw.githubusercontent.com/JosephKan3/bee_serious/"

local function readLine(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*l"); f:close()
  return s and s:match("^%s*(.-)%s*$") or nil
end

function M.branch() return readLine("/home/bee_branch.txt") or "main" end

function M.localVersion()
  local ok, v = pcall(dofile, "/home/mc/version.lua")
  return ok and type(v) == "table" and v.programVersion or "0.0.0"
end

-- dotted version compare: true when a > b ("0.10.0" > "0.9.3")
function M.newer(a, b)
  local pa, pb = {}, {}
  for n in tostring(a or ""):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
  for n in tostring(b or ""):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x > y end
  end
  return false
end

-- the repo's version string, or nil + why
function M.remoteVersion(branch)
  local component = require("component")
  if not component.isAvailable("internet") then return nil, "no Internet Card" end
  local ok, req = pcall(require("internet").request, M.REPO .. (branch or M.branch()) .. "/mc/version.lua")
  if not ok or not req then return nil, "can't reach GitHub" end
  local body = {}
  local okR, err = pcall(function() for chunk in req do body[#body + 1] = chunk end end)
  if not okR then return nil, tostring(err) end
  local chunk = load(table.concat(body))
  local okV, v = pcall(chunk or error)
  if not okV or type(v) ~= "table" then return nil, "can't read the repo's version" end
  return v.programVersion
end

-- one line for mc/boot: "Update available: ..." or nil
function M.notice()
  local r = M.remoteVersion()
  local l = M.localVersion()
  if r and M.newer(r, l) then
    return string.format("Update available: v%s -> v%s (Q, then type mc/update)", l, r)
  end
  return nil
end

local function main(mode)
  local branch = M.branch()
  local l = M.localVersion()
  local r, why = M.remoteVersion(branch)
  if not r then print("Update check failed: " .. tostring(why)); return end
  local want = M.newer(r, l) or mode == "force"
  print(string.format("Installed v%s, latest v%s (branch %s)", l, r, branch))
  if not want then print("Already up to date."); return end
  if mode == "check" then print("An update is available: type  mc/update"); return end
  if mode ~= "force" and mode ~= "-y" then
    io.write("Update now? (y/n): ")
    local a = io.read()
    if not a or a:lower():sub(1, 1) ~= "y" then print("Update cancelled."); return end
  end
  -- the newest installer does the work (it keeps your files)
  local tmp = "/home/install.lua.new"
  if fs.exists(tmp) then fs.remove(tmp) end
  if not shell.execute("wget -fq " .. M.REPO .. branch .. "/install.lua " .. tmp) then
    print("Could not download the installer; nothing changed."); return
  end
  if fs.exists("/home/install.lua") then fs.remove("/home/install.lua") end
  fs.rename(tmp, "/home/install.lua")
  shell.execute("/home/install.lua", nil, branch)
end

if select("#", ...) > 0 and type((...)) == "string" and ... ~= "mc.update" then
  main((...))
elseif select("#", ...) == 0 then
  main(nil)
end

return M
