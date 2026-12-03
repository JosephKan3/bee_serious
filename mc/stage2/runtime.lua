--[[
  mc/stage2/runtime.lua -- runs mc/run's breeding in an ALVEARY pen (stage 2,
  user 2026-12-02: "start handling the breeding logic so that Kenny actually
  starts breeding"). Nothing changes for an apiary pen: mc/run only calls in
  here when the sites file says stage = 2 (mc/setup2 wrote it).

    peek()            -> the stage 2 sites table, or nil
    installNav(saved) -> mc/stage2/nav2 as package.loaded["bee_keeper_nav"]
                         (one instance per OpenOS session: the legacy modules
                         keep the Nav they required)
    sites(saved)      -> config.sites entries: one per alveary, at its
                         footprint centre (nav2 flies to its access cell)
    configure(saved, config) -> per-housing climate (config.siteClimates)
                         and the pen's climates for envcheck

  Climates per alveary kind: config.alvearyClimates overrides DEFAULT_CLIMATES.
--]]
local M = {}

M.SITES_FILE = "/home/bee_keeper_sites.dat"

-- what each kind of alveary gives (pen biome Plains = Normal/Normal)
M.DEFAULT_CLIMATES = {
  pure = { "Normal", "Normal" },
  cold = { "Icy", "Normal" },
  -- user 2026-12-02: the hot alveary has the ExtraBees stimulator's Nether
  -- circuit (Bee Tierlist: heater + lava keep the HELLISH modifier on), so it
  -- is always Hellish/Arid, not plain Hot/Arid
  hot = { "Hellish", "Arid" },
  warm = { "Warm", "Damp" },
}

function M.peek(io_)
  local f = (io_ or io).open(M.SITES_FILE, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  local ok, t = pcall(require("serialization").unserialize, text)
  if ok and type(t) == "table" and t.stage == 2 then return t end
  return nil
end

local INSTANCE = "mc.stage2.nav_instance"

function M.installNav(saved)
  local sig = string.format("%d|%d|%d", #(saved.alvearies or {}), #(saved.blocked or {}),
    saved.box and saved.box.maxZ or 0)
  local nav = package.loaded[INSTANCE]
  if not nav or nav.layoutSig ~= sig then
    nav = require("mc.stage2.nav2").new(saved)
    nav.layoutSig = sig
    package.loaded[INSTANCE] = nav
  end
  if package.loaded["bee_keeper_nav"] ~= nav then
    -- modules that captured the apiary Nav must load again with this one
    for _, m in ipairs({ "bee_keeper_manager", "bee_keeper_setup", "mc.world.robot_world" }) do
      package.loaded[m] = nil
    end
    package.loaded["bee_keeper_nav"] = nav
  end
  return nav
end

local function siteName(a) return "alv" .. a.id .. "-" .. tostring(a.type or "pure") end

function M.sites(saved)
  if saved.sites and #saved.sites > 0 then return saved.sites end
  local out = {}
  for _, a in ipairs(saved.alvearies or {}) do
    if a.access then out[#out + 1] = { name = siteName(a), x = a.fp.cx, z = a.fp.cz } end
  end
  return out
end

function M.climateOf(kind, config)
  local t = (config and config.alvearyClimates) or {}
  return t[kind or "pure"] or M.DEFAULT_CLIMATES[kind or "pure"] or M.DEFAULT_CLIMATES.pure
end

function M.configure(saved, config)
  config.siteClimates = config.siteClimates or {}
  local seen, list = {}, {}
  for _, a in ipairs(saved.alvearies or {}) do
    local cl = M.climateOf(a.type, config)
    config.siteClimates[siteName(a)] = cl
    local k = cl[1] .. "/" .. cl[2]
    if not seen[k] then seen[k] = true; list[#list + 1] = { cl[1], cl[2] } end
  end
  config.envcheck = config.envcheck or {}
  config.envcheck.climates = config.envcheck.climates or list
  config.trashPos = config.trashPos or saved.trashPos
  local kinds = {}
  for _, a in ipairs(saved.alvearies or {}) do kinds[#kinds + 1] = siteName(a) end
  return string.format("stage 2: %d alvearies (%s); climates %d", #(saved.alvearies or {}),
    table.concat(kinds, ", "), #list)
end

return M
