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

-- Best-effort real terminal size. Tries, in order: $COLUMNS/$LINES env
-- vars (only ever set if a shell explicitly exports them -- neither
-- PowerShell nor Git Bash/MINGW64 does by default, verified directly),
-- then `stty size` (the REAL pty query -- correct under mintty/Git
-- Bash/MINGW64 -- see below), then, ONLY if nothing indicates a mintty-
-- style shell, Windows' own `mode con` (correct for a genuine Win32
-- console -- PowerShell/cmd.exe -- but ACTIVELY WRONG under mintty, see
-- isLikelyMintty's own note).
--
-- BUG FIX (second pass -- the first attempt still used `mode con` as a
-- blind fallback, which is WRONG under mintty, not just "less accurate"
-- -- confirmed by the user's own report: `stty size` apparently wasn't
-- resolving on their PATH either (no stty.exe bundled/discoverable in
-- their Git install's PATH setup), so detection silently fell through
-- to `mode con`'s WRONG 120-col phantom-console reading again, same
-- oversized/corrupted dashboard as before this file's first fix).
-- isLikelyMintty below detects the shell environment DIRECTLY (mintty/
-- Git Bash sets MSYSTEM, and/or a POSIX-style TERM, regardless of
-- whether stty itself is reachable) and REFUSES to trust mode con's
-- number there at all -- falling back to a small, safe, known-working
-- default instead of a confidently wrong large one. mode con is only
-- ever consulted when NEITHER stty succeeded NOR any mintty signal is
-- present (a genuine native Win32 console, where it's actually correct).
local function isLikelyMintty()
  return os.getenv("MSYSTEM") ~= nil or os.getenv("MSYSTEM_CHOST") ~= nil
    or (os.getenv("TERM") or ""):match("^xterm") ~= nil
    or (os.getenv("OSTYPE") or ""):match("^msys") ~= nil
end

local function sttySize()
  local ok, pipe = pcall(io.popen, "stty size 2>/dev/null")
  if not ok or not pipe then return nil, nil end
  local out = pipe:read("*l")
  pipe:close()
  if not out then return nil, nil end
  local lines, cols = out:match("^(%d+)%s+(%d+)$")
  return tonumber(cols), tonumber(lines)
end

local function modeConSize()
  local ok, pipe = pcall(io.popen, "mode con 2>NUL")
  if not ok or not pipe then return nil, nil end
  local out = pipe:read("*a")
  pipe:close()
  if not out then return nil, nil end
  local lines = tonumber(out:match("Lines:%s*(%d+)"))
  local cols = tonumber(out:match("Columns:%s*(%d+)"))
  return cols, lines
end

function M.detectTermSize(defaultW, defaultH)
  local w = tonumber(os.getenv("COLUMNS"))
  local h = tonumber(os.getenv("LINES"))
  if not w or not h then
    local sw, sh = sttySize()
    w = w or sw
    h = h or sh
  end
  -- mode con is only trustworthy on a genuine Win32 console -- never
  -- consult it if the environment looks like mintty (stty already
  -- failed to resolve the real size above in that case, e.g. stty.exe
  -- not on this particular PATH), since its number would be actively
  -- WRONG there, not just a fallback worth trying.
  if (not w or not h) and not isLikelyMintty() then
    local mw, mh = modeConSize()
    w = w or mw
    h = h or mh
  end
  -- SAFE DEFAULT, deliberately conservative (well below any realistic
  -- terminal) rather than legacy's own larger 60x18 -- a too-small
  -- dashboard just wastes some screen space, but a too-LARGE one (this
  -- whole bug's actual failure mode) actively corrupts itself by
  -- wrapping past the real terminal's right edge.
  w = w or defaultW or 60
  h = h or defaultH or 20
  h = h - 1 -- keep one row spare for the shell prompt on exit
  w = math.max(40, math.min(w, 200))
  h = math.max(12, math.min(h, 60))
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
