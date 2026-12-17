-- =============================================================================
--  term.lua - the editor's tests of full-screen programs (stage 7)
-- =============================================================================
--  A program that uses term runs in a terminal window: F5 runs it there, and
--  F9 ties it to gdb with -inferior-tty-set, with the register panel and the
--  lights still in the editor.  The terminal here is tests/editor/fake-term,
--  which runs the window's command in a pseudo-terminal with keys from a
--  file and keeps what the window shows.
-- =============================================================================
local core   = require "core"
local config = require "core.config"

return function(T)
  local check, wait, key, J, pause = T.check, T.wait, T.key, T.J, T.pause
  local ROOT = T.ROOT
  local KEYS, SCREEN = os.getenv("JP10_FAKE_KEYS"), os.getenv("JP10_FAKE_SCREEN")
  local saved = config.plugins.jp10.terminal
  config.plugins.jp10.terminal = ROOT .. "/tests/editor/fake-term"

  local function keys(text)
    local f = io.open(KEYS, "w"); f:write(text); f:close()
    os.remove(SCREEN)
  end
  local function screen() return T.read_file(SCREEN) or "" end
  local function panel_has(text) return T.panel_text():find(text, 1, true) ~= nil end

  local path = T.copy("tests/menu.j10")
  local doc = T.open(path)

  -- ---- F5: a terminal window ---------------------------------------------------------
  keys("expect Choose\nsend \\e[B\nsend \\r\nexpect Press Enter\nsend \\r\n")
  J.args_of[path] = ""
  key("f5")
  local ok = wait(function() return panel_has("exited with") end, 30)
  check("F5 runs a program that uses term in a terminal window, and says so",
        ok and panel_has("(in a terminal window: it uses term)"), T.panel_text())
  check("the panel gives the exit status from the terminal window", panel_has("exited with 0"),
        T.panel_text())
  check("the program ran full-screen in the window: down and Enter chose Banana",
        screen():find("You chose Banana.", 1, true) ~= nil
        and screen():find("\27[?1049h", 1, true) ~= nil, screen():sub(-300))
  check("the window waits for Enter at the end, showing the status",
        screen():find("menu exited with 0.  Press Enter to close this window.", 1, true) ~= nil,
        screen():sub(-200))

  -- ---- < FILE is refused for it -------------------------------------------------------
  J.args_of[path] = "< /dev/null"
  key("f5")
  wait(function() return panel_has("not from a file") end, 20)
  check("a term program with < FILE is refused: it reads keys from its terminal",
        panel_has("remove the < FILE from its arguments"), T.panel_text())
  J.args_of[path] = ""

  -- ---- no terminal ------------------------------------------------------------------------
  do
    config.plugins.jp10.terminal = "/nonexistent/terminal"
    local before = #core.log_items
    key("f5")
    wait(function() return #core.log_items > before end, 20)
    pause(0.3)
    local msgs = {}
    for k = before + 1, #core.log_items do table.insert(msgs, core.log_items[k].text) end
    check("without a terminal, F5 gives one clear message",
          #msgs == 1 and msgs[1]:find("no terminal was found", 1, true) ~= nil,
          table.concat(msgs, "\n"))
    config.plugins.jp10.terminal = ROOT .. "/tests/editor/fake-term"
  end

  -- ---- F9: gdb in the editor, the program in the window ----------------------------------
  do
    keys("expect Choose\nsend \\e[B\nsend \\e[B\nsend \\r\nwait 30000\n")
    J.current_doc, J.current_view = doc, core.active_view
    key("f9")
    local s
    local stopped = wait(function()
      s = J.debug_session()
      return s and s.snap and not s.running and not s.busy
    end, 30)
    check("F9 starts a term program under gdb, its input and output in a terminal window",
          stopped and s.term ~= nil and panel_has("(its input and output in a terminal window"),
          T.panel_text())
    wait(function() return doc.jp10_info and doc.jp10_info.places end, 10)
    local p = J.reg_panel()
    p:build_rows()
    local text = {}
    for _, r in ipairs(p.rows) do table.insert(text, r.text) end
    text = table.concat(text, "\n")
    check("the register panel shows start's names while it is stopped",
          text:find("status", 1, true) ~= nil and text:find("rbx", 1, true) ~= nil, text)
    local l = J.lights()
    check("the lights work: at start's first line they say the flags are not set",
          l ~= nil and l.taken ~= nil and l.taken:find("flags", 1, true) == 1,
          l and l.taken)
    key("f9")
    local ended = wait(function() return J.debug_session() == nil end, 40)
    check("continued, it runs in the window, and the session ends with its status",
          ended and panel_has("exited with 0"), T.panel_text())
    check("the keys in the window chose Cherry", screen():find("You chose Cherry.", 1, true) ~= nil,
          screen():sub(-300))
    check("the terminal window is closed when the session ends",
          wait(function() return not s.term:running() end, 5))
  end

  config.plugins.jp10.terminal = saved

  -- ---- a library of the program's own folder -------------------------------------------
  do
    T.copy("tests/libs7/three/shared.j10")
    T.copy("tests/libs7/three/stock.j10")
    local main = T.copy("tests/libs7/three/main.j10", "shop.j10")
    local d = T.open(main)
    local line = T.line_of(d, "call stock_add(i, price)")
    J.breakpoints[main] = { [line] = true }
    J.args_of[main] = ""
    J.current_doc, J.current_view = d, core.active_view
    key("f9")
    local s
    local function stopped()
      s = J.debug_session()
      return s and s.snap and not s.running and not s.busy
    end
    local ok = wait(stopped, 30) and s.snap.line == line
    check("F9 stops in a program of several files", ok, s and s.snap and s.snap.line)
    if ok then
      local n = s.stop_count
      key("shift+f10")
      wait(function() return stopped() and s.stop_count > n end, 20)
      local v = core.active_view
      local file = v.doc and v.doc.abs_filename or ""
      check("stepping into the library of the program's folder opens its own file",
            file:find("/stock%.j10$") ~= nil and s.snap.func == "stock_add", file)
      wait(function() return v.doc.jp10_info and v.doc.jp10_info.blocks end, 10)
      local p = J.reg_panel()
      p:build_rows()
      local text = {}
      for _, r in ipairs(p.rows) do table.insert(text, r.text) end
      text = table.concat(text, "\n")
      check("the register panel shows the library's own names there",
            text:find("stock.j10:%d+  stock_add") ~= nil and text:find("price", 1, true) ~= nil,
            text)
      key("shift+f5")
      wait(function() return J.debug_session() == nil end, 10)
    end
    J.breakpoints[main] = nil
  end
end
