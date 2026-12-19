-- =============================================================================
--  regpanel.lua - the register panel, beside the code
-- =============================================================================
--  For the line the cursor is on, the state just before that line runs (the
--  place where the debugger would stop on it), from jp10 regs:
--
--      wc.j10:27  count
--      flags  set by line 26 (cmp): je jne jl jle jg jge ...
--      jne: skips the rest of line 28 when c is not '\n'
--      rax  c      i32   good        line 26
--      rcx  left   i64   good        on entry
--      r11  -            destroyed   line 25  the scratch work
--      line 27: cmp '\n', c
--          cmpl $10, %eax
--
--  On a line with a jump, a row says what it will do, in jp10's words worked
--  out from the compare that set the flags; stopped there while debugging,
--  it adds whether it will this time.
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
  -- A long row wraps instead of being cut off: at a space where it can,
  -- the rest indented by INDENT and four more spaces.  COLS is the width
  -- in characters (the code font is the same width for every one).
  function J.wrap(text, cols, indent)
    indent = (indent or "") .. "    "
    if cols < #indent + 8 or #text <= cols then return { text } end
    local out = {}
    while #text > cols do
      local cut = cols
      local space = text:sub(1, cols + 1):match(".*() ")
      if space and space - 1 > #indent + (cols - #indent) / 2 then cut = space - 1 end
      table.insert(out, text:sub(1, cut))
      text = indent .. text:sub(cut + 1):gsub("^ +", "")
    end
    table.insert(out, text)
    return out
  end

  -- Each row's lines and where it starts: self.lines[i] (a list of the
  -- texts drawn), self.tops[i] (in lines from the top), self.nlines.
  function RegPanel:lay_out()
    local cols = math.floor((self.size.x - 2 * style.padding.x) / font():get_width("m"))
    self.lines, self.tops, self.nlines = {}, {}, 0
    for i, r in ipairs(self.rows) do
      self.tops[i] = self.nlines
      if r.kind then
        self.lines[i] = { "" }
      else
        self.lines[i] = J.wrap(r.text, cols, r.text:match("^ *"))
      end
      self.nlines = self.nlines + #self.lines[i]
    end
  end

  function RegPanel:get_scrollable_size()
    return (self.nlines or #self.rows) * row_h() + 2 * style.padding.y
  end
  function RegPanel:update()
    local w = self:wanted_width()
    self:move_towards(self.size, "x", w, 0.4)
    self:build_rows()
    self:lay_out()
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

  -- Where the debugger finds each function's stack numbers and data:
  -- places[func] = { stack = { {name, type, offset} }, data = { {name, type, symbol} } }
  function J.parse_places(out)
    local places = {}
    for line in out:gmatch("[^\n]+") do
      local f = {}
      for field in (line .. "\t"):gmatch("(.-)\t") do table.insert(f, field) end
      if f[1] == "stackat" or f[1] == "data" then
        local p = places[f[2]] or { stack = {}, data = {} }
        places[f[2]] = p
        if f[1] == "stackat" then
          table.insert(p.stack, { name = f[3], type = f[4], offset = tonumber(f[5]) })
        else
          table.insert(p.data, { name = f[3], type = f[4], symbol = f[5] })
        end
      elseif f[1] == "at" then
        break
      end
    end
    return places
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

  J.parse_blocks = parse_blocks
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
      info.places = J.parse_places(out)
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
      elseif f[1] == "jump" then
        b.jump = f[2]           -- what the jump on this line will do, from jp10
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
  -- The rows for line LINE of DOC.  SNAP, while the program is stopped on
  -- that line, gives the values: a register or number shows its value only
  -- where jp10 regs says it holds one.  ASM_LINE is the line whose
  -- instructions are shown (the cursor's).
  function J.reg_rows(doc, line, show_unnamed, snap, asm_line)
    local rows = {}
    local function add(text, color, extra)
      local r = extra or {}
      r.text, r.color = text, color or style.text
      table.insert(rows, r)
      return r
    end
    if asm_line == nil then asm_line = line end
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
    local changed = snap and snap.changed or {}
    -- a good register or number: its value while stopped, else where it was set
    local function shown_value(e, value)
      if snap and e.state == "good" and value then return "= " .. J.value_text(value, e.type) end
      return note_text(e)
    end
    local block = info.blocks[line]
    if not block then
      add(name .. ":" .. line, dim or style.accent)
      add("line " .. line .. " is outside every function", style.dim)
    else
      local b = parse_block(block)
      add(name .. ":" .. line .. "  " .. b.func
          .. (b.from ~= line and ("  (as on line " .. b.from .. ")") or "")
          .. (snap and "  stopped" or ""), dim or style.accent)
      if b.never then
        add("this line never runs: no path reaches it", dim or style.warn)
      else
        local fl = b.flags or { state = "none" }
        local fc = changed.flags or nil
        if fl.state == "set" then
          add("flags  set by line " .. fl.line .. " (" .. fl.op .. "): " .. fl.jumps, dim,
              { place = fl.line, flags = true, changed = fc })
        elseif fl.state == "destroyed" then
          add("flags  destroyed by line " .. fl.line .. " (" .. fl.op .. "): no jump",
              dim or style.warn, { place = fl.line, flags = true })
        elseif fl.state == "mixed" then
          add("flags  different on different paths: no jump", dim or style.warn, { flags = true })
        else
          add("flags  not set: no jump", dim or style.dim, { flags = true })
        end
        -- A jump on this very line, in words from jp10 (worked out from the
        -- compare, never from a comment); stopped here, whether it will.
        if b.jump and b.from == line then
          local text = b.jump
          local name = text:match("^(%w+):")
          local l = snap and J.lights and J.lights()
          if l and l.flags and name then
            local yes = (" " .. l.taken .. " "):find(" " .. name .. " ", 1, true)
            text = text .. (yes and "  (this time it will)" or "  (this time it will not)")
          end
          add(text, dim or style.text, { place = fl.line, jump = true })
        end
        local unnamed = {}
        for _, e in ipairs(b.regs) do
          if e.names ~= "-" then
            local shown = (e.state == "good" and e.holder ~= "-") and e.holder or e.names
            local c = dim or (e.state == "good" and style.text or style.dim)
            local value = snap and snap.regs[e.reg]
            add(fit(e.reg, 5) .. fit(shown, 9) .. fit(e.type ~= "-" and e.type or "", 11)
                .. shown_value(e, value), c,
                { place = e.line ~= 0 and e.line or nil, reg = e.reg, names = e.names,
                  key = "reg:" .. e.reg, type = e.type, label = e.reg .. " " .. shown,
                  value = snap and e.state == "good" and value or nil,
                  changed = changed["reg:" .. e.reg] and e.state == "good" or nil })
          else
            table.insert(unnamed, e)
          end
        end
        -- the function's numbers: on its stack, and in data
        local places = info.places and info.places[b.func]
        local data = places and places.data or {}
        if #b.stack > 0 or #data > 0 then add("variables", dim or style.dim) end
        for _, e in ipairs(b.stack) do
          local v = snap and snap.vars[e.name]
          add("     " .. fit(e.name, 9) .. fit(e.type, 11) .. shown_value(e, v and v.value),
              dim or (e.state == "good" and style.text or style.dim),
              { place = e.line ~= 0 and e.line or nil, names = e.name, key = "var:" .. e.name,
                type = e.type, label = e.name, addr = v and v.addr,
                value = snap and e.state == "good" and v and v.value or nil,
                changed = changed["var:" .. e.name] and e.state == "good" or nil })
        end
        for _, d in ipairs(data) do
          local v = snap and snap.vars[d.name]
          local text = (v and v.value) and ("= " .. J.value_text(v.value, d.type)) or "data"
          add("     " .. fit(d.name, 9) .. fit(d.type, 11) .. text, dim,
              { names = d.name, key = "var:" .. d.name, type = d.type, label = d.name,
                addr = v and v.addr, value = v and v.value, changed = changed["var:" .. d.name] })
        end
        add("no name (Ctrl+Alt+H " .. (show_unnamed and "hides)" or "shows)"), dim or style.dim)
        if show_unnamed then
          local empty = {}
          for _, e in ipairs(unnamed) do
            if e.state == "empty" then
              table.insert(empty, e.reg)
            else
              add(fit(e.reg, 5) .. fit("-", 20) .. note_text(e), dim or style.dim,
                  { place = e.line ~= 0 and e.line or nil, reg = e.reg, key = "reg:" .. e.reg,
                    type = "u64", label = e.reg })
            end
          end
          if #empty > 0 then
            add("empty: " .. table.concat(empty, " "), dim or style.dim)
          end
        end
      end
    end
    if asm_line == false then return rows end     -- (a library: no instructions line)
    local a = info.asm and info.asm[asm_line]
    if a then
      add("line " .. asm_line .. ": " .. a.source:gsub("^%s+", ""), dim or style.accent,
          { place = asm_line, instr = true })
      if #a.code == 0 then add("    no instructions", style.dim, { instr = true }) end
      for _, c in ipairs(a.code) do add("    " .. c, dim or style.syntax["function"], { instr = true }) end
    else
      add("line " .. asm_line .. ": no instructions", style.dim, { instr = true })
    end
    return rows
  end

  -- Stopped in a library: jp10 regs covers only the program, so the
  -- registers are shown raw, and said to be.
  function J.library_rows(snap)
    local rows = {}
    local file = (snap.file or "?"):match("([^/]*)$")
    table.insert(rows, { text = file .. ":" .. tostring(snap.line) .. "  " .. tostring(snap.func)
                         .. "  stopped", color = style.accent })
    table.insert(rows, { text = "a library: jp10 regs gives no names here,", color = style.dim })
    table.insert(rows, { text = "so the registers are shown as they are", color = style.dim })
    for _, r in ipairs { "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
                         "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15" } do
      local v = snap.regs[r]
      if v then
        table.insert(rows, { text = fit(r, 5) .. string.format("0x%x", v), color = style.text,
                             reg = r, key = "reg:" .. r, type = "u64", label = r, value = v,
                             changed = snap.changed["reg:" .. r] })
      end
    end
    -- the xmm registers (stage 8): their low 64 bits, read as an f64
    for i = 0, 15 do
      local r = "xmm" .. i
      local v = snap.regs[r]
      if v then
        table.insert(rows, { text = fit(r, 6) .. "= " .. J.value_text(v, "f64"), color = style.text,
                             reg = r, key = "reg:" .. r, type = "f64", label = r, value = v,
                             changed = snap.changed["reg:" .. r] })
      end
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

  local FLAGS = { "ZF", "SF", "CF", "OF", "PF" }
  J.FLAG_NAMES = FLAGS

  local function light_rows()
    local l = J.lights()
    local rows = {}
    table.insert(rows, { kind = "flags", text = "", color = style.text, lights = l })
    local bits = l and l.bits or 64
    if l and l.decimal == 64 then
      -- a decimal (stage 8): its sign, its exponent and its fraction
      table.insert(rows, { kind = "bits", parts = { { "sign", 63, 63 }, { "exponent", 62, 52 } },
                           text = "", color = style.text, lights = l })
      table.insert(rows, { kind = "bits", parts = { { "fraction", 51, 32 } }, text = "",
                           color = style.text, lights = l })
      table.insert(rows, { kind = "bits", parts = { { "", 31, 0 } }, text = "",
                           color = style.text, lights = l })
    elseif l and l.decimal == 32 then
      table.insert(rows, { kind = "bits", parts = { { "sign", 31, 31 }, { "exponent", 30, 23 } },
                           text = "", color = style.text, lights = l })
      table.insert(rows, { kind = "bits", parts = { { "fraction", 22, 0 } }, text = "",
                           color = style.text, lights = l })
    else
      if bits > 32 then
        table.insert(rows, { kind = "bits", high = 63, low = 32, text = "", color = style.text, lights = l })
      end
      table.insert(rows, { kind = "bits", high = math.min(bits, 32) - 1, low = 0, text = "",
                           color = style.text, lights = l })
    end
    if l then
      table.insert(rows, { text = l.label or "", color = style.accent })
      if l.decimal and l.value then
        table.insert(rows, { text = J.decimal_parts(l.value, l.decimal), color = style.dim })
      end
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
    elseif r.parts then
      -- a decimal: each part with its name in front, the names in one column
      local cx = x
      local col = font():get_width("fraction ")
      for i, part in ipairs(r.parts) do
        local name, high, low = part[1], part[2], part[3]
        renderer.draw_text(font(), name, cx, y + (h - font():get_height()) / 2, style.dim)
        cx = cx + (i == 1 and col or font():get_width(name .. " ")) + rad
        for bit = high, low, -1 do
          local lit = l and l.value and J.bit_of and J.bit_of(l.value, bit) == 1
          draw_light(cx, cy, rad, lit)
          table.insert(hits, { x = cx, y = cy, r = rad + 1, bit = bit })
          cx = cx + step
          if bit % 4 == 0 and bit ~= low then cx = cx + gap end
        end
        cx = cx + gap
      end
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
    local cursor = doc:get_selection()
    local S = J.debug_session and J.debug_session()
    local snap = S and not S.running and S.snap
    self.rows = light_rows()
    self.first_info_row = #self.rows + 1
    local info_rows
    if snap and snap.file == doc.abs_filename then
      info_rows = J.reg_rows(doc, snap.line, self.show_unnamed, snap, cursor)
    elseif snap and snap.file and J.file_info and J.file_info(snap.file) then
      -- stopped in a library: its own names and states, from jp10 regs
      local lib = { filename = snap.file, jp10_info = J.file_info(snap.file) }
      info_rows = J.reg_rows(lib, snap.line, self.show_unnamed, snap, false)
    elseif snap and snap.file then
      info_rows = J.library_rows(snap)
    else
      info_rows = J.reg_rows(doc, cursor, self.show_unnamed)
    end
    for _, r in ipairs(info_rows) do table.insert(self.rows, r) end
    -- the name under the cursor chooses its row (not when stepping moved
    -- the cursor); a click chooses one too; the choice stays while stepping
    local sc = J.stop_cursor
    local moved_by_step = sc and sc.doc == doc and sc.line == cursor
    if core.active_view ~= self and not moved_by_step then
      local word = J.word_at_cursor and J.word_at_cursor(doc)
      if word and word ~= self.last_word then
        for _, r in ipairs(self.rows) do
          if r.names and r.key then
            for n in r.names:gmatch("[^/]+") do if n == word then self.chosen = r.key end end
          end
        end
      end
      self.last_word = word
    end
    self.selected = nil
    for i, r in ipairs(self.rows) do
      if self.chosen and r.key == self.chosen then self.selected = i end
    end
  end

  -- The chosen register or variable, as the lights show it.
  function J.selected_item()
    local p = J.reg_panel()
    if not (p and p.chosen) then return nil end
    for _, r in ipairs(p.rows) do
      if r.key == p.chosen then return r end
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
    if not self.lines or #self.lines ~= #self.rows then self:lay_out() end
    for i, r in ipairs(self.rows) do
      local lines = self.lines[i] or { r.text }
      local rh = h * #lines
      if i == self.selected then
        renderer.draw_rect(self.position.x, y, self.size.x, rh, style.line_highlight)
      end
      if r.changed then
        -- changed by the last step: a bar at the left, and the text bright
        renderer.draw_rect(self.position.x, y, math.max(3, math.floor(4 * SCALE)), rh, style.accent)
      end
      if r.kind then
        draw_lights_row(r, x, y, h, width, self.light_hits)
      else
        for k, text in ipairs(lines) do
          renderer.draw_text(font(), text, x, y + (k - 1) * h + (h - font():get_height()) / 2,
                             r.changed and style.accent or r.color)
        end
      end
      y = y + rh
    end
    core.pop_clip_rect()
    self:draw_scrollbar()
  end

  -- The middle of row I on the screen (for the tests' clicks).
  function J.reg_row_y(i)
    local p = J.reg_panel()
    p:lay_out()
    return p.position.y + style.padding.y - p.scroll.y + (p.tops[i] or (i - 1)) * row_h()
           + row_h() / 2
  end

  function RegPanel:row_at(y)
    self:lay_out()
    local at = math.floor((y - self.position.y - style.padding.y + self.scroll.y) / row_h())
    for i = #self.rows, 1, -1 do
      if self.tops[i] <= at then
        if at < self.tops[i] + #self.lines[i] then return i end
        return nil
      end
    end
  end

  function RegPanel:open_row(i)
    local r = self.rows[i]
    if r and r.place and J.current_doc then
      J.open_at(J.current_doc.abs_filename, r.place)
    end
  end

  function RegPanel:on_mouse_pressed(button, x, y, clicks)
    if RegPanel.super.on_mouse_pressed(self, button, x, y, clicks) then return true end
    -- a light: flip it in the stopped program
    for _, hit in ipairs(self.light_hits or {}) do
      if (x - hit.x) ^ 2 + (y - hit.y) ^ 2 <= hit.r ^ 2 then
        if J.flip then J.flip(hit) end
        return true
      end
    end
    local i = self:row_at(y)
    if i then
      self.selected = i
      if self.rows[i].key then self.chosen = self.rows[i].key end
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
      panel.chosen = panel.rows[panel.selected].key or panel.chosen
    end,
    ["jp10:regs-down"] = function()
      panel.selected = math.min(#panel.rows, (panel.selected or 0) + 1)
      panel.chosen = panel.rows[panel.selected].key or panel.chosen
    end,
    ["jp10:regs-open"] = function() panel:open_row(panel.selected) end,
  })
  J.bind("ctrl+alt+h", "jp10:toggle-unnamed")
  J.bind("up", "jp10:regs-up")
  J.bind("down", "jp10:regs-down")
  J.bind("return", "jp10:regs-open")
end
