-- mod-version:3
-- =============================================================================
--  jp10.lua - the JP10 plugin for Lite XL                         (stage 6)
-- =============================================================================
--  Install: link this file into Lite XL's plugins folder, from where JP10
--  is (the project's folder, or the folder make install put it in):
--
--      ln -s JP10_FOLDER/editor/lite-xl/jp10.lua ~/.config/lite-xl/plugins/
--
--  The parts live in editor/lite-xl/jp10/, next to this file:
--
--      proc.lua      starting jp10, programs and gdb without freezing the editor
--      panel.lua     read-only panels; Enter on a line that names a place goes there
--      syntax.lua    colours for .j10 files, the raw lines of asm blocks too
--      build.lua     build, build with --check, run, stop, input; the output panel
--      marks.lua     jp10 check and jp10 names on save; the marks and F4
--      declare.lua   the declare key (F2) and the jump key (F12)
--      regpanel.lua  the register panel, from jp10 regs, and the instructions line
--      debug.lua     debugging through gdb: breakpoints, stepping, values, lights
--      words.lua     the words of JP10, written by sh self/words.sh
--      complete.lua  the instructions and jumps in Lite XL's own completion
--      ask.lua       after ask, the system calls in Lite XL's own completion
--
--  The editor never works out JP10's rules itself: names, types and registers
--  come from jp10.  It never changes your text, except what you type at the
--  declare key.  Every JP10 command applies only to .j10 files and JP10's own
--  panels, and is put in front of others on its key.
--
--  Settings (in your init.lua):
--      config.plugins.jp10.jp10 = "/path/to/jp10"   default: the jp10 next to
--                                                   editor/, else the one in PATH
--      config.plugins.jp10.gdb = "/path/to/gdb"     default: the gdb in PATH
--      config.plugins.jp10.terminal = "xterm"       where F5 and F9 run a program
--                                                   that uses term (stage 7); default:
--                                                   xfce4-terminal, x-terminal-emulator
--                                                   or xterm, the first one installed
-- =============================================================================
local core    = require "core"
local common  = require "core.common"
local config  = require "core.config"
local command = require "core.command"
local keymap  = require "core.keymap"

config.plugins.jp10 = common.merge({
  jp10 = false,          -- the jp10 program; false: find it
  output_lines = 10000,  -- the output panel keeps this many lines
  terminal = false,      -- the terminal for full-screen programs; false: find one
}, config.plugins.jp10)

-- Where this file really is: it is usually a link in the plugins folder.
local here = debug.getinfo(1, "S").source:gsub("^@", "")
here = system.absolute_path(here) or here
local base = here:match("^(.*)[/\\][^/\\]*$")

-- The toolbox every part adds to, and reads from.
local J = {
  base = base,                                  -- editor/lite-xl
  root = base:match("^(.*)[/\\]editor[/\\]lite%-xl$") or base,
  keys = {},                                    -- { stroke, command } in front
}

-- A file the plugin cares about: a .j10 file.
function J.is_j10(doc)
  return doc ~= nil and doc.abs_filename ~= nil and doc.abs_filename:match("%.j10$") ~= nil
end

-- The document of the active view when it is a .j10 file, and the view.
function J.active_j10()
  local view = core.active_view
  if view and view.doc and J.is_j10(view.doc) and not view.jp10_panel then
    return view.doc, view
  end
end

-- A command predicate for .j10 files: Lite XL passes the values after the
-- first to the command, so the command gets the document and its view.
function J.in_j10()
  local doc, view = J.active_j10()
  if doc then return true, doc, view end
  return false
end

-- Bind KEY to COMMAND, in front of every other plugin's command for it.
function J.bind(stroke, name)
  table.insert(J.keys, { stroke, name })
end

for _, name in ipairs { "proc", "panel", "syntax", "build", "marks", "declare", "regpanel",
                        "debug", "ask", "complete" } do
  local ok, mod = pcall(dofile, base .. PATHSEP .. "jp10" .. PATHSEP .. name .. ".lua")
  if ok then ok, mod = pcall(mod, J) end
  if not ok then core.error("jp10: cannot load %s.lua: %s", name, tostring(mod)) end
end

-- Put JP10's commands first on their keys.  Plugins load in the order of
-- their names, so this runs once all of them have loaded (nasmkit, which
-- comes after jp10, adds its own keys in front too).
local function keys_in_front()
  for _, kc in ipairs(J.keys) do
    local stroke, name = kc[1], kc[2]
    local list = keymap.map[stroke] or {}
    for i = #list, 1, -1 do if list[i] == name then table.remove(list, i) end end
    table.insert(list, 1, name)
    keymap.map[stroke] = list
    keymap.reverse_map[name] = keymap.reverse_map[name] or {}
    local known = false
    for _, s in ipairs(keymap.reverse_map[name]) do if s == stroke then known = true end end
    if not known then table.insert(keymap.reverse_map[name], stroke) end
  end
end
J.keys_in_front = keys_in_front
keys_in_front()
core.add_thread(keys_in_front)
-- Another plugin may put its own keys in front again later (nasmkit does
-- when its debugger starts): JP10's go back in front before every key.
local on_key_pressed = keymap.on_key_pressed
function keymap.on_key_pressed(...)
  keys_in_front()
  return on_key_pressed(...)
end

-- For the tests: require "plugins.jp10"
return J
