--[[
  install_test.lua -- install.lua + mc/update.lua against a fake OpenOS:
  /home/ is a temp folder, `wget <repo url> <path>` copies from this repo.
  Run from the repo root: lua mc/install_test.lua
--]]
local failures = 0
local function check(name, cond, detail)
  if cond then print("OK   " .. name)
  else failures = failures + 1; print("FAIL " .. name .. (detail and (" -- " .. detail) or "")) end
end

local SEP = package.config:sub(1, 1)
local TMP = (os.getenv("TEMP") or "/tmp") .. SEP .. "bee_install_test_" .. tostring(os.time())
local function q(p) return '"' .. p .. '"' end
local function osPath(p) return (p:gsub("/", SEP)) end
local function mkdirs(p)
  if SEP == "\\" then os.execute("mkdir " .. q(osPath(p)) .. " >nul 2>nul")
  else os.execute("mkdir -p " .. q(p)) end
end
mkdirs(TMP)

local realOpen = io.open
local function mapped(path)
  if type(path) == "string" and path:sub(1, 6) == "/home/" then return TMP .. "/" .. path:sub(7) end
  return path
end
io.open = function(path, mode) return realOpen(mapped(path), mode) end
local function exists(p) local f = realOpen(mapped(p), "rb"); if f then f:close() return true end
  -- directory?
  return os.rename(mapped(p), mapped(p)) and true or false end
local function readAll(p) local f = realOpen(mapped(p), "rb"); if not f then return nil end
  local s = f:read("*a"); f:close(); return s end

local REPO_URL = "https://raw.githubusercontent.com/JosephKan3/bee_serious/"
local wgets, failNext = {}, {}
package.loaded["shell"] = {
  setWorkingDirectory = function() end,
  execute = function(cmd, _, ...)
    local url, dst = cmd:match("^wget %-fq (%S+) (%S+)$")
    if url then
      local branch, src = url:sub(#REPO_URL + 1):match("^([^/]+)/(.+)$")
      wgets[#wgets + 1] = { branch = branch, src = src }
      if failNext[src] then return false end
      local f = realOpen(src, "rb")
      if not f then return false end
      local data = f:read("*a"); f:close()
      local o = assert(realOpen(mapped(dst), "wb")); o:write(data); o:close()
      return true
    end
    local script = cmd:match("^(/home/%S+)$")
    if script then
      local chunk = assert(loadfile(mapped(script)))
      return true, chunk(...)
    end
    error("unexpected shell.execute: " .. cmd)
  end,
}
package.loaded["filesystem"] = {
  exists = exists,
  path = function(p) return p:match("^(.*/)[^/]*$") end,
  makeDirectory = function(p) mkdirs(mapped(p)); return true end,
  remove = function(p) return os.remove(mapped(p)) end,
  rename = function(a, b) return os.rename(mapped(a), mapped(b)) end,
  size = function(p) local s = readAll(p); return s and #s or 0 end,
}
local realDofile = dofile
dofile = function(p) return realDofile(mapped(p)) end

local function install(branch)
  wgets = {}
  local chunk = assert(loadfile("install.lua"))
  chunk(branch)
end

-- 1. fresh install
install("mc-hardware-backend")
local list = realDofile("install_files.lua")
local missing = {}
for _, e in ipairs(list.files) do if not exists("/home/" .. e[2]) then missing[#missing + 1] = e[2] end end
check("fresh install: every listed file is on the robot", #missing == 0, table.concat(missing, ", "))
check("fresh install: core module at its require path", exists("/home/core/engine/engine.lua"))
check("fresh install: legacy module flattened into /home", exists("/home/bee_keeper_manager.lua"))
check("fresh install: default config downloaded", exists("/home/bee_keeper_manager_config.lua"))
check("fresh install: branch remembered", (readAll("/home/bee_branch.txt") or ""):match("mc%-hardware%-backend") ~= nil)
check("fresh install: .shrc starts mc/boot", (readAll("/home/.shrc") or ""):match("^mc/boot") ~= nil)
check("fresh install: version file present", exists("/home/mc/version.lua"))
local onBranch = true
for _, w in ipairs(wgets) do if w.branch ~= "mc-hardware-backend" then onBranch = false end end
check("fresh install: every download from the chosen branch", onBranch)
check("no test files shipped", not exists("/home/mc/install_test.lua") and not exists("/home/core/engine/engine_test.lua"))

-- 2. re-install keeps the user's config and data
local cfg = assert(realOpen(mapped("/home/bee_keeper_manager_config.lua"), "wb")); cfg:write("return { mine = true }\n"); cfg:close()
local sd = assert(realOpen(mapped("/home/bee_keeper_sites.dat"), "wb")); sd:write("{sites={}}"); sd:close()
local shrc = assert(realOpen(mapped("/home/.shrc"), "wb")); shrc:write("my own shrc\n"); shrc:close()
install(nil) -- no branch: the saved one
check("re-install: config kept", readAll("/home/bee_keeper_manager_config.lua") == "return { mine = true }\n")
check("re-install: area scan kept", readAll("/home/bee_keeper_sites.dat") == "{sites={}}")
check("re-install: user's .shrc kept", readAll("/home/.shrc") == "my own shrc\n")
check("re-install: uses the saved branch", wgets[1] and wgets[1].branch == "mc-hardware-backend")

-- 3. a failed download keeps the old copy and drops the version (retry later)
local before = readAll("/home/mc/run.lua")
failNext["mc/run.lua"] = true
install(nil)
failNext["mc/run.lua"] = nil
check("failed download: old file kept", readAll("/home/mc/run.lua") == before)
check("failed download: version removed so mc/update reinstalls", not exists("/home/mc/version.lua"))
install(nil)
check("retry: version back", exists("/home/mc/version.lua"))

-- 4. version compare (mc/update)
local U = assert(loadfile("mc/update.lua"))("mc.update") -- as a module: no main
check("update: 0.8.1 newer than 0.8.0", U.newer("0.8.1", "0.8.0"))
check("update: 0.10.0 newer than 0.9.3", U.newer("0.10.0", "0.9.3"))
check("update: same version is not newer", not U.newer("0.8.0", "0.8.0"))
check("update: older is not newer", not U.newer("0.7.5", "0.8.0"))
check("update: reads the installed version", U.localVersion() == realDofile("mc/version.lua").programVersion)
check("update: reads the saved branch", U.branch() == "mc-hardware-backend")
print(failures == 0 and "ALL PASS" or (failures .. " FAILURE(S)"))
os.exit(failures == 0 and 0 or 1)
