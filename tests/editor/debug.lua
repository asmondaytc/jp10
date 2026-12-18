-- =============================================================================
--  debug.lua - the editor's debugging tests (stage 6, second half)
-- =============================================================================
--  Run from tests.lua inside the real Lite XL; T holds its helpers.  The
--  values the panel shows at each stop are compared with gdb run on its own,
--  in bits, cat and wc.
-- =============================================================================
local core    = require "core"
local config  = require "core.config"

return function(T)
  local check, wait, key, J, pause = T.check, T.wait, T.key, T.J, T.pause
  local WORK, ROOT = T.WORK, T.ROOT

  local function sess() return J.debug_session() end
  -- stopped, and the panel's information read
  local function stopped()
    local s = sess()
    return s and s.snap and not s.running and not s.busy
  end
  local function stop_count() return sess() and sess().stop_count or 0 end
  -- press KEY and wait for the program to stop again (or to end)
  local function step_key(k)
    local s, n = sess(), stop_count()
    key(k)
    return wait(function()
      return (s and s.ended) or (sess() and sess().stop_count > n and stopped())
    end, 20)
  end
  local function ended() return sess() == nil end
  local function rows()
    local p = J.reg_panel()
    p:build_rows()
    return p.rows
  end
  local function rows_text()
    local t = {}
    for _, r in ipairs(rows()) do table.insert(t, r.text) end
    return table.concat(t, "\n")
  end
  local function row(prefix)
    for _, r in ipairs(rows()) do if r.text:find(prefix, 1, true) == 1 then return r end end
  end

  -- Start DOC under the debugger with ARGS; returns once it has stopped.
  local function debug(doc, args)
    J.args_of[doc.abs_filename] = args
    J.current_doc, J.current_view = doc, core.active_view
    key("f9")
    local ok = wait(function() return stopped() end, 30)
    -- the panel's information for the file
    wait(function() return doc.jp10_info and doc.jp10_info.places end, 10)
    return ok
  end
  local function stop_session()
    key("shift+f5")
    return wait(ended, 10)
  end

  -- ---- breakpoints follow their lines --------------------------------------------
  local bits = T.copy("tests/bits.j10")
  local doc = T.open(bits)
  doc:set_selection(33, 1)
  key("f8")
  check("F8 sets a breakpoint", J.breakpoints[bits] and J.breakpoints[bits][33])
  doc:insert(1, 1, "# a line above\n")
  check("a breakpoint follows its line when a line is added above it",
        J.breakpoints[bits][34] and not J.breakpoints[bits][33])
  doc:undo()
  check("and when the line above is taken away again", J.breakpoints[bits][33] and not J.breakpoints[bits][34])
  doc:save()

  -- ---- a missing gdb --------------------------------------------------------------
  do
    local saved = config.plugins.jp10.gdb
    config.plugins.jp10.gdb = "/nonexistent/gdb"
    local before = #core.log_items
    key("f9")
    pause(0.3)
    local msgs = {}
    for k = before + 1, #core.log_items do table.insert(msgs, core.log_items[k].text) end
    check("a missing gdb gives one clear message, not a Lua error",
          #msgs == 1 and msgs[1]:find("gdb was not found", 1, true) ~= nil and #T.lua_errors() == 0
          and not sess(), table.concat(msgs, "\n"))
    config.plugins.jp10.gdb = saved
  end

  -- ---- start, stop at a breakpoint, values ------------------------------------------
  check("F9 starts the program under gdb and stops at the breakpoint",
        debug(doc, "4096") and sess().snap.line == 33, sess() and sess().snap and sess().snap.line)
  local s = sess()
  if not s then return end
  local text = rows_text()
  check("the panel shows the line where it stopped", text:find("bits.j10:33  start", 1, true), text)
  check("the panel shows values: count holds str_to_u64's result, 0",
        text:find("count%s+i64%s+= 0  0x0"), text)
  check("the panel shows the variables: value on the stack holds 4096",
        text:find("value%s+u64%s+= 4096  0x1000"), text)
  check("a register with no value shows no number",
        not text:find("destroyed[^\n]*= ") and not text:find("empty[^\n]*= "), text)
  local lights
  step_key("f10")
  local n = row("rbx  n ")
  check("F10 goes to the next line", stopped() and sess().snap.line == 34, sess() and sess().snap.line)
  check("a value the last step changed stands out", n and n.changed and n.text:find("= 4096"),
        n and n.text)
  check("one it did not change does not", not (row("r14  argc") or {}).changed)

  -- ---- flipping a bit of a register, and a flag --------------------------------------
  local panel = J.reg_panel()
  local function click(hit_fn)
    rows()
    core.redraw = true
    coroutine.yield(0.05)            -- drawn, so the lights have their places
    for _, hit in ipairs(panel.light_hits or {}) do
      if hit_fn(hit) then
        local flips = sess().flips or 0
        panel:on_mouse_pressed("left", hit.x, hit.y, 1)
        return wait(function() return (sess().flips or 0) > flips end, 5)
      end
    end
    return false
  end
  -- click the row that starts with PREFIX
  local function click_row(prefix)
    for i, r in ipairs(rows()) do
      if r.text:find(prefix, 1, true) == 1 then
        panel:on_mouse_pressed("left", panel.position.x + 10, J.reg_row_y(i), 1)
        return true
      end
    end
  end

  -- the program's output, from the panel, once it has ended
  local function output_after(marker)
    local t = T.panel_text()
    local at = t:find(marker, 1, true)
    return at and t:sub(at + #marker) or t
  end

  local normal = T.read_file(ROOT .. "/docs/examples/bits.out")
  click_row("rbx  n ")
  local item = J.selected_item()
  check("clicking a register's row chooses it for the lights", item and item.reg == "rbx",
        item and item.text)
  lights = J.lights()
  check("the lights show the chosen register's bits", lights and lights.value == 4096
        and lights.label:find("rbx n = 4096", 1, true), lights and lights.label)
  check("flipping a bit: clicking a light changes the value in the program",
        click(function(h) return h.bit == 0 end) and sess().snap.regs.rbx == 4097,
        sess() and sess().snap.regs.rbx)
  check("and the panel shows the new value", rows_text():find("n%s+u64%s+= 4097"), rows_text())
  -- on to the je on line 39: a breakpoint there, while it runs
  doc:set_selection(39, 1)
  key("f8")
  wait(function() return not sess().busy end, 5)
  pause(0.3)
  step_key("f9")
  check("F9 continues to the next breakpoint", stopped() and sess().snap.line == 39,
        sess() and sess().snap.line)
  lights = J.lights()
  check("the flag lights show the flags and the jumps they take",
        lights and lights.flags and lights.flags.ZF == 1 and lights.taken:find("je", 1, true) == 1,
        lights and lights.taken)
  check("flipping a flag: clicking ZF clears it in the program",
        click(function(h) return h.flag == "ZF" end) and (sess().snap.eflags >> 6) & 1 == 0)
  lights = J.lights()
  check("and the jumps it takes change", lights.taken:find("je", 1, true) ~= 1, lights.taken)
  -- line 40, after the call: the flags are destroyed
  step_key("f10")
  lights = J.lights()
  check("where the flags are destroyed the flag lights stay dark and say so",
        sess().snap.line == 40 and lights and lights.flags == nil
        and lights.taken:find("destroyed by line 39", 1, true), lights and lights.taken)
  -- no more stops: take the breakpoint away, continue to the end
  doc:set_selection(39, 1)
  key("f8")
  pause(0.3)
  key("f9")
  check("the program runs to its end", wait(ended, 20), T.panel_text():sub(-300))
  local got = output_after("$ gdb ./bits 4096\n")
  -- the ZF flip turned the first light on; the bit flip, the last
  local want = "*" .. normal:sub(2, #normal - 2) .. "*\n"
  check("flipping ZF before the je changed the branch, and flipping a bit changed the printed value",
        got:sub(1, #want) == want, "wanted " .. want .. "got " .. got)
  check("the session says how the program ended", got:find("exited with 0", 1, true), got)

  -- ---- the values agree with gdb run on its own ---------------------------------------
  -- Step through PROGRAM from a breakpoint, F10 each time, and compare what
  -- the debugger read at each stop with what gdb prints when run alone.
  local REGS = { "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
                 "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15" }
  local function agree(name, src, at, args, steps, keys)
    local path = T.copy(src)
    local d = T.open(path)
    J.breakpoints[path] = { [at] = true }
    if not debug(d, args) then
      return check(name .. ": the session starts", false, T.panel_text():sub(-300))
    end
    local ours = {}
    for k = 1, steps do
      local snap = sess().snap
      local stop = { line = snap.line, file = snap.file, regs = snap.regs, vars = {} }
      for v, var in pairs(snap.vars) do
        if var.kind == "data" then stop.vars[v] = { value = var.value, type = var.type } end
      end
      -- what the panel shows is the same as what was read
      for _, r in ipairs(rows()) do
        if r.value and r.reg and not r.text:find("= " .. J.value_text(r.value, r.type), 1, true)
           and snap.file == path then
          stop.bad_row = r.text
        end
      end
      table.insert(ours, stop)
      if not step_key(keys and keys[k] or "f10") or ended() then break end
    end
    if sess() then stop_session() end
    J.breakpoints[path] = nil
    -- gdb alone, the same stops
    local script = WORK .. "/agree.gdb"
    local f = io.open(script, "w")
    f:write("set pagination off\nset confirm off\nunset environment LINES\nunset environment COLUMNS\n")
    f:write("break " .. path .. ":" .. at .. "\n")
    f:write("run " .. args .. " > /dev/null\n")
    for k = 1, #ours do
      f:write("echo @@stop\\n\ninfo line *$pc\ninfo registers " .. table.concat(REGS, " ") .. "\n")
      for v in pairs(ours[k].vars) do
        f:write("echo @@var " .. v .. "\\n\np/x *(unsigned long *)&" .. v .. "\n")
      end
      local kk = keys and keys[k] or "f10"
      f:write((kk == "shift+f10" and "step" or kk == "ctrl+shift+f10" and "finish" or "next") .. "\n")
    end
    f:close()
    -- started as the session starts gdb (no shell between), so the program
    -- gets the same environment, and its stack the same addresses
    local out, err = J.capture({ "gdb", "-q", "-batch", "-x", script, (path:gsub("%.j10$", "")) },
                               nil, WORK)
    out = out .. err
    local stops = {}
    local blocks, at = {}, out:find("@@stop\n", 1, true)
    while at do
      local nxt = out:find("@@stop\n", at + 1, true)
      table.insert(blocks, out:sub(at + 7, (nxt or #out + 1) - 1))
      at = nxt
    end
    for _, block in ipairs(blocks) do
      local st = { regs = {} }
      st.line = tonumber(block:match("^Line (%d+)"))
      for r, v in block:gmatch("\n?(r%w+)%s+(0x%x+)") do st.regs[r] = math.tointeger(tonumber(v)) end
      st.vars = {}
      for v, val in block:gmatch("@@var (%S+)\n%$%d+ = (0x%x+)") do
        st.vars[v] = math.tointeger(tonumber(val))
      end
      table.insert(stops, st)
    end
    local diffs = {}
    for k, o in ipairs(ours) do
      local g = stops[k]
      if not g then table.insert(diffs, "stop " .. k .. ": gdb alone has no such stop"); break end
      if g.line ~= o.line then
        table.insert(diffs, string.format("stop %d: line %s, gdb alone %s", k, o.line, tostring(g.line)))
      end
      for _, r in ipairs(REGS) do
        if g.regs[r] ~= o.regs[r] and r ~= "rsp" and r ~= "rbp" then
          table.insert(diffs, string.format("stop %d line %d: %s is 0x%x, gdb alone 0x%x", k, o.line,
            r, o.regs[r] or -1, g.regs[r] or -1))
        end
      end
      for v, var in pairs(o.vars) do
        local bits = J.type_bits(var.type)
        local want = g.vars[v] and J.narrow(g.vars[v], bits, false)
        local have = var.value and J.narrow(var.value, bits, false)
        if want ~= have then
          table.insert(diffs, string.format("stop %d line %d: %s is %s, gdb alone %s", k, o.line, v,
            tostring(have), tostring(want)))
        end
      end
      if o.bad_row then table.insert(diffs, "stop " .. k .. ": the panel shows " .. o.bad_row) end
    end
    return check(name .. ": the values at each of " .. #ours .. " stops match gdb run on its own",
                 #diffs == 0 and #ours > 3, table.concat(diffs, "\n"))
  end

  -- cat reads a file; wc counts one; bits from its loop
  local cat_in = T.copy("tests/cat.j10", "cat-input.txt")
  agree("bits", "tests/bits.j10", 33, "4096", 30)
  agree("cat", "tests/cat.j10", 42, "cat-input.txt", 25,
        { "f10", "f10", "f10", "f10", "f10", "f10", "shift+f10" })
  agree("wc", "tests/wc.j10", 26, "cat-input.txt", 40)

  -- ---- outside a session, F10 is Lite XL's ------------------------------------------
  T.open(bits)
  check("outside a session F10 is not a JP10 command (line wrapping keeps it)",
        not (T.command_for("f10") or ""):find("^jp10:"), tostring((T.command_for("f10"))))

  -- ---- stepping into a library shows its own source -------------------------------------
  do
    local d = T.open(bits)
    J.breakpoints[bits] = { [39] = true }
    debug(d, "4096")
    step_key("shift+f10")
    local v = core.active_view
    local lib = v.doc and v.doc.abs_filename or ""
    check("Shift+F10 steps into a library function, and its source opens",
          lib:find("/lib/print.j10$") and sess().snap.file == lib and sess().snap.func == "print_text",
          lib .. " " .. tostring(sess().snap.func))
    local before = T.J.doc_text(v.doc)
    T.type_text("x")
    check("the library's source is read-only", T.J.doc_text(v.doc) == before)
    local text = rows_text()
    check("in a library the panel shows the library's own names and states, from jp10 regs",
          text:find("print.j10:%d+  print_text  stopped")
          and text:find("rdi%s+s%s+reads %*u8%s+= 0x") and text:find("r9%s+o%s+%*Out%s+empty"), text)
    step_key("ctrl+shift+f10")
    -- (gdb's finish stops just after the call; that instruction may belong
    -- to the next line)
    check("Ctrl+Shift+F10 steps out, back to the program",
          sess().snap.file == bits and sess().snap.func == "start",
          sess().snap.file .. ":" .. tostring(sess().snap.line))
    check("and the program's file is shown again", core.active_view.doc == d)
    J.breakpoints[bits] = nil
    stop_session()
    check("Shift+F5 ends the session", ended())
  end

  -- ---- a program that reads from the keyboard -------------------------------------------
  do
    local path = T.copy("tests/cat.j10", "catin.j10")
    local d = T.open(path)
    debug(d, "")
    check("cat starts under the debugger with no file: it will read its input",
          stopped(), T.panel_text():sub(-200))
    key("f9")
    wait(function() return sess() and sess().running end, 5)
    key("ctrl+alt+i")
    check("Ctrl+Alt+I opens the input prompt while debugging", core.active_view == core.command_view)
    T.type_text("typed while debugging")
    key("return")
    wait(function() return core.active_view == core.command_view end, 3)
    key("ctrl+d")
    check("the program reads what was typed, and ends at Ctrl+D",
          wait(ended, 10) and select(2, T.panel_text():gsub("typed while debugging", "")) == 2
          and T.panel_text():find("exited with 0", 1, true), T.panel_text():sub(-300))
  end

  -- ---- pause ----------------------------------------------------------------------------
  do
    local path = T.copy("tests/editor/spin.j10")
    local d = T.open(path)
    debug(d, "")
    key("f9")
    wait(function() return sess() and sess().running end, 5)
    pause(0.3)
    key("ctrl+shift+f9")
    check("Ctrl+Shift+F9 pauses a program that never ends, where it is",
          wait(stopped, 10) and sess().snap.file == path and sess().snap.line >= 9,
          sess() and sess().snap and (tostring(sess().snap.file) .. ":" .. tostring(sess().snap.line)
          .. " in " .. tostring(sess().snap.func)))
    local gdb = sess().proc
    stop_session()
    check("Shift+F5 ends the session, gdb too", ended() and not gdb:running())
  end

  -- ---- a bug in wc, found and fixed in the editor (tests/editor/wc-bug.md) ----------------
  do
    local src = T.read_file(ROOT .. "/tests/wc.j10")
    local buggy, n = src:gsub("        jne {                      # already in a word: skip",
                              "        je {                       # already in a word: skip")
    local path = WORK .. "/wcbug.j10"
    local f = io.open(path, "w"); f:write(buggy); f:close()
    f = io.open(WORK .. "/two.txt", "w"); f:write("one two\n"); f:close()
    check("wc-bug: the bug is put in", n == 1)
    local d = T.open(path)
    -- 1, 2: run it on two.txt
    key("ctrl+shift+f5")
    core.command_view:set_text("< two.txt")
    key("return")
    wait(function() return T.panel_text():find("exited with", 1, true) end, 20)
    check("wc-bug step 2: the output is 1 0 8, no words",
          T.panel_text():find("      1       0       8", 1, true), T.panel_text():sub(-200))
    -- 3: a breakpoint on cmp 0, inside
    local cl = T.line_of(d, "cmp 0, inside")
    d:set_selection(cl, 1)
    key("f8")
    -- 4: F9 stops there, at the first letter, not in a word
    key("f9")
    wait(stopped, 30)
    local text = rows_text()
    check("wc-bug step 4: it stops on cmp 0, inside, at the o, with inside 0",
          sess() and sess().snap.line == cl and text:find("c%s+i32%s+= 111") and text:find("inside%s+i32%s+= 0"),
          text)
    -- 5: F10: on the je, which is taken
    step_key("f10")
    local l = J.lights()
    check("wc-bug step 5: on the je line the lights say the je is taken",
          sess().snap.line == cl + 1 and l and l.taken:find("je", 1, true) == 1, l and l.taken)
    text = rows_text()
    check("wc-bug step 5: the panel says in words what the je does, and that it will this time",
          text:find("je: skips lines " .. (cl + 2) .. "-" .. (cl + 3) .. " when inside is 0  (this time it will)",
                    1, true) ~= nil, text)
    -- 6: F10: the word was skipped
    step_key("f10")
    text = rows_text()
    check("wc-bug step 6: the block is skipped, and inside is still 0",
          sess().snap.line == T.line_of(d, "add 1, at") and text:find("inside%s+i32%s+= 0"), text)
    -- 7: stop, fix, take the breakpoint away, run again
    stop_session()
    local jl = cl + 1
    -- (the je is inside the else block: only the word changes)
    local fixed = d.lines[jl]:gsub("^(%s+)je ", "%1jne ", 1):gsub("\n$", "")
    d:remove(jl, 1, jl, #d.lines[jl])
    d:insert(jl, 1, fixed)
    d:set_selection(cl, 1)
    key("f8")
    J.args_of[path] = "< two.txt"
    key("f5")
    check("wc-bug step 7: fixed in the editor, the output is 1 2 8",
          wait(function() return T.panel_text():find("      1       2       8", 1, true)
                              and T.panel_text():find("exited with 0", 1, true) end, 20),
          T.panel_text():sub(-200) .. "\nline " .. jl .. " is " .. d.lines[jl])
  end

  -- ---- inside a library: names, states and lights from jp10 regs ---------------------------
  -- Step into everything from print_i64's call until back in the program;
  -- at every stop in the library the panel must name the function, show
  -- each named register's state, a value only where it is good (and the
  -- one gdb read), and light the flags only where jp10 regs says they are set.
  do
    local path = T.copy("tests/editor/num.j10")
    local d = T.open(path)
    local call = T.line_of(d, "call print_i64")
    J.breakpoints[path] = { [call] = true }
    debug(d, "")
    local stops, problems, funcs = 0, {}, {}
    for _ = 1, 400 do
      if not step_key("shift+f10") or ended() then break end
      local snap = sess().snap
      if snap.file == path then break end
      stops = stops + 1
      funcs[snap.func] = true
      local where = string.format("print.j10:%d in %s", snap.line, tostring(snap.func))
      local rs = rows()
      local text = {}
      for _, r in ipairs(rs) do table.insert(text, r.text) end
      text = table.concat(text, "\n")
      if not text:find("print.j10:" .. snap.line .. "  " .. snap.func, 1, true) then
        table.insert(problems, where .. ": the panel does not name it:\n" .. text)
      elseif text:find("a library: jp10 regs gives no names", 1, true) then
        table.insert(problems, where .. ": no names")
      end
      local named = 0
      for _, r in ipairs(rs) do
        if r.reg and r.names then
          named = named + 1
          local has = r.text:find("= ", 1, true)
          if r.value then
            if r.value ~= snap.regs[r.reg] or not has then
              table.insert(problems, where .. ": " .. r.text .. " but gdb read "
                           .. string.format("0x%x", snap.regs[r.reg] or -1))
            end
          elseif has then
            table.insert(problems, where .. ": a value with no meaning: " .. r.text)
          end
        end
      end
      if named == 0 then table.insert(problems, where .. ": no named register") end
      local b = J.stop_block()
      local l = J.lights()
      if not b then
        table.insert(problems, where .. ": jp10 regs gave nothing for the line")
      elseif (b.flags and b.flags.state == "set") ~= (l and l.flags ~= nil) then
        table.insert(problems, where .. ": the flag lights do not follow jp10 regs")
      end
      if #problems > 5 then break end
    end
    local names = {}
    for f in pairs(funcs) do table.insert(names, f) end
    table.sort(names)
    check("in a library, every stop shows the library's names, states and lights, from jp10 regs ("
          .. stops .. " stops in " .. table.concat(names, ", ") .. ")",
          stops > 10 and funcs.print_i64 and #problems == 0, table.concat(problems, "\n"))
    J.breakpoints[path] = nil
    stop_session()
  end

  -- ---- decimals: xmm registers, their values and their lights (stage 8) ----------------------
  do
    local path = T.copy("tests/editor/dec.j10")
    local d = T.open(path)
    d:set_selection(14, 1)
    key("f8")
    check("a decimal program stops at its breakpoint", debug(d, "") and sess().snap.line == 14,
          sess() and sess().snap and sess().snap.line)
    local text = rows_text()
    check("the panel shows an f64 in its xmm register as print writes it, and its bits",
          text:find("xmm1 x%s+f64%s+= 1%.5  0x3ff8000000000000"), text)
    check("and an f32", text:find("xmm2 h%s+f32%s+= 0%.25  0x3e800000"), text)
    click_row("xmm1 x ")
    local l = J.lights()
    check("the lights of a decimal are split into sign, exponent and fraction",
          l and l.decimal == 64 and l.value == 0x3ff8000000000000, l and l.label)
    local parts = {}
    for _, r in ipairs(J.light_rows()) do
      for _, p in ipairs(r.parts or {}) do table.insert(parts, p[1] .. " " .. p[2] .. "-" .. p[3]) end
    end
    check("in three groups: sign 63, exponent 62-52, fraction 51-0",
          table.concat(parts, ", ") == "sign 63-63, exponent 62-52, fraction 51-32,  31-0",
          table.concat(parts, ", "))
    check("and the parts are said in words",
          rows_text():find("sign +  exponent 1023 (2^0)  fraction 0x8000000000000", 1, true), rows_text())
    check("flipping the sign light makes x -1.5 in the program",
          click(function(h) return h.bit == 63 end) and sess().snap.regs.xmm1 == -0x4008000000000000,
          sess() and string.format("0x%x", sess().snap.regs.xmm1 or 0))
    click_row("xmm2 h ")
    l = J.lights()
    check("an f32's lights: sign 31, exponent 30-23, fraction 22-0", l and l.decimal == 32)
    step_key("f10")
    step_key("f10")
    l = J.lights()
    check("after ucomisd the flag lights show PF, and the jumps include jp or jnp",
          sess().snap.line == 16 and l and l.flags and l.flags.PF == 0
          and l.taken:find("jnp", 1, true) ~= nil, l and l.taken)
    d:set_selection(14, 1)
    key("f8")
    pause(0.3)
    key("f9")
    check("the program prints the flipped value", wait(ended, 20)
          and output_after("$ gdb ./dec\n"):find("-3.0 0.25", 1, true), T.panel_text():sub(-200))
  end

  -- ---- decimals inside a library: print_f64's own names and values ------------------------
  do
    local path = T.copy("tests/editor/dec.j10", "decl2.j10")
    local d = T.open(path)
    J.breakpoints[path] = { [15] = true }
    debug(d, "")
    for _ = 1, 10 do
      if not sess() or sess().snap.func == "print_f64" then break end
      step_key("shift+f10")
    end
    local text = rows_text()
    check("stopped in print_f64, the panel names its xmm0 and shows its value",
          sess() and sess().snap.func == "print_f64"
          and text:find("xmm0%s+x%s+f64%s+= 3%.0  0x4008000000000000"), text)
    J.breakpoints[path] = nil
    stop_session()
    -- when jp10 regs cannot read the library, the registers are shown as
    -- they are: the xmm registers too, as decimals with their bits
    local raw = {}
    for _, r in ipairs(J.library_rows { file = "/x/lib.j10", line = 3, func = "f", changed = {},
                                       regs = { rax = 1, xmm0 = 0x4008000000000000,
                                                xmm15 = 0x3ff8000000000000 } }) do
      table.insert(raw, r.text)
    end
    raw = table.concat(raw, "\n")
    check("a library without names shows the xmm registers as decimals, with their bits",
          raw:find("xmm0%s+= 3%.0  0x4008000000000000") and raw:find("xmm15%s+= 1%.5  0x3ff8"), raw)
  end

  -- ---- a session left open when the editor closes -----------------------------------------
  do
    local path = WORK .. "/spin.j10"
    local d = T.open(path)
    debug(d, "")
    key("f9")
    wait(function() return sess() and sess().running and sess().pid end, 5)
    if sess() then
      T.say("pid " .. sess().pid)
      T.say("pid " .. sess().proc:pid())
    end
  end
end
