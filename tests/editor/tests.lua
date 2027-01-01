-- =============================================================================
--  tests.lua - the editor's tests, run inside the real Lite XL (stage 6)
-- =============================================================================
--  tests/editor/run.sh starts Lite XL with no visible window, a user folder of
--  its own, and this file.  Every check writes "pass WHAT" or "FAIL WHAT" and
--  the details to $JP10_EDITOR_OUT; the shell turns them into test results.
--  Keys are pressed as Lite XL's own events, so the key lists, their order
--  and the predicates are tested too, not only the functions behind them.
--
--  $JP10_EDITOR_WORK holds copies of the programs (the tests change them),
--  and $JP10_EDITOR_ROOT is the project.
-- =============================================================================
local core    = require "core"
local command = require "core.command"
local config  = require "core.config"
local keymap  = require "core.keymap"

local OUT = io.open(os.getenv("JP10_EDITOR_OUT"), "w")
local WORK = os.getenv("JP10_EDITOR_WORK")
local ROOT = os.getenv("JP10_EDITOR_ROOT")
local J = require "plugins.jp10"

local function say(s) OUT:write(s, "\n"); OUT:flush() end

-- Every command performed, with the active view, for failures that depend
-- on timing.
local trace = {}
local perform = command.perform
command.perform = function(name, ...)
  local v = core.active_view
  local r = perform(name, ...)
  table.insert(trace, string.format("%.3f %s in %s -> %s", system.get_time(), name,
    v == core.command_view and "the prompt" or tostring(v and v:get_name()), tostring(r)))
  if #trace > 40 then table.remove(trace, 1) end
  return r
end
local function last_commands() return table.concat(trace, "\n") end
local function check(what, ok, detail)
  if ok then say("pass " .. what)
  else say("FAIL " .. what); if detail then say("      " .. tostring(detail):gsub("\n", "\n      ")) end end
  return ok
end

-- Wait (giving the editor its turns) until FN is true, or SECS pass.
local function wait(fn, secs)
  local t = system.get_time()
  while system.get_time() - t < (secs or 10) do
    local ok, r = pcall(fn)
    if ok and r then return true end
    coroutine.yield(0.02)
  end
  return false
end
-- Wait until VIEW stands still where it is going: it has looked at the text and
-- the cursor as they are now, and has scrolled there.  Lite XL scrolls a step
-- with each picture, so on a busy computer it takes any time.
local function still(view)
  local looked, update = false, view.update
  view.update = function(...) update(...); looked = true end
  local there = wait(function()
    return looked and view.scroll.x == view.scroll.to.x and view.scroll.y == view.scroll.to.y
  end, 20)
  view.update = nil             -- its kind's own again
  return there
end
local function pause(secs) local t = system.get_time(); while system.get_time() - t < secs do coroutine.yield(0.02) end end

-- Press a key the way Lite XL gets it: "ctrl+shift+f5", "f2", "return".
local MOD = { ctrl = "left ctrl", shift = "left shift", alt = "left alt" }
local function key(stroke)
  local parts = {}
  for p in stroke:gmatch("[^+]+") do table.insert(parts, p) end
  for i = 1, #parts - 1 do core.on_event("keypressed", MOD[parts[i]]) end
  core.on_event("keypressed", parts[#parts])
  core.on_event("keyreleased", parts[#parts])
  for i = #parts - 1, 1, -1 do core.on_event("keyreleased", MOD[parts[i]]) end
  coroutine.yield(0)
end
local function type_text(s) core.on_event("textinput", s); coroutine.yield(0) end

-- The command a key would run in the active view.
local function command_for(stroke)
  for _, name in ipairs(keymap.map[stroke] or {}) do
    local c = command.map[name]
    if c and c.predicate() then return name end
  end
end

local function read_file(path)
  local f = io.open(path, "rb"); if not f then return nil end
  local s = f:read("a"); f:close(); return s
end
local function copy(name, to)
  local s = read_file(ROOT .. "/" .. name)
  local f = io.open(WORK .. "/" .. (to or name:match("([^/]*)$")), "wb"); f:write(s); f:close()
  return WORK .. "/" .. (to or name:match("([^/]*)$"))
end

local function open(path, line, col)
  local doc = core.open_doc(path)
  local view = core.root_view:open_doc(doc)
  core.set_active_view(view)
  if line then doc:set_selection(line, col or 1) end
  coroutine.yield(0)
  return doc, view
end

-- The line of DOC holding TEXT (the first), or nil.
local function line_of(doc, text)
  for i, l in ipairs(doc.lines) do if l:find(text, 1, true) then return i end end
end
local function put_cursor_on(doc, text, word)
  local i = line_of(doc, text)
  local c = doc.lines[i]:find(word, 1, true)
  doc:set_selection(i, c + 1)
  return i, c + 1
end

local function panel_text()
  local v = J.panel_view(J.OUTPUT)
  return v and table.concat(v.doc.lines) or ""
end
local function errors_logged()
  local list = {}
  for _, item in ipairs(core.log_items) do
    if item.level == "ERROR" or (item.text or ""):find("traceback") then
      table.insert(list, item.text)
    end
  end
  return list
end
-- Lua errors from the plugin or the tests (other plugins log their own
-- warnings, which are not ours)
local function lua_errors()
  local list = {}
  for _, item in ipairs(core.log_items) do
    -- (every logged error carries a traceback in its info: look at the text)
    local t = item.text or ""
    if (t:find("jp10", 1, true) or t:find("tests.lua", 1, true))
       and (t:find("attempt to") or t:find("%.lua:%d+:")) then
      table.insert(list, item.text)
    end
  end
  return list
end
local function rows_text(doc, line)
  local t = {}
  for _, r in ipairs(J.reg_rows(doc, line, true)) do table.insert(t, r.text) end
  return table.concat(t, "\n")
end

say("version " .. VERSION)

-- The first half's tests; JP10_EDITOR_ONLY=debug leaves them out (while
-- working on the debugger).
local function first_half()

-- ---- the plugin loads -----------------------------------------------------------
check("the plugin loads with no error", #lua_errors() == 0, table.concat(lua_errors(), "\n"))
check("the register panel is docked", wait(function() return J.reg_panel() ~= nil end))

-- ---- the word lists are the translator's ------------------------------------------
do
  local src = read_file(ROOT .. "/src/parse.c")
  local function c_list(name)
    local body = src:match(name .. "%[%] = {(.-)}")
    local t = {}
    for w in (body or ""):gmatch('"([^"]+)"') do if w ~= "_" then table.insert(t, w) end end
    return table.concat(t, " ")
  end
  local w = J.syntax_words
  check("the colours know every keyword of src/parse.c",
        table.concat(w.keywords, " ") == c_list("keywords"), c_list("keywords"))
  local ops = c_list("one_operand_ops") .. " " .. c_list("two_operand_ops")
  check("the colours know every instruction of src/parse.c",
        table.concat(w.instructions, " ") == ops, ops)
  local symbols = require("core.syntax").get("a.j10").symbols
  check("the colours know ask and asks", symbols.ask == "keyword" and symbols.asks == "keyword")
  check("the colours know every jump of src/parse.c",
        table.concat(w.jumps, " ") == c_list("jump_words"), c_list("jump_words"))
end

-- ---- after ask, the system calls ----------------------------------------------------
do
  local path = WORK .. "/asked.j10"
  local f = io.open(path, "wb")
  f:write("program asked\n\nfunctions\n    start()\n\ncode\nfunction start {\n    ask wri\n    call wri\n    # ask wri\n}\n"); f:close()
  local doc = open(path)
  local function offered(line)
    doc:set_selection(line, #doc.lines[line], line, #doc.lines[line])
    local n, found = 0, false
    for _, item in pairs(J.system_calls.items) do
      n = n + 1
      found = found or item.text == "write" and item.info == "system call 1"
    end
    return n, found
  end
  if check("Lite XL's completion has the system calls", wait(function() return J.system_calls ~= nil end)) then
    local want = select(2, ("\n" .. read_file(ROOT .. "/lib/syscalls.j10")):gsub("\nsyscall ", ""))
    local n, found = offered(8)
    check("after ask it offers every system call", n == want and found, n .. " of " .. want)
    check("after call, and in a comment, it offers none", offered(9) == 0 and offered(10) == 0)
  end
end

-- ---- where an instruction can stand, the instructions ---------------------------------
do
  local path = WORK .. "/worded.j10"
  local text = {
    { "program worded" },
    { "" },
    { "data    ucomi", "none" },
    { "" },
    { "functions" },
    { "    start()" },
    { "    ucomi", "none" },
    { "" },
    { "code" },
    { "ucomi", "none" },
    { "function start {" },
    { "    ucomi", "all" },
    { "ucomi", "all" },
    { "    je { ucomi", "all" },
    { "    } ucomi", "jumps" },
    { "    mov ucomi", "none" },
    { "    # ucomi", "none" },
    { "    # { ucomi", "none" },
    { '    call print("{ ucomi', "none" },
    { "    cmp '{', ucomi", "none" },
    { '    call print("\\"{") ucomi', "none" },
    { "    cmp '#', x { ucomi", "all" },
    { '    call print("}")' },
    { "    ucomi", "all" },
    { "    asm {" },
    { "        ucomi", "none" },
    { "    }" },
    { "    ucomi", "all" },
    { "    } } }" },
    { "}" },
    { "ucomi", "none" },
  }
  local f = io.open(path, "wb")
  for _, l in ipairs(text) do f:write(l[1], "\n") end
  f:close()
  local doc = open(path)
  local count = { none = 0, jumps = #J.words.jumps, all = 0 }
  for _ in pairs(J.words.about) do count.all = count.all + 1 end
  local function offered(line)
    local col = #doc.lines[line]
    doc:set_selection(line, col, line, col)
    local t, n = {}, 0
    for _, item in pairs(J.instructions.items) do n = n + 1; t[item.text] = item.info end
    return n, t
  end
  if check("Lite XL's completion has the instructions", wait(function() return J.instructions ~= nil end)) then
    check("there are 38 instructions, 16 jumps and 5 words that are refused", count.all == 59, count.all)
    local n, t = offered(12)
    check("at the start of a line it offers ucomisd, with what it does",
          t.ucomisd == "compares b with a, f64, for the jump after it", t.ucomisd)
    check("a jump too, and what to write for a word that is refused",
          t.jl == "b less than a, signed" and t.ud2 == "write trap, which is that instruction.", t.ud2)
    n, t = offered(15)
    check("after a } it offers a jump, and no instruction", t.jl ~= nil and t.ucomisd == nil)
    local wrong = {}
    for k, l in ipairs(text) do
      if l[2] then
        n = offered(k)
        if n ~= count[l[2]] then table.insert(wrong, k .. " " .. l[1] .. ": " .. n .. ", not " .. count[l[2]]) end
      end
    end
    check("and nothing where no instruction can stand", #wrong == 0, table.concat(wrong, "\n"))
  end
end

-- ---- colours ------------------------------------------------------------------------
do
  local path = copy("tests/asm_block.j10")
  local doc = open(path)
  -- the type of the token that is TEXT (tokens keep the spaces before them)
  -- (a line is coloured from the state the line above leaves, so the
  -- lines above it are asked for first, as drawing the file does)
  local function type_of(line, text)
    for k = 1, line - 1 do doc.highlighter:get_line(k) end
    local toks = doc.highlighter:get_line(line).tokens
    for i = 1, #toks, 2 do
      if toks[i + 1]:gsub("^%s+", ""):gsub("%s+$", "") == text then return toks[i] end
    end
  end
  local function first_line(pat)
    for i, l in ipairs(doc.lines) do if l:match(pat) then return i end end
  end
  local asm_line = first_line("^%s*asm%f[^%w_]")
  local raw = asm_line and asm_line + 1
  -- JP10's own words, in wc
  local wc = core.open_doc(copy("tests/wc.j10", "colours.j10"))
  local function wc_type(line, text)
    for k = 1, line - 1 do wc.highlighter:get_line(k) end
    local toks = wc.highlighter:get_line(line).tokens
    for i = 1, #toks, 2 do
      if toks[i + 1]:gsub("^%s+", ""):gsub("%s+$", "") == text then return toks[i] end
    end
  end
  check("an instruction is coloured as one", wc_type(26, "mov") == "function", wc_type(26, "mov"))
  check("a jump is coloured as one", wc_type(28, "jne") == "operator", wc_type(28, "jne"))
  check("a keyword is coloured as one", wc_type(22, "function") == "keyword", wc_type(22, "function"))
  check("a type is coloured as one", wc_type(23, "i32") == "keyword2", wc_type(23, "i32"))
  check("a register is coloured as one", wc_type(23, "rax") == "literal", wc_type(23, "rax"))
  check("a number is coloured as one", wc_type(28, "1") == "number", wc_type(28, "1"))
  check("a character is coloured as a string", wc_type(27, "'\\n'") == "string", wc_type(27, "'\\n'"))
  check("a comment is coloured as one", type_of(1, (doc.lines[1]:gsub("\n", ""))) == "comment")
  local gas_word = raw and doc.lines[raw]:match("^%s*(%S+)")
  check("the raw lines of an asm block are coloured as GAS: the mnemonic",
        raw and type_of(raw, gas_word) == "function",
        raw and (gas_word .. " is " .. tostring(type_of(raw, gas_word))))
  local reg = raw and doc.lines[raw]:match("(%%[%a][%w]*)")
  check("the raw lines of an asm block are coloured as GAS: a %register",
        reg and type_of(raw, reg) == "literal", reg and tostring(type_of(raw, reg)))
  check("the raw lines of an asm block have their own background",
        raw and J.asm_lines(doc)[raw] and not J.asm_lines(doc)[asm_line])
  local after = asm_line and first_line("^%s*}%s*$")
  local next_code
  for i = (after or 1) + 1, #doc.lines do if doc.lines[i]:match("^%s+[%a]") then next_code = i; break end end
  local word = next_code and doc.lines[next_code]:match("^%s*([%a]+)")
  check("after the asm block's } the colours are JP10's again",
        next_code and type_of(next_code, word) ~= nil and type_of(next_code, word) ~= "normal",
        tostring(word) .. " is " .. tostring(word and type_of(next_code, word)))
end

-- ---- a file only opened, checked, built and run is unchanged ---------------------
local wc_path = copy("tests/wc.j10")
local wc_bytes = read_file(wc_path)
do
  local doc = open(wc_path, 27, 1)
  J.check_file(wc_path)
  wait(function() return (J.checked_count or 0) > 0 end)
  key("f7")
  check("F7 builds: the output panel says so",
        wait(function() return panel_text():find("built wc", 1, true) end, 20), panel_text())
  check("the built program is there", wait(function() return read_file(WORK .. "/wc") ~= nil end, 3),
        io.popen("ls -l '" .. WORK .. "'"):read("a") .. panel_text() .. last_commands())
  key("shift+f7")
  check("Shift+F7 builds with --check",
        wait(function() return panel_text():find("jp10 build --check wc.j10", 1, true)
                           and panel_text():find("built wc", 1, true) end, 20), panel_text())
  -- run with arguments: the prompt
  local active = core.active_view and core.active_view:get_name()
  if core.active_view == core.command_view then active = "the prompt " .. tostring(core.command_view.label) end
  key("ctrl+shift+f5")
  if not check("Ctrl+Shift+F5 asks for the arguments", core.active_view == core.command_view,
               "the active view was " .. tostring(active) .. ", the command "
               .. tostring((command_for("ctrl+shift+f5"))) .. "\n" .. last_commands()) then
    error("the prompt did not open: the tests after it would type into the code")
  end
  type_text("wc.j10")
  key("return")
  local want = io.popen("cd '" .. WORK .. "' && ./wc wc.j10"):read("a")
  check("the program runs with its arguments, and its output is in the panel",
        wait(function() return panel_text():find(want, 1, true)
                           and panel_text():find("exited with 0", 1, true) end, 20), panel_text())
  core.set_active_view(J.current_view)
  key("f5")
  check("F5 runs again with the last arguments",
        wait(function() return select(2, panel_text():gsub("%$ %./wc wc%.j10", "")) == 1
                           and panel_text():find("exited with 0", 1, true) end, 20), panel_text())
  check("the text of a file opened, checked, built and run is unchanged",
        read_file(wc_path) == wc_bytes and J.doc_text(doc) == wc_bytes and not doc:is_dirty())
  -- the panel cannot be typed into, and Enter on a place goes there
  local pv = J.panel_view(J.OUTPUT)
  local before = panel_text()
  core.set_active_view(pv)
  type_text("typed")
  key("backspace")
  key("ctrl+z")
  key("ctrl+v")
  check("the output panel cannot be typed into, deleted from, pasted into or undone",
        panel_text() == before, panel_text())
  J.append_panel(J.OUTPUT, wc_path .. ":14: error: an example\n")
  pv.doc:set_selection(#pv.doc.lines - 1, 1)
  core.set_active_view(pv)
  key("return")
  check("Enter on an output line that names a place goes there",
        wait(function() return core.active_view.doc == doc and doc:get_selection() == 14 end, 3),
        tostring(core.active_view.doc and core.active_view.doc.filename) .. " "
        .. tostring((core.active_view.doc:get_selection())))
end

-- ---- input -----------------------------------------------------------------------------
do
  local path = copy("tests/cat.j10")
  local doc = open(path, 1, 1)
  key("ctrl+shift+f5")
  type_text("")
  core.command_view:set_text("")
  key("return")
  check("cat runs, reading from a pipe", wait(function()
    return J.job() and J.job().proc:running() end, 20), panel_text())
  core.set_active_view(J.current_view)
  key("ctrl+alt+i")
  check("Ctrl+Alt+I opens the input prompt", core.active_view == core.command_view)
  type_text("first line")
  key("return")
  check("Enter sends the line, and the program reads it",
        wait(function() return select(2, panel_text():gsub("first line", "")) >= 2 end, 5), panel_text())
  check("the prompt stays open for the next line",
        wait(function() return core.active_view == core.command_view end, 3))
  type_text("second")
  key("return")
  wait(function() return core.active_view == core.command_view end, 3)
  key("ctrl+d")
  check("Ctrl+D ends the input, and the program ends",
        wait(function() return panel_text():find("exited with 0", 1, true) end, 5), panel_text())
  -- "< FILE" gives it a file instead
  core.set_active_view(J.current_view)
  key("ctrl+shift+f5")
  core.command_view:set_text("< cat.j10")
  key("return")
  check("arguments ending in < FILE give the program that file to read",
        wait(function() return panel_text():find("program cat", 1, true)
                           and panel_text():find("exited with 0", 1, true) end, 20), panel_text())
end

-- How long this program has stood in line for a core so far, in seconds: what
-- others on a busy computer take from it.  0 where Linux does not count it.
local function in_line()
  local f = io.open("/proc/self/schedstat"); if not f then return 0 end
  local s = f:read("a"); f:close()
  return (tonumber(s:match("^%d+ (%d+)")) or 0) / 1e9
end

-- ---- a program that never ends -----------------------------------------------------
do
  local path = copy("tests/editor/yes.j10")
  open(path, 1, 1)
  key("f5")
  check("a program that prints without end runs",
        wait(function() return J.job() and J.job().proc:running() end, 20), panel_text())
  -- the editor keeps its turns while it prints: how long one takes, by the
  -- clock, but for the time it waited for a core
  local worst, last, t0, line = 0, system.get_time(), system.get_time(), in_line()
  while system.get_time() - t0 < 3 do
    coroutine.yield(0)
    local now, line_now = system.get_time(), in_line()
    worst = math.max(worst, now - last - (line_now - line))
    last, line = now, line_now
  end
  local pv = J.panel_view(J.OUTPUT)
  check("the editor does not freeze while a program prints without end",
        worst < 0.25, string.format("the longest turn was %.3f s, without the wait for a core", worst))
  check("the output panel keeps only the last 10,000 lines",
        #pv.doc.lines <= config.plugins.jp10.output_lines + 2, #pv.doc.lines .. " lines")
  check("the output panel says it dropped lines",
        pv.doc.lines[1]:find("earlier lines dropped", 1, true) ~= nil, pv.doc.lines[1])
  collectgarbage()
  check("memory stays small while a program prints without end",
        collectgarbage("count") < 256 * 1024, string.format("%.0f KB", collectgarbage("count")))
  core.set_active_view(J.current_view)
  key("shift+f5")
  check("Shift+F5 stops a program that never ends",
        wait(function() return panel_text():find("stopped\n", 1, true)
                           and not (J.job() and J.job().proc:running()) end, 5),
        panel_text():sub(-200))
end

-- ---- marks --------------------------------------------------------------------------------
do
  local path = copy("tests/wc.j10", "wcbad.j10")
  local doc = open(path)
  -- a name nothing declares, and a register that is destroyed
  local i = line_of(doc, "mov at[0], c")
  doc:insert(i, 1, "        add nothing, c\n")
  doc:save()
  check("saving runs jp10 check and jp10 names: a mark on the line",
        wait(function() return J.line_marks(path, i) ~= nil end, 10),
        "marks: " .. tostring(J.marks[path] and #J.marks[path]))
  local list = J.line_marks(path, i) or {}
  local box = {}
  for _, r in ipairs(J.mark_box_lines(list)) do table.insert(box, r.text) end
  box = table.concat(box, "\n")
  check("the whole message can be read, with the line that says what to do",
        box:find("nothing", 1, true) and box:find("\n    ", 1, true), box)
  doc:set_selection(1, 1)
  core.set_active_view(J.current_view)
  key("f4")
  check("F4 goes to the next mistake", doc:get_selection() == i, doc:get_selection())
  doc:insert(1, 1, "# a line above\n")
  check("a mark follows its line when lines are added above it",
        J.line_marks(path, i + 1) ~= nil and J.line_marks(path, i) == nil)
  doc:set_selection(#doc.lines, 1)
  key("shift+f4")
  check("Shift+F4 goes back to it", doc:get_selection() == i + 1, doc:get_selection())
  -- the register panel says its information is old
  wait(function() return doc.jp10_info and doc.jp10_info.id == doc:get_change_id() end, 10)
  local rows = rows_text(doc, i + 2)
  check("with a mistake in the text, the register panel says its information is old",
        rows:find("^old: ") ~= nil, rows)
  doc:remove(i + 1, 1, i + 2, 1)
  doc:remove(1, 1, 2, 1)
  wait(function() return doc.jp10_info and doc.jp10_info.id == doc:get_change_id() end, 10)
  rows = rows_text(doc, 27)
  check("once it is fixed, the panel is current again", rows:find("old:") == nil, rows)
  doc:save()
end

-- ---- the register panel ----------------------------------------------------------------
do
  local doc = open(wc_path, 27, 9)
  wait(function() return doc.jp10_info and doc.jp10_info.id == doc:get_change_id() end, 10)
  local rows = rows_text(doc, 27)
  check("the panel shows the state at the cursor's line, from jp10 regs",
        rows:find("rax%s+c%s+i32%s+good%s+line 26") ~= nil, rows)
  check("a register with no value says so, with no number", rows:find("empty: rbx", 1, true) ~= nil, rows)
  check("the panel shows the real instructions for the line",
        rows:find("line 27: cmp '\\n', c", 1, true) and rows:find("cmpl $10, %eax", 1, true), rows)
  rows = rows_text(doc, 28)
  check("on a jump, a row says in words what it does, from the compare",
        rows:find("jne: skips the rest of line 28 when c is not '\\n'", 1, true) ~= nil, rows)
  rows = rows_text(doc, 40)
  check("on a jump at the bottom of a loop, a row says where it goes back to",
        rows:find("jne: goes back to line 26 when left is not 0", 1, true) ~= nil, rows)
  rows = rows_text(doc, 27)
  check("a line with no jump has no such row", not rows:find(": skips", 1, true), rows)
  rows = rows_text(doc, 63)
  check("destroyed flags say by which line, and that no jump may use them",
        rows:find("flags  destroyed by line 62", 1, true) and rows:find("no jump", 1, true), rows)
  check("a destroyed register says by which line and why",
        rows:find("rdx%s+%-%s+destroyed%s+line 58%s+the arguments of read"), rows)
  -- unsaved text
  local i = line_of(doc, "cmp '\\n', c")
  doc:insert(i, 1, "        mov 7, c\n")
  wait(function() return doc.jp10_info and doc.jp10_info.id == doc:get_change_id() end, 10)
  rows = rows_text(doc, i + 1)
  check("the panel follows unsaved text", rows:find("rax%s+c%s+i32%s+good%s+line " .. i), rows)
  doc:undo()
  check("undo puts the text back", J.doc_text(doc) == wc_bytes)
  -- the panel cannot be typed into
  local panel = J.reg_panel()
  core.set_active_view(panel)
  type_text("x")
  check("the register panel cannot be typed into, and the code is not changed",
        J.doc_text(doc) == wc_bytes)
  core.set_active_view(J.current_view)
  -- the lights, dark, while nothing is debugged
  panel:build_rows()
  local kinds, line = {}, nil
  for _, r in ipairs(panel.rows) do
    if r.kind then table.insert(kinds, r.kind) end
    if r.text == "Lights: press F9 to start debugging" then line = true end
  end
  check("while nothing is debugged the panel shows where the lights will be, with how to light them",
        table.concat(kinds, " ") == "flags bits bits" and line, table.concat(kinds, " "))
  local lit = 0
  for _, r in ipairs(panel.rows) do if r.kind and r.lights then lit = lit + 1 end end
  check("and every light is dark", lit == 0)
  -- the name under the cursor selects its row
  local cl = line_of(doc, "cmp '\\n', c")
  doc:set_selection(cl, #doc.lines[cl] - 1)        -- on the c at the end
  panel:build_rows()
  check("the name under the cursor selects its row",
        panel.selected and panel.rows[panel.selected].text:find("^rax  c ") ~= nil)
  key("ctrl+alt+h")
  panel:build_rows()
  local hidden = true
  for _, r in ipairs(panel.rows) do if r.text:find("^empty:") then hidden = false end end
  check("Ctrl+Alt+H hides the registers with no name", hidden)
  key("ctrl+alt+h")
  -- Enter on a row goes to the line it names
  panel:build_rows()
  for k, r in ipairs(panel.rows) do if r.text:find("^rax  c ") then panel.selected = k end end
  core.set_active_view(panel)
  key("return")
  check("Enter on a register's row goes to the line that wrote it",
        wait(function() return core.active_view.doc == doc and doc:get_selection() == 26 end, 3),
        tostring((doc:get_selection())))
end

-- ---- the declare key --------------------------------------------------------------------------
local decl_src = read_file(ROOT .. "/tests/editor/decl.j10")
local function declare_case(what, on_text, word, entry, want_line, want_text)
  local path = WORK .. "/decl.j10"
  local f = io.open(path, "wb"); f:write(decl_src); f:close()
  local doc, view = open(path)
  doc:reset()
  doc:load(path)
  coroutine.yield(0)
  local cl, cc
  if word then cl, cc = put_cursor_on(doc, on_text, word)
  else cl = line_of(doc, on_text); cc = 1; doc:set_selection(cl, cc) end
  local cursor_text = doc.lines[cl]
  local still_before = still(view)      -- it scrolls to the cursor
  local _, y_before = view:get_line_screen_position(cl)
  key("f2")
  if not wait(function() return core.active_view == core.command_view end, 10) then
    return check("the declare key: " .. what, false, "the prompt did not open")
  end
  type_text(entry)
  key("return")
  wait(function() return core.active_view ~= core.command_view end, 3)
  local still_after = still(view)
  local got = doc.lines[want_line] and doc.lines[want_line]:gsub("\n$", "")
  local nl, nc = doc:get_selection()
  local _, y_after = view:get_line_screen_position(nl)
  local same_place = still_before and still_after and doc.lines[nl] == cursor_text and nc == cc and math.abs(y_after - y_before) < 1
  check("the declare key: " .. what, got == want_text,
        "line " .. want_line .. " is " .. tostring(got) .. ", wanted " .. want_text)
  check("the declare key: " .. what .. ": the cursor and the view stay where they were", same_place,
        string.format("cursor %d:%d (%s), screen y %.0f -> %.0f%s", nl, nc, doc.lines[nl], y_before, y_after,
                      still_before and still_after and "" or ", and it never stood still"))
  doc:undo()
  check("the declare key: " .. what .. ": one undo takes it away", J.doc_text(doc) == decl_src)
  doc:save()
end
declare_case("const, when there is no const section yet: it is made in its place",
             "add STEP, r", "STEP", "const STEP = 1", 4, "const   STEP = 1")
declare_case("data, at the end of its section, indented like the entries above",
             "add limit, r", "limit", "data limit : i64 = 10", 5, "        limit : i64 = 10")
declare_case("buffers, a new section before functions",
             "lea buf, k", "buf", "buffers buf : u8[16]", 6, "buffers buf : u8[16]")
declare_case("text, a new section before functions",
             "lea greeting, k", "greeting", 'text greeting = "hi"', 6, 'text    greeting = "hi"')
declare_case("use, after the program line",
             "    return r", nil, "use print", 3, "use print")
declare_case("regs, at the end of the function's regs",
             "lea buf, k", "k", "regs rbx k : i64", 16, "          rbx k : i64")
declare_case("stack, a new list after the function's regs",
             "mov k, keep", "keep", "stack keep : i64", 16, "    stack keep : i64")
declare_case("uses, added to the function's uses line",
             "add rate, r", "rate", "uses rate", 9, "        uses    total, rate")
declare_case("changes, a new line in the function's declaration",
             "    return r", nil, "changes rcx", 10, "        changes rcx")

do
  -- Tab fills in the name; the free registers are offered for regs
  local path = WORK .. "/decl.j10"
  local doc = open(path)
  put_cursor_on(doc, "lea buf, k", "k")
  key("f2")
  wait(function() return core.active_view == core.command_view end, 10)
  local label = core.command_view.label
  check("the prompt shows the name as a hint, not as typed text",
        label:find("Declare k", 1, true) and core.command_view:get_text() == "", label)
  type_text("regs")
  -- until the prompt has caught up: on a busy computer one frame is too few
  wait(function()
    local first = core.command_view.suggestions[1]
    return first and first.text:find("regs ", 1, true) == 1
  end, 10)
  local s = {}
  for _, item in ipairs(core.command_view.suggestions) do table.insert(s, item.text) end
  s = table.concat(s, "\n")
  check("for regs the prompt shows the free registers, from jp10",
        s:find("regs rbx k : ", 1, true) and s:find("regs r15 k : ", 1, true)
        and not s:find("regs rax", 1, true) and not s:find("regs rdi", 1, true), s)
  key("tab")
  check("Tab fills in the entry with the name", core.command_view:get_text() == "regs rbx k : ",
        core.command_view:get_text())
  key("escape")
  check("Escape leaves the text as it was", J.doc_text(doc) == decl_src)
end

-- ---- the jump key -------------------------------------------------------------------------------
do
  local doc = open(wc_path)
  put_cursor_on(doc, "add 1, lines", "lines")
  local from = doc:get_selection()
  key("f12")
  check("F12 goes to the declaration of the name under the cursor",
        wait(function() return doc:get_selection() == 8 end, 10), doc:get_selection())
  key("f12")
  check("F12 again goes back", wait(function() return doc:get_selection() == from end, 5),
        doc:get_selection())
  put_cursor_on(doc, "call exit(0)", "exit")
  key("f12")
  local ok = wait(function()
    local d = core.active_view.doc
    return d and d.abs_filename and d.abs_filename:find("/lib/syscalls.j10$")
  end, 10)
  check("F12 on a system call opens its declaration in lib/syscalls.j10", ok)
  if ok then
    local lib = core.active_view.doc
    local text = J.doc_text(lib)
    type_text("zz")
    check("the library's source is opened read-only", J.doc_text(lib) == text and not lib:is_dirty())
    key("f12")
    check("F12 goes back from the library",
          wait(function() return core.active_view.doc == doc end, 5))
  end
end

-- ---- the keys, by kind of file ---------------------------------------------------------------------
-- Every JP10 key.
local JP10_KEYS = { "f7", "shift+f7", "f5", "ctrl+shift+f5", "shift+f5", "f4", "shift+f4", "f2",
                    "f12", "f8", "f9", "ctrl+shift+f9" }
do
  local function no_jp10_in(path, what)
    local f = io.open(path, "w"); f:write("\n"); f:close()
    open(path)
    local taken = {}
    for _, k in ipairs(JP10_KEYS) do
      local c = command_for(k)
      if c and c:find("^jp10:") then table.insert(taken, k .. " -> " .. c) end
    end
    check("in " .. what .. " no key runs a JP10 command", #taken == 0, table.concat(taken, ", "))
  end
  no_jp10_in(WORK .. "/t.asm", "an .asm file")
  no_jp10_in(WORK .. "/t.pas", "a .pas file")
  open(wc_path)
  local mine = {}
  for _, k in ipairs(JP10_KEYS) do
    local c = command_for(k)
    if not (c and c:find("^jp10:")) then table.insert(mine, k .. " -> " .. tostring(c)) end
  end
  check("in a .j10 file every JP10 key runs JP10's command", #mine == 0, table.concat(mine, ", "))
end

-- ---- a missing jp10 -----------------------------------------------------------------------------------
do
  local saved = config.plugins.jp10.jp10
  config.plugins.jp10.jp10 = "/nonexistent/jp10"
  local before = #core.log_items
  open(wc_path)
  key("f7")
  pause(0.3)
  local msgs = {}
  for k = before + 1, #core.log_items do table.insert(msgs, core.log_items[k].text) end
  check("a missing jp10 gives one clear message, not a Lua error",
        #msgs == 1 and msgs[1]:find("jp10 was not found", 1, true) ~= nil and #lua_errors() == 0,
        table.concat(msgs, "\n"))
  config.plugins.jp10.jp10 = saved
end

end
if os.getenv("JP10_EDITOR_ONLY") ~= "debug" then first_half() end

-- The second half's tests: debugging (tests/editor/debug.lua).
local T = { check = check, wait = wait, pause = pause, key = key, type_text = type_text,
            command_for = command_for, read_file = read_file, copy = copy, open = open,
            line_of = line_of, put_cursor_on = put_cursor_on, panel_text = panel_text,
            lua_errors = lua_errors, say = say, J = J, WORK = WORK, ROOT = ROOT,
            last_commands = last_commands }
dofile(ROOT .. "/tests/editor/term.lua")(T)
dofile(ROOT .. "/tests/editor/debug.lua")(T)

-- ---- the project's own settings, .lite_project.lua ----------------------------------------------------
-- (Lite XL's own list of the files of a folder, with and without them)
do
  -- Of these files, those git ignores, as programs that were built: how many
  -- there are says nothing about the settings.  A copy with no .git of its own
  -- has none, as git would answer for the project around it.
  local function ignored(names)
    local set = {}
    if not system.get_file_info(ROOT .. "/.git") then return set end
    local out, _, rc = J.capture({ "git", "check-ignore", "-z", "--stdin" },
                                 table.concat(names, "\0") .. "\0", ROOT)
    if rc ~= 0 then return set end                -- 1: none; more: no answer
    for name in out:gmatch("[^%z]+") do set[name] = true end
    return set
  end
  local dirwatch = require "core.dirwatch"
  local before = config.ignore_files
  local function listed()
    local n, seen, names = 0, {}, {}
    -- Not into self/scratch, nor through a link: git answers for no file
    -- behind one, and then for none at all.
    local all = dirwatch.get_directory_files({}, ROOT, "", 0, function(_, folder)
      return folder ~= "self/scratch" and not system.get_file_info(ROOT .. "/" .. folder).symlink
    end)
    for _, info in ipairs(all) do
      if info.type == "file" then table.insert(names, info.filename) end
      seen[info.filename] = true
    end
    local skip = ignored(names)
    for _, name in ipairs(names) do
      if skip[name] then seen[name] = nil else n = n + 1 end
    end
    return n, seen
  end
  config.ignore_files = { table.unpack(before) }
  local size = #before
  dofile(ROOT .. "/.lite_project.lua")
  dofile(ROOT .. "/.lite_project.lua")
  local n, seen = listed()
  local patterns = #config.ignore_files
  config.ignore_files = before
  local missing = {}
  for _, name in ipairs { "tests/run_tests.sh", "tests/checks.count", "src/main.c", "tests/tools/layout.c", "PLAN.md",
                          "tests/libs7/texts/texts.j10" } do
    if not seen[name] then table.insert(missing, name) end
  end
  check("the project's settings leave tests/out and tests/errors out of its files, and nothing else",
    system.get_file_info(ROOT .. "/tests/out") and system.get_file_info(ROOT .. "/tests/errors")
    and not seen["tests/out"] and not seen["tests/errors"] and #missing == 0
    and patterns == size + 2,
    n .. " files, " .. patterns - size .. " patterns more; not there: " .. table.concat(missing, " "))
  say("files " .. n)
end

check("no Lua error was logged", #lua_errors() == 0, table.concat(lua_errors(), "\n"))

-- ---- nothing is left running -------------------------------------------------------------------------
-- (the debugger's tests left a session running too: a run is started
-- beside it, so both must be stopped)
do
  local path = copy("tests/editor/spin.j10", "spin2.j10")
  local _, _, rc = J.capture({ config.plugins.jp10.jp10, "build", path }, nil, WORK)
  J.run_program(path:gsub("%.j10$", ""), "", path)
  local ok = rc == 0 and wait(function() return J.job() and J.job().proc:running() end, 20)
  check("a program that never ends is running when the editor closes", ok)
  if ok then say("pid " .. J.job().proc:pid()) end
end
say("done")
OUT:close()
core.quit(true)
