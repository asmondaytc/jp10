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

  local function run(doc, args)
    if busy() then
      core.error("jp10: %s is still running: Shift+F5 stops it", job.name)
      return
    end
    args_of[doc.abs_filename] = args
    build(doc, false, function(ok, binary)
      if ok then run_program(binary, args, doc.abs_filename) end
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
