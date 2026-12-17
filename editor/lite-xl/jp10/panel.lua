-- =============================================================================
--  panel.lua - read-only text panels at the bottom
-- =============================================================================
--  J.show_panel(name, text, cwd) opens (or reuses) the panel NAME and puts
--  TEXT in it; J.append_panel(name, text) adds to its end.  Nothing typed,
--  pasted, deleted or undone changes a panel: only these functions write to
--  it.  Enter or a double-click on a line that names a place, as
--  "file:line:" or "line N", goes there (CWD is where relative paths start).
--
--  A panel keeps only its last config.plugins.jp10.output_lines lines; its
--  first line then says how many were dropped.  Writing does not keep undo
--  steps, so a program that prints without end does not fill memory.
--
--  Copied from nasmkit's PanelView and changed: its own read-only flags (so
--  it does not mix with nasmkit's panels), no undo, and the line limit.
-- =============================================================================
local core    = require "core"
local config  = require "core.config"
local command = require "core.command"
local Doc     = require "core.doc"
local DocView = require "core.docview"

return function(J)
  local PanelView = DocView:extend()
  J.PanelView = PanelView

  function PanelView:new(doc)
    PanelView.super.new(self, doc)
    self.target_height = 220 * SCALE
    self.jp10_panel = true
    self.dropped = 0
  end
  function PanelView:get_name() return self.title or self.panel_name end
  function PanelView:set_target_size(axis, value)
    if axis == "y" then self.target_height = value; return true end
  end
  function PanelView:update(...)
    self.size.y = self.target_height
    return PanelView.super.update(self, ...)
  end
  function PanelView:on_mouse_pressed(button, x, y, clicks)
    local r = PanelView.super.on_mouse_pressed(self, button, x, y, clicks)
    if clicks == 2 then J.panel_open_line(self); return true end
    return r
  end

  local panels = {}

  -- Write to a panel's doc: no undo step is kept, and it stays "saved".
  local function write(doc, fn)
    doc.jp10_writing = true
    fn()
    doc.jp10_writing = false
    doc.new_file = false
    doc:clean()
  end
  local function insert(doc, line, col, text)
    doc:raw_insert(line, col, text, { idx = 1 }, system.get_time())
  end
  local function remove(doc, l1, c1, l2, c2)
    doc:raw_remove(l1, c1, l2, c2, { idx = 1 }, system.get_time())
  end

  local function find(name)
    local view = panels[name]
    if view and core.root_view.root_node:get_node_for_view(view) then return view end
  end

  function J.show_panel(name, text, cwd)
    local view = find(name)
    if not view then
      local doc = Doc(nil, nil, true)
      doc.jp10_readonly = true
      view = PanelView(doc)
      view.panel_name = name
      panels[name] = view
      local node = core.root_view:get_primary_node()
      node:split("down", view, { y = true }, true)
    end
    view.cwd = cwd
    view.dropped = 0
    local doc = view.doc
    write(doc, function()
      remove(doc, 1, 1, #doc.lines, #doc.lines[#doc.lines])
      insert(doc, 1, 1, text or "")
    end)
    J.trim_panel(view)
    doc:set_selection(1, 1)
    return view
  end

  -- Keep the last output_lines lines; line 1 then says how many went.
  function J.trim_panel(view)
    local doc = view.doc
    local limit = config.plugins.jp10.output_lines
    local head = view.dropped > 0 and 1 or 0
    local extra = #doc.lines - head - limit
    if extra <= 0 then return end
    write(doc, function()
      remove(doc, head + 1, 1, head + extra + 1, 1)
      view.dropped = view.dropped + extra
      local note = string.format("[%d earlier lines dropped: the panel keeps the last %d]\n",
                                 view.dropped, limit)
      if head == 1 then remove(doc, 1, 1, 2, 1) end
      insert(doc, 1, 1, note)
    end)
  end

  function J.append_panel(name, text)
    local view = find(name)
    if not view then return J.show_panel(name, text) end
    local doc = view.doc
    local at_end = doc:get_selection() >= #doc.lines - 1
    write(doc, function()
      insert(doc, #doc.lines, #doc.lines[#doc.lines] + 1, text)
    end)
    J.trim_panel(view)
    if at_end then
      doc:set_selection(#doc.lines, 1)
      view:scroll_to_line(#doc.lines, true)
    end
    return view
  end

  function J.panel_view(name) return find(name) end

  function J.close_panel(name)
    local view = find(name)
    if view then
      local node = core.root_view.root_node:get_node_for_view(view)
      node:close_view(core.root_view.root_node, view)
    end
    panels[name] = nil
  end

  -- Nothing but the panel functions may change a panel.
  local raw_insert, raw_remove = Doc.raw_insert, Doc.raw_remove
  function Doc:raw_insert(...)
    if self.jp10_readonly and not self.jp10_writing then return end
    return raw_insert(self, ...)
  end
  function Doc:raw_remove(...)
    if self.jp10_readonly and not self.jp10_writing then return end
    return raw_remove(self, ...)
  end
  local on_text_input = DocView.on_text_input
  function DocView:on_text_input(text, ...)
    if self.doc.jp10_readonly then return end
    return on_text_input(self, text, ...)
  end

  -- A read-only view of a file, such as a library's source.
  function J.make_readonly(doc)
    doc.jp10_readonly = true
  end

  -- The place a panel line names: "file:line:", "file:line", or "line N".
  function J.place_in(text, cwd)
    local file, line = text:match("^%s*([^%s:]+%.j10):(%d+)")
    if file then
      if not file:match("^/") and cwd then file = cwd .. PATHSEP .. file end
      return file, tonumber(line)
    end
    line = text:match("%f[%w]line (%d+)")
    if line then return nil, tonumber(line) end
  end

  -- Open FILE (or the last .j10 file, when nil) at LINE.
  function J.open_at(file, line)
    local doc
    if file then
      local ok, d = pcall(core.open_doc, file)
      if not ok then core.error("jp10: cannot open %s", file); return end
      doc = d
    else
      doc = J.last_doc
      if not doc then return end
    end
    -- a library's source is read-only, before its view becomes the active one
    if doc.abs_filename and J.is_library_file and J.is_library_file(doc.abs_filename) then
      J.make_readonly(doc)
    end
    local view = core.root_view:open_doc(doc)
    line = math.max(1, math.min(line or 1, #doc.lines))
    doc:set_selection(line, 1 + #(doc.lines[line]:match("^%s*")))
    view:scroll_to_line(line, true, true)
    core.set_active_view(view)
    return view
  end

  function J.panel_open_line(view)
    local line = view.doc:get_selection()
    local file, n = J.place_in(view.doc.lines[line] or "", view.cwd)
    if n then J.open_at(file or view.file, n) end
  end

  command.add(function()
    local v = core.active_view
    return v and v:is(PanelView), v
  end, {
    ["jp10:panel-open-line"] = function(v) J.panel_open_line(v) end,
  })
  J.bind("return", "jp10:panel-open-line")
  J.bind("keypad enter", "jp10:panel-open-line")
end
