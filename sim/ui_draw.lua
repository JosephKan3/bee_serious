--[[
  ui_draw.lua — the sim's terminal-drawing wrapper around core/nodes/ui_core.lua,
  this codebase's equivalent of legacy bee_keeper_ui.lua's M.draw.

  DIFFERENT FROM LEGACY BY NECESSITY: legacy's M.draw writes through
  `component.gpu` (OpenComputers' real screen API — absolute cursor
  addressing, gpu.set/setForeground/fill). This sim runs under plain Lua
  from a terminal (see sim/run.lua), which has no such component — so
  this module writes ANSI escape codes directly instead: cursor
  positioning (`\27[{row};{col}H`), 24-bit foreground color
  (`\27[38;2;{r};{g};{b}m`), and screen clear. Every color/layout DECISION
  still comes from ui_core.lua's pure M.renderBuffer/M.COLORS — this file
  only turns "put this character at this row/col in this color" into the
  ANSI bytes that do it. Requires a terminal that understands ANSI/VT100
  escapes (any modern terminal, including Windows Terminal/PowerShell 7+;
  legacy cmd.exe does not, and will show raw escape codes instead — see
  M.ansiSupported for guidance if that's ever a problem).
--]]

local UI = require("core.nodes.ui_core")

local M = {}

-- Disables auto-wrap and hides the cursor -- mirrors legacy's
-- Sim.beginScreen (bee_keeper_sim.lua:114-116), same ANSI sequences.
-- ALSO clears the screen once here (see M.draw's own header note on why
-- draw() itself no longer does a full-screen clear every redraw).
function M.beginScreen()
  io.write("\27[?7l\27[?25l\27[2J\27[H")
end

-- Restores auto-wrap and the cursor. Call on normal exit; if interrupted
-- (Ctrl+C), run the same sequence from another window or just open a new
-- terminal -- mirrors legacy's Sim.endScreen (bee_keeper_sim.lua:121-123).
function M.endScreen()
  io.write("\27[?7h\27[?25h\27[0m\n")
end

-- Moves the cursor to (row, col), 1-indexed, and writes `text` there
-- without disturbing anything else on screen -- this sim's equivalent of
-- gpu.set(col, row, text) (note the argument order flip: ANSI is
-- row;col, gpu.set is col,row).
local function setAt(row, col, text)
  io.write(string.format("\27[%d;%dH%s", row, col, text))
end

-- 24-bit foreground color from a packed 0xRRGGBB integer, matching
-- ui_core.lua's M.COLORS format -- this sim's equivalent of
-- gpu.setForeground(color).
local function setColor(packedRGB)
  local r = math.floor(packedRGB / 65536) % 256
  local g = math.floor(packedRGB / 256) % 256
  local b = packedRGB % 256
  io.write(string.format("\27[38;2;%d;%d;%dm", r, g, b))
end

-- Clears the whole screen and homes the cursor -- called once per redraw
-- before repainting, this sim's equivalent of gpu.fill(1,1,w,h," ").
local function clearScreen()
  io.write("\27[2J\27[H")
end

-- Draws one full dashboard frame: repaints the base text dim, then
-- repaints header/footer/panel text bright and each placement (drone/
-- apiary/storage/bank/charger/trash) in its own color -- exactly legacy
-- M.draw's layering, just via ANSI instead of gpu.
--
-- Deliberately does NOT clear the screen every call (unlike a naive
-- port of legacy's own gpu.fill-then-redraw -- gpu is a real fixed
-- framebuffer with no scrollback, this is a real terminal that DOES
-- have one). Every row `renderBuffer` returns is already padded to the
-- full frame width (see ui_core.lua's padRight), so overwriting every
-- row in place is sufficient -- no stale characters can show through.
-- A full-screen clear (\27[2J) on EVERY call -- including the many
-- per-block redraws onWalkStep fires during a single walk (see
-- sim/run.lua) -- was wiping out sim/run.lua's verbose diagnostics text
-- printed as normal scrolling output below the frame: the very next
-- block moved would clear the whole visible screen before that text
-- was ever reprinted, making it flicker away mid-walk. M.beginScreen
-- clears once, up front, instead.
--
-- width/height: terminal size to render at (see M.resolveTermSize).
-- Every other parameter matches core/nodes/ui_core.lua's M.renderBuffer
-- signature exactly.
function M.draw(sites, dronePos, extras, statusInfo, chargePercent, width, height, droneInventory, storageInventory)
  local rows, placements, mapWidth = UI.renderBuffer(
    sites, dronePos, extras, statusInfo, chargePercent, width, height, droneInventory, storageInventory)

  setColor(UI.COLORS.default)
  for i, row in ipairs(rows) do
    setAt(i, 1, row)
  end

  -- Header/footer text, and the side panel (everything right of the
  -- map), read better bright than the map's dim "." default.
  setColor(UI.COLORS.text)
  setAt(1, 1, rows[1])
  setAt(#rows, 1, rows[#rows])
  local panelCol = mapWidth + 2
  for i = 2, #rows - 1 do
    local panelText = rows[i]:sub(panelCol)
    if #panelText > 0 then
      setAt(i, panelCol, panelText)
    end
  end

  for _, p in ipairs(placements) do
    setColor(UI.COLORS[p.colorKey] or UI.COLORS.default)
    setAt(p.row, p.col, p.char)
  end

  setColor(UI.COLORS.text) -- leave the cursor color sane for anything printed after
  io.write(string.format("\27[%d;1H", height + 1)) -- park the cursor below the frame
  io.flush()
end

-- Writes one line of colored segments (core/nodes/ui_core.lua's
-- {text=,color=} segment shape) at an absolute (row, col) position --
-- this sim's equivalent of legacy's gpu-based verbose sink
-- (bee_keeper_local_sim_run.lua:250-258's own header note on exactly
-- this: "Built into the SAME redraw as the dashboard above... not
-- separate scrolling print() text, which would corrupt the dashboard's
-- fixed-position writes"). sim/run.lua's verbose diagnostics dump uses
-- this in ui mode instead of plain print(), for exactly that reason.
--
-- Blanks the FULL row width first (if `width` is given) before writing
-- the segments over it -- a later redraw's line at this same row may be
-- shorter than what was there before (verbose content -- cargo count,
-- apiary occupancy -- varies call to call), and simply writing new text
-- over old would leave stale trailing characters from the longer
-- previous line.
--
-- BUG FIX: segment text is now CLIPPED to `width` (when given), same as
-- ui_core.lua's own padRight already clips the dashboard's own rows
-- (`if #s >= width then return s:sub(1, width) end`). A verbose line
-- (a full trait-genotype dump, e.g. "fert=bb,life=bb,...") is routinely
-- much longer than the dashboard's own configured width -- writing past
-- the terminal's actual right edge at an absolute cursor position
-- doesn't just get silently dropped on every terminal: some (mintty/Git
-- Bash included) still wrap the overflow onto the FOLLOWING screen row
-- even with auto-wrap disabled (M.beginScreen's `\27[?7l`), bleeding
-- into and corrupting whatever the next fixed-position write was
-- supposed to show there -- exactly the garbled/overlapping text this
-- fixes. A segment straddling the clip boundary is cut mid-segment (not
-- dropped whole), so coloring right up to the edge stays correct.
function M.setSegmentsAt(row, col, segments, width)
  if width then
    setColor(UI.COLORS.default)
    setAt(row, 1, string.rep(" ", width))
  end
  local c = col
  for _, seg in ipairs(segments) do
    local text = seg.text
    if width then
      local remaining = width - c + 1
      if remaining <= 0 then break end
      if #text > remaining then text = text:sub(1, remaining) end
    end
    setColor(seg.color)
    setAt(row, c, text)
    c = c + #text
  end
end

-- Blanks `count` full-width rows starting at `row` -- used to erase any
-- stale verbose-dump lines left over from a previous, longer redraw
-- (this call's dump produced FEWER lines total than the last one did,
-- e.g. cargo emptied out or an apiary's output slots were harvested).
function M.clearRows(row, count, width)
  setColor(UI.COLORS.default)
  local blank = string.rep(" ", width)
  for i = 0, count - 1 do
    setAt(row + i, 1, blank)
  end
  io.flush()
end

-- Best-effort real terminal size.
--
-- HISTORY (why this is now deliberately simple, after four rounds of
-- increasingly specific OS-querying heuristics -- `mode con`, `stty`
-- (bare and full-path), MSYSTEM/TERM/OSTYPE shell-detection -- each of
-- which failed a DIFFERENT way on the same real machine): a plain
-- console-mode executable (this sim's own lua.exe, not a real terminal
-- app) has NO reliable, portable way to ask Windows "what is the ACTUAL
-- visible size of the terminal window I'm running inside" when that
-- terminal is mintty (Git Bash/MINGW64) -- mintty is a PTY-emulating
-- terminal, not a genuine Win32 console host, so Windows silently
-- allocates the process its own separate HIDDEN phantom console with
-- whatever default size Windows feels like (often 120x30, unrelated to
-- mintty's real window) -- `mode con` reports THAT phantom buffer, not
-- mintty's real one. `stty size` queries the real pty correctly in
-- principle, but requires `stty.exe` to actually be reachable from a
-- FRESH subprocess this sim's own io.popen spawns (not bash's own
-- interactively-extended PATH) -- unreliable to locate in general.
-- Detecting "is this mintty at all" via env vars (MSYSTEM/TERM/OSTYPE)
-- ALSO proved unreliable -- confirmed directly: none of those are set
-- on at least one real mintty session, so the detector silently voted
-- "not mintty" and let the wrong mode con reading through anyway.
--
-- Given FOUR different silent-guessing strategies each failed
-- differently, this now does the one thing that's actually reliable:
-- trusts ONLY $COLUMNS/$LINES (an EXPLICIT value the user's shell chose
-- to export -- see M.detectTermSize's own usage note below for how to
-- set these), and otherwise uses a small, fixed, conservative default
-- every time, with zero attempt to query the OS. A too-small dashboard
-- just wastes some screen space (fully legible, nothing wraps); every
-- oversized/corrupted report so far was from a WRONG large guess, never
-- from this small default -- so "always guess small" is the only
-- direction that's actually safe to guess at all.
function M.detectTermSize(defaultW, defaultH)
  local w = tonumber(os.getenv("COLUMNS"))
  local h = tonumber(os.getenv("LINES"))
  local usedDefault = (w == nil or h == nil)
  w = w or defaultW or 80
  h = h or defaultH or 24
  h = h - 1 -- keep one row spare for the shell prompt on exit
  w = math.max(40, math.min(w, 200))
  h = math.max(12, math.min(h, 60))
  -- Records whether $COLUMNS/$LINES were actually found, vs. the fixed
  -- default was used -- sim/run.lua's startup banner uses this to tell
  -- the user exactly what happened and how to fix it (pass "WxH", or
  -- export COLUMNS/LINES themselves) instead of silently guessing.
  M.lastDetectionWasGuessed = usedDefault
  return w, h
end

M.MIN_WIDTH = 24
M.MIN_HEIGHT = 7

-- Grid size to actually use: if BOTH width and height are explicitly
-- given, honor them (clamped to the sane minimum). Otherwise auto-detect.
function M.resolveTermSize(explicitW, explicitH)
  if explicitW and explicitH then
    return math.max(M.MIN_WIDTH, explicitW), math.max(M.MIN_HEIGHT, explicitH)
  end
  return M.detectTermSize(explicitW, explicitH)
end

return M
