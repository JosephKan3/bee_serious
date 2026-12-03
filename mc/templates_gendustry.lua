-- Gendustry colour bee templates (the source-parsed bee_templates.dat has no
-- Gendustry bees). From gendustry-1.9.4-GTNH.jar assets/gendustry/config/
-- bees_color.cfg: every colour bee copies Diligent's traits
-- (Base = "forestry.speciesDiligent") and overrides speed, some a tolerance.
-- Merged into config.templates by mc/traitmax_settings.apply (user,
-- 2026-12-02: the speed donor is Light Blue, Fastest, instead of Machinist).
-- Silver is left out: it needs a Block of Silver foundation.
local DILIGENT = { flowering = "slow", lifespan = "short" }
local function bee(speed, extra)
  local t = { speed = speed }
  for k, v in pairs(DILIGENT) do t[k] = v end
  for k, v in pairs(extra or {}) do t[k] = v end
  return { kind = "species", source = "gendustry", traits = t }
end
return {
  ["BLACK"] = bee("fast"),
  ["RED"] = bee("fast"),
  ["GREEN"] = bee("faster"),
  ["BROWN"] = bee("fast"),
  ["BLUE"] = bee("fast"),
  ["PURPLE"] = bee("faster"),
  ["CYAN"] = bee("fastest", { humidityTolerance = "both3" }),
  ["GRAY"] = bee("faster"),
  ["PINK"] = bee("fastest", { humidityTolerance = "both3" }),
  ["LIME"] = bee("fastest", { temperatureTolerance = "both3" }),
  ["YELLOW"] = bee("fast"),
  ["LIGHTBLUE"] = bee("fastest"),
  ["MAGENTA"] = bee("fastest", { temperatureTolerance = "both3" }),
  ["ORANGE"] = bee("faster"),
  ["WHITE"] = bee("fast"),
}
