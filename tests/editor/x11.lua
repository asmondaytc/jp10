-- =============================================================================
--  x11.lua - the editor's tests in a real window (stage 8)
-- =============================================================================
--  tests/editor/x11.sh starts an X display of its own (Xvfb, never the
--  screen in use) and Lite XL on it with this file.  Here everything goes
--  through X, as a person's hands would: keys and clicks are sent with
--  xdotool, and what the window shows is read from pictures of the screen
--  taken with xwd (tests/tools/xwdpng turns them into PNG files to look at
--  and PPM files to read pixels from).
--
--  What is checked, from the pictures and from the editor afterwards:
--    - each kind of word is drawn in its theme colour, and an asm block's
--      raw lines are tinted
--    - a mistake is marked: the gutter mark, the line under the text, and
--      the box under the line
--    - F9 and F10 pressed on the keyboard debug; a click on a register's row
--      chooses it for the lights, a click on a light flips the bit or the
--      flag in the program, and the light then shows lit
--    - dragging the line between the code and the register panel makes the
--      panel wider, and it stays so
--    - F5 and F9 on a program that uses term open a real xfce4-terminal
--      window; keys typed there reach the program; the window shows the
--      status and closes on Enter (F5), and closes when the session ends (F9)
--
--  Results go to $JP10_EDITOR_OUT as "pass WHAT" or "FAIL WHAT" and the
--  details; pictures go to $JP10_X11_PICTURES as NAME.png.
-- =============================================================================
local core   = require "core"
local config = require "core.config"
local style  = require "core.style"

local OUT = io.open(os.getenv("JP10_EDITOR_OUT"), "w")
local WORK = os.getenv("JP10_EDITOR_WORK")
local ROOT = os.getenv("JP10_EDITOR_ROOT")
local PICS = os.getenv("JP10_X11_PICTURES")
local J = require "plugins.jp10"

local function say(s) OUT:write(s, "\n"); OUT:flush() end

-- The last keys and clicks Lite XL got, and the commands they ran, for
-- the details of a failure.
local trace = {}
local function note(s)
  table.insert(trace, string.format("%.2f %s", system.get_time(), s))
  if #trace > 30 then table.remove(trace, 1) end
end
local on_event = core.on_event
core.on_event = function(kind, a, b, c, ...)
  if kind == "keypressed" or kind == "keyreleased" or kind == "mousepressed" then
    note(kind .. " " .. tostring(a) .. (kind == "mousepressed" and (" " .. tostring(b) .. "," .. tostring(c)) or ""))
  end
  return on_event(kind, a, b, c, ...)
end
local command = require "core.command"
local perform = command.perform
command.perform = function(name, ...)
  local r = perform(name, ...)
  note(name .. " -> " .. tostring(r))
  return r
end
local function last_events() return table.concat(trace, "\n") end
local function check(what, ok, detail)
  if ok then say("pass " .. what)
  else say("FAIL " .. what); if detail then say("      " .. tostring(detail):gsub("\n", "\n      ")) end end
  return ok
end
local function wait(fn, secs)
  local t = system.get_time()
  while system.get_time() - t < (secs or 10) do
    local ok, r = pcall(fn)
    if ok and r then return true end
    coroutine.yield(0.02)
  end
  return false
end
local function pause(secs)
  local t = system.get_time()
  while system.get_time() - t < secs do coroutine.yield(0.02) end
end
local function read_file(path)
  local f = io.open(path, "rb"); if not f then return nil end
  local s = f:read("a"); f:close(); return s
end
local function copy(name, to)
  local s = read_file(ROOT .. "/" .. name)
  local path = WORK .. "/" .. (to or name:match("([^/]*)$"))
  local f = io.open(path, "wb"); f:write(s); f:close()
  return path
end
local function open(path, line)
  local doc = core.open_doc(path)
  local view = core.root_view:open_doc(doc)
  core.set_active_view(view)
  doc:set_selection(line or 1, 1)
  coroutine.yield(0)
  return doc, view
end
local function panel_text()
  local v = J.panel_view(J.OUTPUT)
  return v and table.concat(v.doc.lines) or ""
end
local function line_of(doc, text)
  for i, l in ipairs(doc.lines) do if l:find(text, 1, true) then return i end end
end

-- The tests' own thread must run while another window has the focus:
-- Lite XL would otherwise wait for an event of its window for ever.
local wait_event = system.wait_event
system.wait_event = function(...)
  if select("#", ...) == 0 then return wait_event(0.05) end
  return wait_event(...)
end

-- ---- X: xdotool, and pictures ----------------------------------------------------
-- Run xdotool with WORDS; its output.
local function xdo(...)
  local out = J.capture({ "xdotool", ... })
  return out
end

-- Lite XL's window, at a known place and size.
system.set_window_size(1280, 860, 0, 0)
pause(0.5)
local WIN = (xdo("search", "--name", "Lite XL$")):match("(%d+)")
local WX, WY = 0, 0
do
  local geo = WIN and xdo("getwindowgeometry", "--shell", WIN) or ""
  WX = tonumber(geo:match("X=(%-?%d+)")) or 0
  WY = tonumber(geo:match("Y=(%-?%d+)")) or 0
end
check("Lite XL has a window on the test display", WIN ~= nil, "xdotool found no window named Lite XL")

-- Keys go to the window that has the focus (there is no window manager).
-- (no --sync: a window that has not taken the focus would wait for ever)
local function focus(win)
  xdo("windowfocus", win)
  pause(0.3)
end
-- This xdotool finds F9 in Xvfb's keyboard map at a level that needs Alt,
-- and holds Alt down with it: the F keys go as their key codes instead,
-- read from the map.
local codes = {}
do
  local map = J.capture({ "xmodmap", "-pke" })
  for code, first in map:gmatch("keycode%s+(%d+) = (%S+)") do
    if not codes[first] then codes[first] = code end
  end
end
local function press(k)
  local mods, last = k:match("^(.-)([^+]+)$")
  if last:match("^F%d+$") and codes[last] then k = mods .. codes[last] end
  xdo("key", k)
  pause(0.15)
end
-- A click at X, Y in Lite XL's window, and time for it to arrive.  Clicks
-- are kept apart, so two are never taken as a double click.
local function click(x, y)
  xdo("mousemove", tostring(math.floor(WX + x)), tostring(math.floor(WY + y)))
  pause(0.1)
  xdo("click", "1")
  pause(0.6)
end

-- A picture of the whole screen: NAME.png to look at, and its pixels.
local pictures = {}
local function picture(name)
  core.redraw = true
  pause(0.4)                       -- drawn, and shown
  local xwd = WORK .. "/" .. name .. ".xwd"
  local ppm = WORK .. "/" .. name .. ".ppm"
  local _, err, rc = J.capture({ "xwd", "-root", "-silent", "-out", xwd })
  if rc ~= 0 then return nil, "xwd: " .. err end
  _, err, rc = J.capture({ ROOT .. "/tests/tools/xwdpng", xwd, PICS .. "/" .. name .. ".png", ppm })
  if rc ~= 0 then return nil, "xwdpng: " .. err end
  os.remove(xwd)
  local data = read_file(ppm)
  os.remove(ppm)
  local w, h, at = data:match("^P6\n(%d+) (%d+)\n255\n()")
  local img = { w = tonumber(w), h = tonumber(h), at = at, data = data }
  table.insert(pictures, name)
  return img
end
-- The colour at X, Y of Lite XL's window: { r, g, b }.
local function pixel(img, x, y)
  x, y = math.floor(WX + x), math.floor(WY + y)
  if x < 0 or y < 0 or x >= img.w or y >= img.h then return { -1000, -1000, -1000 } end
  local i = img.at + (y * img.w + x) * 3
  return { img.data:byte(i, i + 2) }
end
local function near(p, c, tol)
  return math.abs(p[1] - c[1]) <= tol and math.abs(p[2] - c[2]) <= tol
     and math.abs(p[3] - c[3]) <= tol
end
-- How many pixels in the box X1..X2, Y1..Y2 of the window are colour C.
local function count(img, x1, y1, x2, y2, c, tol)
  local n = 0
  for y = math.floor(y1), math.floor(y2) - 1 do
    for x = math.floor(x1), math.floor(x2) - 1 do
      if near(pixel(img, x, y), c, tol or 12) then n = n + 1 end
    end
  end
  return n
end
local function rgb(c) return string.format("%d,%d,%d", math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5)) end

-- The processes of this test whose name (/proc/PID/comm) is NAME: { pid,
-- tty_nr }.  Another copy of the project may be running the same tests, so
-- only programs in this run's own folder count (/proc/PID/exe; one that has
-- ended has none).  x11.sh keeps a menu and a notty of another folder
-- running all the time, to hold this.
local OWN = WORK:gsub("/work$", "") .. "/"
local function processes(name)
  local list = {}
  for _, pid in ipairs(system.list_dir("/proc") or {}) do
    if pid:match("^%d+$") then
      local comm = read_file("/proc/" .. pid .. "/comm")
      local exe = ""
      if comm and comm:gsub("\n$", "") == name then
        local p = io.popen("readlink /proc/" .. pid .. "/exe 2>/dev/null")
        exe = p:read("*a")
        p:close()
      end
      if exe:sub(1, #OWN) == OWN then
        local stat = read_file("/proc/" .. pid .. "/stat") or ""
        -- after the name in brackets: state, ppid, pgrp, session, tty_nr
        local tty = stat:match("%) %S+ %d+ %d+ %d+ (%-?%d+)")
        table.insert(list, { pid = pid, tty = tonumber(tty) or 0 })
      end
    end
  end
  return list
end

local function sess() return J.debug_session() end
local function stopped()
  local s = sess()
  return s and s.snap and not s.running and not s.busy
end
local function stop_count() return sess() and sess().stop_count or 0 end
local function ended() return sess() == nil end
-- Press K in Lite XL and wait for the program to stop again, or end.
local function step(k)
  local s, n = sess(), stop_count()
  focus(WIN)
  press(k)
  return wait(function()
    return (s and s.ended) or (sess() and sess().stop_count > n and stopped())
  end, 20)
end

local function tests()
  -- ---- colours ---------------------------------------------------------------------
  local path = copy("tests/editor/colours.j10")
  local doc, view = open(path, 1)
  focus(WIN)
  pause(1.0)
  local img = assert(picture("colours"))
  -- the middle of the word WORD on the line holding TEXT, as a box
  local function word_box(text, word)
    local line = line_of(doc, text)
    local col = doc.lines[line]:find(word, 1, true)
    local x1, y = view:get_line_screen_position(line, col)
    local x2 = view:get_line_screen_position(line, col + #word)
    return x1, y, x2, y + view:get_line_height()
  end
  local kinds = {
    { "program colours", "program", "keyword",  "a keyword" },
    { "# colours:", "colours", "comment",       "a comment" },
    { "SIZE = 16", "16", "number",              "a number" },
    { '"hello"', '"hello"', "string",           "a string" },
    { "rbx n : i64", "i64", "keyword2",         "a type" },
    { "rbx n : i64", "rbx", "literal",          "a register" },
    { "mov SIZE, n", "mov", "function",         "an instruction" },
    { "je {", "je", "operator",                 "a jump" },
    { "        nop", "nop", "function",         "an asm block's instruction" },
  }
  for _, k in ipairs(kinds) do
    local x1, y1, x2, y2 = word_box(k[1], k[2])
    local c = style.syntax[k[3]]
    local n = count(img, x1, y1, x2, y2, c)
    check("colours in a real window: " .. k[4] .. " (" .. k[2] .. ") is drawn in the theme's "
          .. k[3] .. " colour", n >= 3,
          n .. " pixels of " .. rgb(c) .. " in the box " .. x1 .. "," .. y1 .. " to " .. x2 .. "," .. y2)
  end
  do
    -- the tint: right of the text, on the asm line and on the line below it
    local nop, close = line_of(doc, "        nop"), line_of(doc, "        nop") + 1
    local _, y1 = view:get_line_screen_position(nop, 1)
    local _, y2 = view:get_line_screen_position(close, 1)
    local x = view.position.x + view.size.x - 40
    local lh = view:get_line_height()
    local tinted, plain = pixel(img, x, y1 + lh / 2), pixel(img, x, y2 + lh / 2)
    local bg, t = style.background, style.text
    local want = {}
    for i = 1, 3 do want[i] = bg[i] + (t[i] - bg[i]) * 18 / 255 end
    check("colours in a real window: an asm block's raw lines are on a tinted background",
          near(plain, bg, 2) and near(tinted, want, 3) and not near(tinted, plain, 0),
          "the asm line " .. rgb(tinted) .. ", the line below " .. rgb(plain)
          .. ", wanted " .. rgb(want) .. " on " .. rgb(bg))
  end

  -- ---- a marked mistake -------------------------------------------------------------
  do
    local line = line_of(doc, "mov SIZE, n")
    doc:set_selection(line, 1)
    doc:insert(line, #doc.lines[line], "x")              -- mov SIZE, nx: no such name
    doc:set_selection(line, 5)
    focus(WIN)
    press("ctrl+s")
    local marked = wait(function() return J.line_marks(path, line) ~= nil end, 15)
    check("a mistake saved with Ctrl+S is marked", marked)
    pause(0.5)
    img = assert(picture("mistake"))
    local _, y = view:get_line_screen_position(line, 1)
    local lh = view:get_line_height()
    local red = style.error
    local gx = view.position.x
    local in_gutter = count(img, gx, y, gx + 3, y + lh, red, 4)
    check("a marked mistake: the gutter has the red mark on that line", in_gutter >= 3 * (lh - 2),
          in_gutter .. " pixels of " .. rgb(red))
    local x1 = view:get_line_screen_position(line, 5)
    local x2 = view:get_line_screen_position(line, #doc.lines[line])
    local under = count(img, x1, y + lh - 6, x2, y + lh, red, 4)
    check("a marked mistake: a red line runs under the text", under >= (x2 - x1) / 2,
          under .. " pixels of " .. rgb(red))
    local bx = view.position.x + view:get_gutter_width()
    local border = count(img, bx, y + lh - 2, view.position.x + view.size.x, y + lh + 2, red, 4)
    local message = J.line_marks(path, line)
    check("a marked mistake: the box with the message opens under the line",
          border >= 100 and message and message[1].msg:find("nx", 1, true),
          border .. " pixels of " .. rgb(red) .. " where the box's top edge goes")
    do
      -- the hint is longer than the view is wide: it wraps, and every
      -- line drawn fits in the box
      local rows, font = J.last_mark_box or {}, view:get_font()
      local room = view.position.x + view.size.x - (bx + math.floor(4 * SCALE)) - math.floor(4 * SCALE)
      local fits, longest = true, 0
      for _, r in ipairs(rows) do
        longest = math.max(longest, font:get_width(r.text))
        if font:get_width(r.text) > room then fits = false end
      end
      check("a marked mistake: a line longer than the view wraps in the box instead of being cut off",
            #rows > #J.mark_box_lines(message) and fits,
            #rows .. " lines drawn from " .. #J.mark_box_lines(message) .. ", the longest "
            .. longest .. " pixels in " .. room)
    end
    doc:undo()
    doc:save()
  end

  -- ---- the register panel and the lights, with real keys and clicks ---------------------
  do
    local bits = copy("tests/bits.j10")
    local bdoc, bview = open(bits, 1)
    J.breakpoints[bits] = { [33] = true }
    J.args_of[bits] = "4096"
    J.current_doc, J.current_view = bdoc, core.active_view
    focus(WIN)
    press("F9")
    local ok = wait(stopped, 30) and sess().snap.line == 33
    check("F9 pressed on the keyboard starts debugging and stops at the breakpoint", ok,
          panel_text():sub(-300) .. "\n" .. last_events())
    if not ok then return end
    check("F10 pressed on the keyboard goes to the next line",
          step("F10") and sess().snap.line == 34, sess() and sess().snap.line)
    img = assert(picture("registers"))
    do
      -- the breakpoint's dot on line 33: beside the number, not on it
      local _, y = bview:get_line_screen_position(33, 1)
      local lh, gx = bview:get_line_height(), bview.position.x
      local pad, gw = style.padding.x, bview:get_gutter_width()
      local beside = count(img, gx + 3, y, gx + pad, y + lh, style.error, 4)
      local on = count(img, gx + pad, y, gx + gw, y + lh, style.error, 4)
      check("the breakpoint's dot sits beside the line number, not on it", beside >= 12 and on == 0,
            beside .. " red pixels beside the number, " .. on .. " on it")
    end
    local panel = J.reg_panel()
    panel:build_rows()
    local at
    for i, r in ipairs(panel.rows) do if r.text:find("rbx  n ", 1, true) == 1 then at = i end end
    click(panel.position.x + 30, J.reg_row_y(at))
    local item = J.selected_item()
    check("a real click on a register's row chooses it for the lights",
          item and item.reg == "rbx" and panel.selected == at, item and item.text)
    pause(0.3)
    img = assert(picture("lights"))
    local hit
    for _, h in ipairs(panel.light_hits or {}) do if h.bit == 0 then hit = h end end
    check("the lights show the chosen register's bits", hit ~= nil and near(pixel(img, hit.x, hit.y),
          style.background3 or style.dim, 4), hit and rgb(pixel(img, hit.x, hit.y)))
    if hit then
      local flips = sess().flips or 0
      click(hit.x, hit.y)
      local flipped = wait(function() return (sess().flips or 0) > flips end, 5)
      check("a real click on a light flips the bit in the program",
            flipped and sess().snap.regs.rbx == 4097, sess() and sess().snap.regs.rbx)
      img = assert(picture("lights-flipped"))
      check("and the light is lit", near(pixel(img, hit.x, hit.y), style.accent, 4),
            rgb(pixel(img, hit.x, hit.y)) .. ", lit is " .. rgb(style.accent))
    end
    -- on to the je on line 39, and its ZF light: a click on the line puts
    -- the cursor there (the click on the panel made the panel active), and
    -- F8 sets a breakpoint, while stopped
    do
      local x, y = bview:get_line_screen_position(39, 5)
      click(x, y + bview:get_line_height() / 2)
    end
    check("a real click in the code puts the cursor there",
          core.active_view == bview and bdoc:get_selection() == 39, (bdoc:get_selection()))
    focus(WIN)
    press("F8")
    check("F8 pressed on the keyboard sets a breakpoint", J.breakpoints[bits][39])
    wait(function() return not sess().busy end, 5)
    pause(0.3)
    check("F9 pressed again continues to the next breakpoint",
          step("F9") and sess().snap.line == 39, sess() and sess().snap.line)
    pause(0.3)
    local zf
    for _, h in ipairs(panel.light_hits or {}) do if h.flag == "ZF" then zf = h end end
    if zf then
      local flips = sess().flips or 0
      click(zf.x, zf.y)
      wait(function() return (sess().flips or 0) > flips end, 5)
      check("a real click on the ZF light clears ZF in the program",
            (sess().snap.eflags >> 6) & 1 == 0, sess().snap.eflags)
      img = assert(picture("flags-flipped"))
    else
      check("the flags row has a ZF light", false)
    end
    do
      -- the jump's row is longer than the panel is wide: it wraps, and
      -- every line drawn fits
      panel:build_rows()
      panel:lay_out()
      local room = panel.size.x - 2 * style.padding.x
      local wrapped, fits = false, true
      for i, lines in ipairs(panel.lines) do
        if #lines > 1 then wrapped = true end
        for _, t in ipairs(lines) do
          if style.code_font:get_width(t) > room then fits = false end
        end
      end
      check("a row longer than the register panel is wide wraps instead of being cut off",
            wrapped and fits)
      assert(picture("panel-wrapped"))
    end
    focus(WIN)
    press("shift+F5")
    check("Shift+F5 pressed on the keyboard ends the session", wait(ended, 10))
  end

  -- ---- dragging the panel ----------------------------------------------------------------
  do
    local panel = J.reg_panel()
    open(path, 1)
    pause(0.5)
    local w0 = panel.size.x
    -- on the panel's side of the line: on the code's side, the code's
    -- scroll bar takes the click (Lite XL's own rule)
    local x = panel.position.x + 2
    local y = panel.position.y + panel.size.y / 2
    xdo("mousemove", tostring(math.floor(WX + x)), tostring(math.floor(WY + y)))
    pause(0.2)
    xdo("mousedown", "1")
    pause(0.1)
    for dx = 20, 200, 20 do
      xdo("mousemove", tostring(math.floor(WX + x - dx)), tostring(math.floor(WY + y)))
      pause(0.03)
    end
    xdo("mouseup", "1")
    pause(1.0)
    local w1 = panel.size.x
    check("dragging the line beside the register panel 200 pixels to the left makes it 200 wider",
          math.abs(w1 - w0 - 200) <= 4, "from " .. w0 .. " to " .. w1)
    pause(1.0)
    check("and it stays that wide", math.abs(panel.size.x - w1) <= 1, panel.size.x)
    assert(picture("dragged"))
  end

  -- ---- F5 and F9 on a full-screen program, in xfce4-terminal ------------------------------
  config.plugins.jp10.terminal = nil
  local menu = copy("tests/menu.j10")
  local mdoc = open(menu, 1)
  J.args_of[menu] = ""
  J.breakpoints[menu] = {}
  J.current_doc, J.current_view = mdoc, core.active_view
  local function window(name)
    local id
    wait(function()
      id = (xdo("search", "--name", name)):match("(%d+)")
      return id
    end, 20)
    return id
  end
  -- every window's name, for the details of a failure
  local function windows()
    local t = {}
    for id in xdo("search", "--name", "."):gmatch("%d+") do
      table.insert(t, id .. " " .. (xdo("getwindowname", id):gsub("\n", "")))
    end
    return table.concat(t, "\n")
  end
  local function gone(name)
    return wait(function() return (xdo("search", "--name", name)):match("%d+") == nil end, 10)
  end
  do
    focus(WIN)
    press("F5")
    local term = window("^menu$")
    check("F5 on a program that uses term opens an xfce4-terminal window", term ~= nil,
          panel_text():sub(-300) .. "\nthe windows:\n" .. windows())
    if not term then return end
    pause(1.5)
    assert(picture("term-f5"))
    focus(term)
    press("Down")
    press("Return")
    local done = wait(function() return panel_text():find("exited with", 1, true) end, 20)
    check("keys typed in the window reach the program, and the panel gives its status",
          done and panel_text():find("exited with 0", 1, true), panel_text():sub(-300))
    pause(0.5)
    assert(picture("term-f5-end"))
    -- (Lite XL kills a process whose object is collected: collect now)
    collectgarbage("collect")
    collectgarbage("collect")
    pause(1.0)
    check("the window stays open at the end, waiting for Enter", window("^menu$") ~= nil,
          "the windows:\n" .. windows())
    focus(term)
    press("Return")
    check("Enter closes it", gone("^menu$"))
  end
  do
    focus(WIN)
    press("F9")
    local term = window("^menu \\(debugging\\)$")
    local ok = term and wait(stopped, 30)
    check("F9 on a program that uses term debugs it with its input and output in an xfce4-terminal window",
          ok, panel_text():sub(-300))
    if not ok then return end
    pause(1.0)
    assert(picture("term-f9"))
    do
      -- the program has the window's terminal as its controlling terminal:
      -- gdb could set it, so it gave no warning in the window
      -- (the menu run before under F5 may still be ending)
      wait(function() return #processes("menu") == 1 end, 10)
      local menus = processes("menu")
      check("under F9 the program's controlling terminal is the window's, so gdb gives no warning there",
            #menus == 1 and menus[1].tty ~= 0,
            #menus .. " processes named menu" .. (menus[1] and (", tty " .. menus[1].tty) or ""))
    end
    check("the window's own notty is running, and is the only one counted", #processes("notty") == 1,
          #processes("notty") .. " running")
    check("the register panel works as always: it shows start's line",
          J.reg_panel().rows[1] ~= nil and sess().snap.line ~= nil)
    step("F9")
    pause(1.0)
    focus(term)
    press("Down")
    press("Return")
    check("keys typed in the window reach the program under the debugger, and it ends",
          wait(ended, 20) and panel_text():find("exited with 0", 1, true), panel_text():sub(-300))
    check("the window closes when the session ends", gone("^menu \\(debugging\\)$"))
    -- and once more, ended with Shift+F5
    focus(WIN)
    press("F9")
    term = window("^menu \\(debugging\\)$")
    ok = term and wait(stopped, 30)
    focus(WIN)
    press("shift+F5")
    check("Shift+F5 ends the session and closes the window",
          ok and wait(ended, 10) and gone("^menu \\(debugging\\)$"))
    pause(0.5)
    check("nothing is left of the window: no notty is running", #processes("notty") == 0,
          #processes("notty") .. " running")
  end
end

local ok, err = xpcall(tests, debug.traceback)
if not ok then check("the tests in a real window ran to their end", false, err) end
say("pictures " .. table.concat(pictures, " "))
say("done")
OUT:close()
core.quit(true)
