-- =============================================================================
--  build.lua - build, build with --check, run, stop, and the program's input
-- =============================================================================
--    F7              jp10:build             save, then jp10 build
--    Shift+F7        jp10:build-check       save, then jp10 build --check
--    F5              jp10:run               build, then run with the last arguments
--    Ctrl+Shift+F5   jp10:run-with-arguments   ask for the arguments first
--    Shift+F5        jp10:stop              stop the program (or the build)
--    Ctrl+Alt+I      jp10:input             type lines for the program to read
--
--  The output goes to the panel "jp10 output".  The arguments are written as
--  in a shell, and may end with "< FILE": the program then reads that file.
--  Otherwise it reads from a pipe, and Ctrl+Alt+I opens a prompt: Enter sends
--  the line, Ctrl+D ends the input, Escape closes the prompt.  There is no
--  time limit; Shift+F5 stops a program that never ends.
--
--  A full-screen program, one that uses term (stage 7), cannot run in the
--  panel: F5 runs it in a terminal window instead, which shows its exit
--  status at the end and waits for Enter.  jp10 regs says which libraries a
--  program uses.  The terminal is config.plugins.jp10.terminal, else the
--  first of xfce4-terminal, x-terminal-emulator and xterm that is installed.
-- =============================================================================
local core    = require "core"
local command = require "core.command"
local common  = require "core.common"

return function(J)
  local OUTPUT = "jp10 output"
  J.OUTPUT = OUTPUT
  local args_of = {}         -- [file] = the last arguments
  local job                  -- what runs now: { proc, kind, name, stopped }

  local function dir_of(path) return path:match("^(.*)/[^/]*$") or "." end
  local function name_of(path) return path:match("([^/]*)$") end

  local function set_title(view, text)
    if view then view.title = text end
  end

  -- Save DOC before building; false if it cannot be saved.
  local function save(doc)
    if doc:is_dirty() then
      local ok, err = pcall(doc.save, doc)
      if not ok then core.error("jp10: cannot save %s: %s", doc.filename, tostring(err)) end
      return ok
    end
    return true
  end

  local function busy()
    return job and job.proc and job.proc:running()
  end

  -- Build FILE; calls on_done(ok, binary) from the thread.
  local function build(doc, check, on_done)
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 or not save(doc) then return end
    local file = doc.abs_filename
    local dir = dir_of(file)
    J.last_doc = doc
    local argv = { jp10, "build" }
    if check then table.insert(argv, "--check") end
    table.insert(argv, file)
    local shown = "$ jp10 build " .. (check and "--check " or "") .. name_of(file) .. "\n"
    local view = J.show_panel(OUTPUT, shown, dir)
    view.file = file
    set_title(view, "output - " .. name_of(file) .. " - building")
    core.add_thread(function()
      local out, err, rc = J.capture(argv, nil, dir)
      local text = out .. err
      if J.marks_from_build then J.marks_from_build(file, text, rc) end
      if rc == 0 then
        J.append_panel(OUTPUT, text .. "built " .. name_of(file):gsub("%.j10$", "") .. "\n")
        set_title(view, "output - " .. name_of(file) .. " - built")
        if on_done then on_done(true, file:gsub("%.j10$", "")) end
      else
        J.append_panel(OUTPUT, text .. "the build failed\n")
        set_title(view, "output - " .. name_of(file) .. " - the build failed")
        if on_done then on_done(false) end
      end
    end)
  end

  -- Read a program's output into the panel, a slice of time at a go, so a
  -- program that prints without end neither slows the editor nor fills memory.
  -- (the debugger reads its program's output the same way: J.read_output;
  -- j.note, if set, says how it ended instead of the exit status)
  local function read_output(proc, view, name, j)
    local pending, lines = {}, 0
    local limit = function() return require("core.config").plugins.jp10.output_lines end
    local last_flush = system.get_time()
    local function flush()
      if #pending == 0 then return end
      local text = table.concat(pending)
      pending, lines = {}, 0
      J.append_panel(OUTPUT, text)
    end
    while true do
      local start, got = system.get_time(), false
      repeat
        local s = proc:read_stdout(65536)
        if not s or #s == 0 then break end
        got = true
        table.insert(pending, s)
        lines = lines + select(2, s:gsub("\n", ""))
        -- more than the panel keeps: keep only the end of it
        if lines > 2 * limit() then
          local text = table.concat(pending)
          local keep, n = {}, 0
          for line in text:gmatch("[^\n]*\n?") do
            if line ~= "" then table.insert(keep, line) end
          end
          local drop = #keep - limit()
          if drop > 0 then
            view.dropped = view.dropped + drop
            text = table.concat(keep, "", drop + 1)
          end
          pending, lines = { text }, math.min(#keep, limit())
        end
      until system.get_time() - start > 0.008
      if system.get_time() - last_flush > 0.05 then
        flush()
        last_flush = system.get_time()
      end
      if not got then
        if not proc:running() then
          local rest = proc:read_stdout(65536)
          if rest and #rest > 0 then table.insert(pending, rest)
          else break end
        else
          coroutine.yield(0.02)
        end
      else
        coroutine.yield(0)
      end
    end
    flush()
    local rc = proc:returncode() or -1
    local note
    if j.note then
      note = j.note()
    elseif j.stopped then
      note = "stopped"
    elseif rc < 0 then
      note = "ended by signal " .. (-rc)
    elseif rc > 128 and rc < 160 then
      note = "ended by signal " .. (rc - 128)
    else
      note = "exited with " .. rc
    end
    if note then
      local doc = view.doc
      local tail = doc.lines[#doc.lines]
      J.append_panel(OUTPUT, (tail ~= "" and "\n" or "") .. note .. "\n")
      set_title(view, "output - " .. name .. " - " .. note)
    end
    if job == j then job = nil end
  end
  J.read_output = read_output
  J.set_job = function(j) job = j end

  -- Run BINARY with ARGS (shell words, maybe ending in "< FILE").
  local function run_program(binary, args, file)
    local dir = dir_of(binary)
    local name = name_of(binary)
    local proc, err = J.start({ "sh", "-c", 'exec "$0" ' .. args, binary },
      { cwd = dir, stdin = process.REDIRECT_PIPE, stdout = process.REDIRECT_PIPE,
        stderr = process.REDIRECT_STDOUT })
    local view = J.panel_view(OUTPUT)
    if not proc then
      J.append_panel(OUTPUT, "cannot start " .. name .. ": " .. tostring(err) .. "\n")
      return
    end
    J.append_panel(OUTPUT, "$ ./" .. name .. (args ~= "" and (" " .. args) or "") .. "\n")
    set_title(view, "output - " .. name .. " - running - Shift+F5 stops")
    local j = { proc = proc, kind = "program", name = name, file = file,
                reads_file = args:match("<%s*%S+%s*$") ~= nil }
    job = j
    core.add_thread(function() read_output(proc, view, name, j) end)
  end
  J.run_program = run_program

  J.build = build
  J.args_of = args_of

  -- ---- full-screen programs in a terminal window (stage 7) -------------------------

  -- Does the program use term?  From a thread: jp10 regs names every
  -- library a program ends up with.
  function J.uses_term(file)
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 then return false end
    local out = J.capture({ jp10, "regs", file, "1" }, nil, dir_of(file))
    return out:find("^use\tterm\t") ~= nil or out:find("\nuse\tterm\t") ~= nil
  end

  -- The terminal program, and how it takes a command: { path, flag }.
  -- One clear message if there is none.
  local warned_terminal = 0
  function J.terminal()
    local want = require("core.config").plugins.jp10.terminal
    local function in_path(name)
      if name:find("/") then
        local info = system.get_file_info(name)
        return info and info.type == "file" and name or nil
      end
      for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
        local info = system.get_file_info(dir .. PATHSEP .. name)
        if info and info.type == "file" then return dir .. PATHSEP .. name end
      end
    end
    local names = (want and want ~= "") and { want }
                  or { "xfce4-terminal", "x-terminal-emulator", "xterm" }
    for _, name in ipairs(names) do
      local path = in_path(name)
      if path then
        return path, name_of(path) == "xfce4-terminal" and "-x" or "-e"
      end
    end
    if system.get_time() - warned_terminal > 5 then
      warned_terminal = system.get_time()
      core.error("jp10: this program uses term, so it runs in a terminal window, and no "
                 .. "terminal was found.  Install xfce4-terminal or xterm, or set "
                 .. "config.plugins.jp10.terminal.")
    end
    return nil
  end

  -- A word for sh, in single quotes.
  local function quoted(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
  J.quoted = quoted

  -- Start a terminal window that runs SCRIPT with sh; returns the process.
  function J.start_terminal(script, title)
    local term, flag = J.terminal()
    if not term then return nil end
    local argv = { term }
    if flag == "-x" then
      table.insert(argv, "--disable-server")
      table.insert(argv, "--title=" .. title)
    end
    for _, w in ipairs { flag, "sh", "-c", script } do table.insert(argv, w) end
    -- The terminal's own messages go to /dev/null through sh, which then
    -- becomes the terminal (exec).  Lite XL's REDIRECT_DISCARD closes the
    -- outputs instead: the terminal then opened its X connection as its
    -- standard error and wrote its warnings into it, and hung (found by
    -- the tests on Xvfb).
    table.insert(argv, 1, "sh")
    table.insert(argv, 2, "-c")
    table.insert(argv, 3, 'exec "$@" < /dev/null > /dev/null 2>&1')
    table.insert(argv, 4, "sh")
    local proc, err = J.start(argv)
    if not proc then core.error("jp10: cannot start %s: %s", term, tostring(err)) end
    return proc
  end

  -- Run BINARY in a terminal window; its exit status comes back through a
  -- file, because the window's own status is the terminal's.
  local function run_in_terminal(binary, args, file)
    local name = name_of(binary)
    local view = J.panel_view(OUTPUT)
    if args:match("<%s*%S+%s*$") then
      J.append_panel(OUTPUT, name .. " uses term, so it reads keys from its terminal, "
                     .. "not from a file: remove the < FILE from its arguments\n")
      return
    end
    local status_file = os.tmpname()
    local script = "cd " .. quoted(dir_of(binary)) .. " || exit 1\n"
      .. "./" .. quoted(name) .. (args ~= "" and (" " .. args) or "") .. "\n"
      .. "s=$?\n"
      .. "echo $s > " .. quoted(status_file) .. "\n"
      .. "printf '\\n%s exited with %d.  Press Enter to close this window.' "
      .. quoted(name) .. " $s\n"
      .. "read x\n"
    local proc = J.start_terminal(script, name)
    if not proc then os.remove(status_file); return end
    J.append_panel(OUTPUT, "$ ./" .. name .. (args ~= "" and (" " .. args) or "")
                   .. "   (in a terminal window: it uses term)\n")
    set_title(view, "output - " .. name .. " - running in a terminal - Shift+F5 stops")
    local j = { proc = proc, kind = "program", name = name, file = file, reads_file = true,
                in_terminal = true }
    job = j
    core.add_thread(function()
      local status
      while true do
        local f = io.open(status_file, "r")
        if f then
          status = f:read("*n")
          f:close()
        end
        if status or not proc:running() then break end
        coroutine.yield(0.1)
      end
      os.remove(status_file)
      local note = status and ("exited with " .. status)
                   or (j.stopped and "stopped" or "the terminal window was closed")
      local tail = view.doc.lines[#view.doc.lines]
      J.append_panel(OUTPUT, (tail ~= "" and "\n" or "") .. note .. "\n")
      set_title(view, "output - " .. name .. " - " .. note)
      if job == j then job = nil end
      -- The window waits for Enter: keep its process until it ends, as
      -- Lite XL kills a process whose object is collected, and the window
      -- went away by itself at the next garbage collection (found by the
      -- tests on Xvfb).
      while proc:running() do coroutine.yield(0.5) end
    end)
  end

  local function run(doc, args)
    if busy() then
      core.error("jp10: %s is still running: Shift+F5 stops it", job.name)
      return
    end
    args_of[doc.abs_filename] = args
    build(doc, false, function(ok, binary)
      if not ok then return end
      if J.uses_term(doc.abs_filename) then
        run_in_terminal(binary, args, doc.abs_filename)
      else
        run_program(binary, args, doc.abs_filename)
      end
    end)
  end

  local function stop()
    if J.debug_stop and J.debug_stop() then return true end
    if not busy() then return false end
    local j = job
    j.stopped = true
    j.proc:terminate()
    core.add_thread(function()
      local t = system.get_time()
      while j.proc:running() and system.get_time() - t < 1 do coroutine.yield(0.05) end
      if j.proc:running() then j.proc:kill() end
    end)
    return true
  end
  J.stop_program = stop

  -- The input prompt: open while the program runs, one line at a time.
  local function send(text)
    if not busy() then core.error("jp10: no program is running"); return false end
    if job.in_terminal then
      core.error("jp10: %s reads its keys in its terminal window", job.name)
      return false
    end
    if job.reads_file then
      core.error("jp10: %s reads its input from a file", job.name)
      return false
    end
    job.proc:write(text)
    return true
  end
  J.send_input = send

  local function end_input()
    if busy() then
      job.proc:close_stream(process.STREAM_STDIN)
      J.append_panel(OUTPUT, "[end of input]\n")
    end
  end
  J.end_input = end_input

  local function input_prompt()
    if not busy() then core.error("jp10: no program is running"); return end
    J.input_open = true
    core.command_view:enter("Input for " .. job.name
      .. " (Enter sends the line, Ctrl+D ends the input, Escape closes)", {
      show_suggestions = false,
      submit = function(text)
        J.input_open = false
        if send(text .. "\n") then
          J.append_panel(OUTPUT, text .. "\n")
          core.add_thread(function() if busy() then input_prompt() end end)
        end
      end,
      cancel = function() J.input_open = false end,
    })
  end

  command.add(J.in_j10, {
    ["jp10:build"] = function(doc) build(doc, false) end,
    ["jp10:build-check"] = function(doc) build(doc, true) end,
    ["jp10:run"] = function(doc) run(doc, args_of[doc.abs_filename] or "") end,
    ["jp10:run-with-arguments"] = function(doc)
      core.command_view:enter("Arguments for " .. name_of(doc.abs_filename):gsub("%.j10$", "")
        .. " (as in a shell; may end with < FILE)", {
        text = args_of[doc.abs_filename] or "",
        select_text = true,
        show_suggestions = false,
        submit = function(text) run(doc, text) end,
      })
    end,
  })
  -- Stopping and input work from the code and from JP10's panels; in any
  -- other file (an .asm file, say) the keys stay nasmkit's or Lite XL's.
  command.add(function()
    return J.active_j10() ~= nil or (core.active_view and core.active_view.jp10_panel)
  end, {
    ["jp10:stop"] = function() if not stop() then core.log("jp10: nothing is running") end end,
    ["jp10:input"] = input_prompt,
  })
  command.add(function() return J.input_open and core.active_view == core.command_view end, {
    ["jp10:end-input"] = function()
      J.input_open = false
      core.command_view:exit()
      end_input()
    end,
  })

  J.bind("f7", "jp10:build")
  J.bind("shift+f7", "jp10:build-check")
  J.bind("f5", "jp10:run")
  J.bind("ctrl+shift+f5", "jp10:run-with-arguments")
  J.bind("shift+f5", "jp10:stop")
  J.bind("ctrl+alt+i", "jp10:input")
  J.bind("ctrl+d", "jp10:end-input")

  J.job = function() return job end
end
