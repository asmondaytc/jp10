-- =============================================================================
--  regpanel.lua - the register panel, beside the code
-- =============================================================================
--  For the line the cursor is on, the state just before that line runs (the
--  place where the debugger would stop on it), from jp10 regs:
--
--      wc.j10:27  count
--      flags  set by line 26 (cmp): je jne jl jle jg jge ...
--      rax  c      i32   good        line 26
--      rcx  left   i64   good        on entry
--      r11  -            destroyed   line 25  the scratch work
--      line 27: cmp '\n', c
--          cmpl $10, %eax
--
--  It follows the cursor in the unsaved text: after each change, one call
--  to jp10 regs --text and one to jp10 asm --text give every line.  If the
--  text has a mistake, the panel keeps the last information it had, greyed,
--  under a heading that says it is old.  A register with no value, or flags
--  that are not set, say so: no number is ever shown as if it meant
--  something.
--
--    click a row          select it (the name under the cursor in the code
--                         selects its row too)
--    double-click, Enter  go to the line the row names
--    Up, Down             move the selection, when the panel has the focus
--    Ctrl+Alt+H           show or hide the registers with no name
--
--  The panel is docked on the right; it is drawn, not a document, so nothing
--  can be typed into it.  It shows while the last file you were in is a .j10
--  file.
-- =============================================================================
local core    = require "core"
local common  = require "core.common"
local command = require "core.command"
local config  = require "core.config"
local style   = require "core.style"
local View    = require "core.view"
local DocView = require "core.docview"

return function(J)
  config.plugins.jp10.regs_columns = config.plugins.jp10.regs_columns or 46

  local RegPanel = View:extend()
  J.RegPanel = RegPanel

  function RegPanel:new()
    RegPanel.super.new(self)
    self.jp10_panel = true
    self.scrollable = true
    self.rows = {}
    self.selected = nil
    self.show_unnamed = true
    self.target_width = nil
  end
  function RegPanel:get_name() return "registers" end
  function RegPanel:supports_text_input() return false end

  local function font() return style.code_font end
  local function row_h() return math.floor(font():get_height() * 1.25) end

  function RegPanel:wanted_width()
    if not J.current_doc then return 0 end
    return self.target_width
        or font():get_width("m") * config.plugins.jp10.regs_columns + 2 * style.padding.x
  end
  function RegPanel:set_target_size(axis, value)
    if axis == "x" then self.target_width = value; return true end
  end
  function RegPanel:get_scrollable_size()
    return #self.rows * row_h() + 2 * style.padding.y
  end
  function RegPanel:update()
    local w = self:wanted_width()
    self:move_towards(self.size, "x", w, 0.4)
    self:build_rows()
    RegPanel.super.update(self)
  end

  -- ---- the information, per document ------------------------------------------
  -- doc.jp10_info = { id, blocks = { [line] = text }, asm = { [line] = {...} },
  --                   old = false or "the first line of the mistake" }
  local function dir_of(path) return path:match("^(.*)/[^/]*$") or "." end

  local function parse_blocks(out)
    local blocks = {}
    local cur, lines = nil, nil
    for line in out:gmatch("[^\n]+") do
      local n = line:match("^at\t(%d+)\t")
      if n then
        if cur then blocks[cur] = table.concat(lines, "\n") end
        cur, lines = tonumber(n), { line }
      elseif cur then
        table.insert(lines, line)
      end
    end
    if cur then blocks[cur] = table.concat(lines, "\n") end
    return blocks
  end

  local function parse_asm(out)
    local asm, cur = {}, nil
    for line in out:gmatch("[^\n]*") do
      local n, src = line:match("^%s*(%d+)  (.*)$")
      if n then
        cur = { source = src, code = {} }
        asm[tonumber(n)] = cur
      elseif cur then
        local ins = line:match("^%s+(%S.*)$")
        if ins and not ins:match("^%.") and not ins:match(":$") then
          table.insert(cur.code, (ins:gsub("%s+", " ")))
        end
      end
    end
    return asm
  end

  local refreshing = false
  local function refresh(doc)
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 then return end
    refreshing = true
    local id = doc:get_change_id()
    local file, text = doc.abs_filename, J.doc_text(doc)
    local out, err, rc = J.capture({ jp10, "regs", "--text", file }, text, dir_of(file))
    local info = doc.jp10_info or { blocks = {}, asm = {} }
    if rc == 0 then
      local aout, _, arc = J.capture({ jp10, "asm", "--text", file }, text, dir_of(file))
      info.blocks = parse_blocks(out)
      if arc == 0 then info.asm = parse_asm(aout) end
      info.old = false
    else
      local first = err:match("^[^\n]*error:[^\n]*") or err:match("[^\n]+") or "jp10 regs failed"
      info.old = first:gsub("^.*/", "")
    end
    info.id = id
    doc.jp10_info = info
    refreshing = false
    J.regs_refreshed = (J.regs_refreshed or 0) + 1
    core.redraw = true
  end
  J.refresh_regs = refresh

  -- Ask again after each change, a moment after the typing stops.
  core.add_thread(function()
    local seen, since = nil, 0
    while true do
      local doc = J.current_doc
      if doc and not refreshing and doc.abs_filename and not doc.jp10_readonly then
        local id = doc:get_change_id()
        local info = doc.jp10_info
        if not info or info.id ~= id then
          if seen ~= id then seen, since = id, system.get_time() end
          if not info or system.get_time() - since > 0.3 then refresh(doc) end
        end
      end
      coroutine.yield(0.1)
    end
  end)

  -- Which .j10 document the panel follows: the last one active.
  local set_active_view = core.set_active_view
  function core.set_active_view(view)
    if view and view:is(DocView) and not view.jp10_panel and view ~= core.command_view then
      if J.is_j10(view.doc) and not view.doc.jp10_readonly then
        J.current_doc, J.current_view = view.doc, view
      elseif view.doc and not view.doc.jp10_readonly then
        J.current_doc, J.current_view = nil, nil
      end
    end
    return set_active_view(view)
  end

  -- ---- rows -------------------------------------------------------------------
  -- A row: { text, color, place (a line to go to), reg (a register), name }
  local function fit(s, n) s = s or ""; return s .. string.rep(" ", math.max(1, n - #s)) end

  local function parse_block(text)
    local b = { regs = {}, stack = {} }
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local f = {}
      for field in (line .. "\t"):gmatch("(.-)\t") do table.insert(f, field) end
      if f[1] == "at" then
        b.line, b.func, b.from, b.fline = tonumber(f[2]), f[3], tonumber(f[4]), tonumber(f[5])
      elseif f[1] == "never" then
        b.never = true
      elseif f[1] == "reg" then
        table.insert(b.regs, { reg = f[2], names = f[3], holder = f[4], type = f[5],
                               state = f[6], line = tonumber(f[7]), why = f[8] })
      elseif f[1] == "stack" then
        table.insert(b.stack, { name = f[2], type = f[3], state = f[4],
                                line = tonumber(f[5]), why = f[6] })
      elseif f[1] == "flags" then
        b.flags = { state = f[2], line = tonumber(f[3]), op = f[4], jumps = f[5] }
      end
    end
    return b
  end
  J.parse_regs_block = parse_block

  -- What a note says: good, empty, destroyed; the line; and why.
  local function note_text(e)
    if e.state == "good" then
      return fit("good", 11) .. (e.line == 0 and "on entry" or ("line " .. e.line))
    elseif e.state == "empty" then
      return "empty: no value yet"
    else
      return fit("destroyed", 11) .. "line " .. e.line .. (e.why ~= "" and ("  " .. e.why) or "")
    end
  end

  -- The rows for line LINE of DOC.
  function J.reg_rows(doc, line, show_unnamed)
    local rows = {}
    local function add(text, color, extra)
      local r = extra or {}
      r.text, r.color = text, color or style.text
      table.insert(rows, r)
      return r
    end
    local name = doc.filename and doc.filename:match("([^/]*)$") or "?"
    local info = doc.jp10_info
    if not info then
      add(name .. ":" .. line, style.accent)
      add("asking jp10 ...", style.dim)
      return rows
    end
    local dim = info.old and style.dim or nil
    if info.old then
      add("old: " .. info.old, style.warn, { place = tonumber(info.old:match(":(%d+):")) })
    end
    local block = info.blocks[line]
    if not block then
      add(name .. ":" .. line, dim or style.accent)
      add("line " .. line .. " is outside every function", style.dim)
    else
      local b = parse_block(block)
      add(name .. ":" .. line .. "  " .. b.func
          .. (b.from ~= line and ("  (as on line " .. b.from .. ")") or ""), dim or style.accent)
      if b.never then
        add("this line never runs: no path reaches it", dim or style.warn)
      else
        local fl = b.flags or { state = "none" }
        if fl.state == "set" then
          add("flags  set by line " .. fl.line .. " (" .. fl.op .. "): " .. fl.jumps, dim,
              { place = fl.line, flags = true })
        elseif fl.state == "destroyed" then
          add("flags  destroyed by line " .. fl.line .. " (" .. fl.op .. "): no jump",
              dim or style.warn, { place = fl.line, flags = true })
        elseif fl.state == "mixed" then
          add("flags  different on different paths: no jump", dim or style.warn, { flags = true })
        else
          add("flags  not set: no jump", dim or style.dim, { flags = true })
        end
        local unnamed = {}
        for _, e in ipairs(b.regs) do
          if e.names ~= "-" then
            local shown = (e.state == "good" and e.holder ~= "-") and e.holder or e.names
            local c = dim or (e.state == "good" and style.text or style.dim)
            add(fit(e.reg, 5) .. fit(shown, 9) .. fit(e.type ~= "-" and e.type or "", 11)
                .. note_text(e), c,
                { place = e.line ~= 0 and e.line or nil, reg = e.reg, names = e.names })
          else
            table.insert(unnamed, e)
          end
        end
        if #b.stack > 0 then add("stack", dim or style.dim) end
        for _, e in ipairs(b.stack) do
          add("     " .. fit(e.name, 9) .. fit(e.type, 11) .. note_text(e),
              dim or (e.state == "good" and style.text or style.dim),
              { place = e.line ~= 0 and e.line or nil, names = e.name })
        end
        add("no name (Ctrl+Alt+H " .. (show_unnamed and "hides)" or "shows)"), dim or style.dim)
        if show_unnamed then
          local empty = {}
          for _, e in ipairs(unnamed) do
            if e.state == "empty" then
              table.insert(empty, e.reg)
            else
              add(fit(e.reg, 5) .. fit("-", 20) .. note_text(e), dim or style.dim,
                  { place = e.line ~= 0 and e.line or nil, reg = e.reg })
            end
          end
          if #empty > 0 then
            add("empty: " .. table.concat(empty, " "), dim or style.dim)
          end
        end
      end
    end
    local a = info.asm and info.asm[line]
    if a then
      add("line " .. line .. ": " .. a.source:gsub("^%s+", ""), dim or style.accent,
          { place = line, instr = true })
      if #a.code == 0 then add("    no instructions", style.dim, { instr = true }) end
      for _, c in ipairs(a.code) do add("    " .. c, dim or style.syntax["function"], { instr = true }) end
    else
      add("line " .. line .. ": no instructions", style.dim, { instr = true })
    end
    return rows
  end

  -- ---- the lights --------------------------------------------------------------
  -- At the top of the panel: a row of lights for the flags, and two rows of
  -- 32 for the selected register or variable, highest bit on the left, in
  -- groups of four.  Without a program stopped in the debugger they are all
  -- dark, and a line says how to light them.  J.lights() (debug.lua) gives
  -- { flags = { ZF = 0/1, ... }, taken = "je ...", bits = n, value = "..",
  --   label = "..." }, or nil.
  J.lights = J.lights or function() return nil end

  local FLAGS = { "ZF", "SF", "CF", "OF" }
  J.FLAG_NAMES = FLAGS

  local function light_rows()
    local l = J.lights()
    local rows = {}
    table.insert(rows, { kind = "flags", text = "", color = style.text, lights = l })
    local bits = l and l.bits or 64
    if bits > 32 then
      table.insert(rows, { kind = "bits", high = 63, low = 32, text = "", color = style.text, lights = l })
    end
    table.insert(rows, { kind = "bits", high = math.min(bits, 32) - 1, low = 0, text = "",
                         color = style.text, lights = l })
    if l then
      table.insert(rows, { text = l.label or "", color = style.accent })
    else
      table.insert(rows, { text = "Lights: press F9 to start debugging", color = style.dim })
    end
    table.insert(rows, { text = "", color = style.dim })
    return rows
  end
  J.light_rows = light_rows

  -- A round light: a filled disc, lit or dark.
  local function draw_light(cx, cy, r, lit)
    local on = style.accent
    local off = style.background3 or style.dim
    for dy = -r, r do
      local w = math.floor(math.sqrt(r * r - dy * dy) + 0.5)
      renderer.draw_rect(cx - w, cy + dy, 2 * w + 1, 1, lit and on or off)
    end
    if not lit then
      -- a rim, so a dark light still shows as a light
      for dy = -r, r do
        local w = math.floor(math.sqrt(r * r - dy * dy) + 0.5)
        renderer.draw_rect(cx - w, cy + dy, 1, 1, style.dim)
        renderer.draw_rect(cx + w, cy + dy, 1, 1, style.dim)
      end
    end
  end

  -- The size of a light and the gap between groups of four, for the width.
  local function light_size(width)
    local gap = math.floor(6 * SCALE)
    local step = math.floor((width - 7 * gap) / 32)
    step = math.max(4, math.min(step, math.floor(font():get_height() * 0.9)))
    return step, gap
  end

  -- Draw a lights row at X, Y; returns the places that can be clicked.
  local function draw_lights_row(r, x, y, h, width, hits)
    local step, gap = light_size(width)
    local rad = math.max(2, math.floor(step / 2) - 1)
    local cy = y + math.floor(h / 2)
    local l = r.lights
    if r.kind == "flags" then
      local cx = x
      for _, f in ipairs(FLAGS) do
        renderer.draw_text(font(), f, cx, y + (h - font():get_height()) / 2, style.text)
        cx = cx + font():get_width(f .. " ") + rad
        local lit = l and l.flags and l.flags[f] == 1
        draw_light(cx, cy, rad, lit)
        table.insert(hits, { x = cx, y = cy, r = rad + 2, flag = f })
        cx = cx + rad + font():get_width("  ")
      end
      local taken = l and l.taken and ("taken: " .. l.taken) or ""
      renderer.draw_text(font(), taken, cx, y + (h - font():get_height()) / 2, style.dim)
    else
      local cx = x + rad
      for bit = r.high, r.low, -1 do
        local lit = l and l.value and J.bit_of and J.bit_of(l.value, bit) == 1
        if bit <= r.high and l and l.bits and bit >= l.bits then lit = false end
        draw_light(cx, cy, rad, lit)
        table.insert(hits, { x = cx, y = cy, r = rad + 1, bit = bit })
        cx = cx + step
        if bit % 4 == 0 then cx = cx + gap end
      end
    end
  end

  function RegPanel:build_rows()
    local doc = J.current_doc
    if not doc then self.rows = {}; return end
    local line = doc:get_selection()
    self.rows = light_rows()
    self.first_info_row = #self.rows + 1
    for _, r in ipairs(J.reg_rows(doc, line, self.show_unnamed)) do table.insert(self.rows, r) end
    -- the name under the cursor selects its row, unless one was clicked
    if core.active_view ~= self then
      self.selected = nil
      local word = J.word_at_cursor and J.word_at_cursor(doc)
      if word then
        for i, r in ipairs(self.rows) do
          if r.names then
            for n in r.names:gmatch("[^/]+") do if n == word then self.selected = i end end
          end
        end
      end
    end
  end

  function RegPanel:draw()
    self:draw_background(style.background2)
    if self.size.x < 10 then return end
    local x, y = self.position.x + style.padding.x, self.position.y + style.padding.y - self.scroll.y
    local h = row_h()
    core.push_clip_rect(self.position.x, self.position.y, self.size.x, self.size.y)
    self.light_hits = {}
    local width = self.size.x - 2 * style.padding.x
    for i, r in ipairs(self.rows) do
      if i == self.selected then
        renderer.draw_rect(self.position.x, y, self.size.x, h, style.line_highlight)
      end
      if r.kind then
        draw_lights_row(r, x, y, h, width, self.light_hits)
      else
        renderer.draw_text(font(), r.text, x, y + (h - font():get_height()) / 2, r.color)
      end
      y = y + h
    end
    core.pop_clip_rect()
    self:draw_scrollbar()
  end

  function RegPanel:row_at(y)
    local i = math.floor((y - self.position.y - style.padding.y + self.scroll.y) / row_h()) + 1
    if self.rows[i] then return i end
  end

  function RegPanel:open_row(i)
    local r = self.rows[i]
    if r and r.place and J.current_doc then
      J.open_at(J.current_doc.abs_filename, r.place)
    end
  end

  function RegPanel:on_mouse_pressed(button, x, y, clicks)
    if RegPanel.super.on_mouse_pressed(self, button, x, y, clicks) then return true end
    local i = self:row_at(y)
    if i then
      self.selected = i
      if clicks == 2 then self:open_row(i) end
    end
    return true
  end

  -- ---- the panel, docked on the right ---------------------------------------------
  local panel
  function J.reg_panel() return panel end
  core.add_thread(function()
    panel = RegPanel()
    local node = core.root_view:get_primary_node()
    node:split("right", panel, { x = true }, true)
    local view = core.active_view
    if view and view:is(DocView) and J.is_j10(view.doc) then
      J.current_doc, J.current_view = view.doc, view
    end
  end)

  command.add(function()
    return J.active_j10() ~= nil or core.active_view == panel
  end, {
    ["jp10:toggle-unnamed"] = function()
      if panel then panel.show_unnamed = not panel.show_unnamed end
    end,
  })
  command.add(function() return panel and core.active_view == panel end, {
    ["jp10:regs-up"] = function()
      panel.selected = math.max(1, (panel.selected or 2) - 1)
    end,
    ["jp10:regs-down"] = function()
      panel.selected = math.min(#panel.rows, (panel.selected or 0) + 1)
    end,
    ["jp10:regs-open"] = function() panel:open_row(panel.selected) end,
  })
  J.bind("ctrl+alt+h", "jp10:toggle-unnamed")
  J.bind("up", "jp10:regs-up")
  J.bind("down", "jp10:regs-down")
  J.bind("return", "jp10:regs-open")
end
