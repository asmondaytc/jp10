-- =============================================================================
--  proc.lua - starting jp10, programs and gdb without freezing the editor
-- =============================================================================
--  Every process is read from a thread (core.add_thread) that gives the
--  editor back its turn whenever there is nothing to read, so typing and
--  drawing go on while jp10, a program or gdb runs.  Every process started
--  here is stopped when the editor closes.
--
--  Copied from nasmkit's run_capture, and changed: both outputs are kept
--  apart, the input is written through the pipe, and a missing program
--  gives one clear message.
-- =============================================================================
local core   = require "core"
local config = require "core.config"

return function(J)
  local running = setmetatable({}, { __mode = "k" })   -- every process started

  -- Start ARGV; returns the process, or nil and why not.
  function J.start(argv, opts)
    local ok, proc = pcall(process.start, argv, opts or {})
    if not ok then return nil, tostring(proc) end
    running[proc] = true
    return proc
  end

  -- Without the focus, Lite XL waits for the next event of its window
  -- with no time limit, so no thread runs: a program that stops at a
  -- breakpoint or ends while its terminal window has the focus would not
  -- show until the mouse came back (found by the tests on Xvfb).  While a
  -- process started here runs, it looks again 20 times a second.
  local wait_event = system.wait_event
  system.wait_event = function(...)
    if select("#", ...) == 0 then
      for proc in pairs(running) do
        if proc:running() then return wait_event(0.05) end
      end
    end
    return wait_event(...)
  end

  -- Stop every process started here (when the editor closes).
  function J.stop_all()
    for proc in pairs(running) do
      if proc:running() then pcall(proc.kill, proc) end
    end
  end
  local on_quit = core.on_quit_project
  core.on_quit_project = function(...)
    J.stop_all()
    return on_quit(...)
  end

  -- The program NAME: a setting, else next to editor/ (for jp10), else in
  -- PATH.  Returns its path, or nil after one clear message.
  local warned = {}
  function J.find_tool(name, setting)
    local want = setting and config.plugins.jp10[setting]
    local function is_file(p)
      local info = p and system.get_file_info(p)
      return info and info.type == "file"
    end
    local function missing(what)
      if not warned[name] or system.get_time() - warned[name] > 5 then
        warned[name] = system.get_time()
        core.error("jp10: %s was not found%s. Install it, or set config.plugins.jp10.%s "
                   .. "to where it is.", name, what, setting or name)
      end
      J.last_missing = name
      return nil
    end
    if want and want ~= "" then
      if want:find("/") then
        if is_file(want) then return want end
        return missing(" at " .. want)      -- the one you named: no other
      end
      name = want
    end
    if name == "jp10" and is_file(J.root .. PATHSEP .. "jp10") then
      return J.root .. PATHSEP .. "jp10"
    end
    for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
      if is_file(dir .. PATHSEP .. name) then return dir .. PATHSEP .. name end
    end
    return missing("")
  end

  -- Run ARGV to its end, from a thread, and return its output, its error
  -- output and its exit status.  INPUT, if given, is written to it.
  -- Never blocks the editor: it yields while waiting.
  function J.capture(argv, input, cwd)
    local proc, err = J.start(argv, { cwd = cwd, stdin = process.REDIRECT_PIPE,
                                      stdout = process.REDIRECT_PIPE,
                                      stderr = process.REDIRECT_PIPE })
    if not proc then return "", err, -1 end
    local out, errs = {}, {}
    local pos = 1
    input = input or ""
    while true do
      local busy = false
      if input and pos <= #input then
        local n = proc:write(input:sub(pos, pos + 65535))
        if n and n > 0 then pos = pos + n; busy = true end
      end
      if input and pos > #input then
        proc:close_stream(process.STREAM_STDIN)
        input = nil
      end
      local s = proc:read_stdout(65536)
      if s and #s > 0 then table.insert(out, s); busy = true end
      local e = proc:read_stderr(65536)
      if e and #e > 0 then table.insert(errs, e); busy = true end
      if not busy then
        if not proc:running() then
          -- what is left in the pipes
          repeat s = proc:read_stdout(65536); if s and #s > 0 then table.insert(out, s) end
          until not s or #s == 0
          repeat e = proc:read_stderr(65536); if e and #e > 0 then table.insert(errs, e) end
          until not e or #e == 0
          break
        end
        coroutine.yield(0.01)
      end
    end
    running[proc] = nil
    return table.concat(out), table.concat(errs), proc:returncode() or -1
  end

  -- The text of DOC as one string, the way it would be saved.
  function J.doc_text(doc)
    return table.concat(doc.lines)
  end
end
