-- =============================================================================
--  marks.lua - mistakes, marked on their lines
-- =============================================================================
--    F4         jp10:next-mark       the next mistake (after the cursor)
--    Shift+F4   jp10:previous-mark   the one before
--
--  When a .j10 file is saved, jp10 check and jp10 names run on it.  The
--  error (jp10 check stops at the first), every warning, and every name
--  nothing declares get a mark: a bar in the gutter and a wavy line under
--  the code.  When the cursor is on a marked line, a box under it shows the
--  whole message, with the line that says what to do.  A build marks its
--  mistakes the same way.
--
--  Marks move with their lines while you edit (lines added or removed above
--  them); a mark whose whole line is deleted goes away.  Copied from nasmkit
--  and changed to keep the hint lines.
-- =============================================================================
local core    = require "core"
local command = require "core.command"
local style   = require "core.style"
local Doc     = require "core.doc"
local DocView = require "core.docview"

return function(J)
  local marks = {}          -- [abs file] = { { line, kind, msg, hint }, ... }
  J.marks = marks

  local function color(kind)
    if kind == "warning" then return style.warn end
    return style.error
  end

  -- Read jp10's messages: "file:line: error: text", then the indented
  -- lines that say what to do.  Paths are made whole with DIR.
  local function parse(text, dir)
    local list, cur = {}, nil
    for line in (text .. "\n"):gmatch("(.-)\n") do
      local file, n, kind, msg = line:match("^(.-):(%d+): (%a+): (.*)$")
      if file and (kind == "error" or kind == "warning") then
        if not file:match("^/") then file = dir .. "/" .. file end
        cur = { file = file, line = tonumber(n), kind = kind, msg = msg, hint = {} }
        table.insert(list, cur)
      elseif cur and line:match("^%s+%S") then
        table.insert(cur.hint, (line:gsub("^%s+", "")))
      else
        cur = nil
      end
    end
    return list
  end
  J.parse_messages = parse

  local function sort(list)
    local rank = { error = 1, name = 2, warning = 3 }
    table.sort(list, function(a, b)
      if a.line ~= b.line then return a.line < b.line end
      return rank[a.kind] < rank[b.kind]
    end)
  end

  -- Put the marks of LIST in place of the old ones of the files in FILES
  -- (and of every file LIST names).
  local function replace(files, list)
    local new = {}
    for _, f in ipairs(files) do new[f] = {} end
    for _, m in ipairs(list) do
      new[m.file] = new[m.file] or {}
      table.insert(new[m.file], m)
    end
    for f, l in pairs(new) do sort(l); marks[f] = l end
    core.redraw = true
  end

  local function dir_of(path) return path:match("^(.*)/[^/]*$") or "." end

  -- After a build: its messages replace the marks of the file built.
  function J.marks_from_build(file, text, rc)
    local list = parse(text, dir_of(file))
    -- keep the names marks of the last save
    for _, m in ipairs(marks[file] or {}) do
      if m.kind == "name" then table.insert(list, m) end
    end
    replace({ file }, list)
  end

  -- jp10 check and jp10 names on FILE; the marks replace the old ones.
  local checking = {}
  function J.check_file(file)
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 then return end
    if checking[file] then checking[file].again = true; return end
    local job = {}
    checking[file] = job
    core.add_thread(function()
      repeat
        job.again = false
        local dir = dir_of(file)
        local _, err = J.capture({ jp10, "check", file }, nil, dir)
        local list = parse(err, dir)
        local out = J.capture({ jp10, "names", file }, nil, dir)
        for line in out:gmatch("[^\n]+") do
          local f, n, name = line:match("^(.-):(%d+): (.+)$")
          if f then
            n = tonumber(n)
            local dup = false
            for _, m in ipairs(list) do
              if m.file == f and m.line == n and m.msg:find(name, 1, true) then dup = true end
            end
            if not dup then
              table.insert(list, { file = f, line = n, kind = "name",
                                   msg = name .. " is not declared",
                                   hint = { "F2 declares it; F12 goes to the top sections." } })
            end
          end
        end
        replace({ file }, list)
        J.checked_count = (J.checked_count or 0) + 1
      until not job.again
      checking[file] = nil
    end)
  end

  local doc_save = Doc.save
  function Doc:save(...)
    local r = doc_save(self, ...)
    if J.is_j10(self) and not self.jp10_readonly then J.check_file(self.abs_filename) end
    return r
  end

  -- The marks on LINE of FILE, or nil.
  function J.line_marks(file, line)
    local list = file and marks[file]
    if not list then return nil end
    local found
    for _, m in ipairs(list) do
      if m.line == line then found = found or {}; table.insert(found, m) end
    end
    return found
  end

  -- ---- marks follow their lines ---------------------------------------------
  local raw_insert = Doc.raw_insert
  function Doc:raw_insert(line, col, text, ...)
    local list = self.abs_filename and marks[self.abs_filename]
    if list and not self.jp10_readonly then
      local _, n = text:gsub("\n", "")
      if n > 0 then
        local lead = #((self.lines[line] or ""):match("^[ \t]*"))
        for _, m in ipairs(list) do
          if m.line > line or (m.line == line and col <= lead + 1) then m.line = m.line + n end
        end
      end
    end
    return raw_insert(self, line, col, text, ...)
  end

  local raw_remove = Doc.raw_remove
  function Doc:raw_remove(line1, col1, line2, col2, ...)
    local list = self.abs_filename and marks[self.abs_filename]
    if list and line2 > line1 and not self.jp10_readonly then
      local head_kept = (self.lines[line1] or ""):sub(1, col1 - 1):match("%S") ~= nil
      local tail_kept = (self.lines[line2] or ""):sub(col2):match("%S") ~= nil
      local keep = {}
      for _, m in ipairs(list) do
        if m.line > line2 then
          m.line = m.line - (line2 - line1); table.insert(keep, m)
        elseif m.line == line2 then
          if tail_kept then m.line = line1; table.insert(keep, m) end
        elseif m.line == line1 then
          if head_kept then table.insert(keep, m) end
        elseif m.line < line1 then
          table.insert(keep, m)
        end
      end
      marks[self.abs_filename] = keep
    end
    return raw_remove(self, line1, col1, line2, col2, ...)
  end

  -- ---- drawing ----------------------------------------------------------------
  local function squiggle(x1, x2, y, c)
    local w = math.max(2, math.floor(2 * SCALE))
    local h = math.max(1, math.floor(SCALE + 0.5))
    local i = 0
    while x1 < x2 do
      renderer.draw_rect(x1, y + (i % 2) * h, math.min(w, x2 - x1), h, c)
      x1, i = x1 + w, i + 1
    end
  end

  local draw_line_text = DocView.draw_line_text
  function DocView:draw_line_text(line, x, y)
    local lh = draw_line_text(self, line, x, y)
    local list = J.is_j10(self.doc) and J.line_marks(self.doc.abs_filename, line)
    if list then
      local text = self.doc.lines[line] or ""
      local first = text:find("%S") or 1
      local last = #text:gsub("%s+$", "") + 1
      local x1 = x + self:get_col_x_offset(line, first)
      local x2 = x + self:get_col_x_offset(line, math.max(last, first))
      x2 = math.max(x2, x1 + self:get_font():get_width("    "))
      local uy = y + self:get_line_text_y_offset() + self:get_font():get_height()
                 - math.max(1, math.floor(SCALE))
      squiggle(x1, x2, uy, color(list[1].kind))
    end
    return lh
  end

  local draw_line_gutter = DocView.draw_line_gutter
  function DocView:draw_line_gutter(line, x, y, width)
    local lh = draw_line_gutter(self, line, x, y, width)
    local list = J.is_j10(self.doc) and J.line_marks(self.doc.abs_filename, line)
    if list then
      renderer.draw_rect(x, y, math.max(3, math.floor(3 * SCALE)), self:get_line_height(),
                         color(list[1].kind))
    end
    return lh
  end

  -- The text of the box for the marks on a line: one entry per line drawn.
  function J.mark_box_lines(list)
    local out = {}
    for _, m in ipairs(list) do
      local what = m.kind == "name" and "error" or m.kind
      table.insert(out, { color = color(m.kind), text = what .. ": " .. m.msg })
      for _, h in ipairs(m.hint) do table.insert(out, { color = style.text, text = "    " .. h }) end
    end
    return out
  end

  -- The box under the line the cursor is on.
  local draw = DocView.draw
  function DocView:draw(...)
    local r = draw(self, ...)
    if not J.is_j10(self.doc) or self.jp10_panel then return r end
    local line = self.doc:get_selection()
    local list = J.line_marks(self.doc.abs_filename, line)
    if not list then return r end
    local font = self:get_font()
    local lh = self:get_line_height()
    local pad = math.floor(4 * SCALE)
    local _, ly = self:get_line_screen_position(line)
    local x = self.position.x + self:get_gutter_width() + pad
    local y = ly + lh
    -- a line too long for the view wraps instead of being cut off
    local room = self.position.x + self.size.x - x - pad
    local cols = math.floor((room - 2 * pad) / font:get_width("m"))
    local rows = {}
    for _, row in ipairs(J.mark_box_lines(list)) do
      for _, piece in ipairs(J.wrap(row.text, cols, row.text:match("^ *"))) do
        table.insert(rows, { color = row.color, text = piece })
      end
    end
    J.last_mark_box = rows             -- (for the tests)
    local w = 0
    for _, row in ipairs(rows) do w = math.max(w, font:get_width(row.text)) end
    w = math.min(w + 2 * pad, room)
    local h = #rows * lh + 2 * pad
    if y + h > self.position.y + self.size.y then y = ly - h end   -- no room: above
    core.push_clip_rect(self.position.x, self.position.y, self.size.x, self.size.y)
    renderer.draw_rect(x - 1, y - 1, w + 2, h + 2, color(list[1].kind))
    renderer.draw_rect(x, y, w, h, style.background3 or style.background2)
    for i, row in ipairs(rows) do
      renderer.draw_text(font, row.text, x + pad, y + pad + (i - 1) * lh
                         + (lh - font:get_height()) / 2, row.color)
    end
    core.pop_clip_rect()
    return r
  end

  -- ---- F4, Shift+F4 -------------------------------------------------------------
  local function step(dir)
    local doc = J.active_j10()
    local file = doc and doc.abs_filename
    local list = file and marks[file]
    if not list or #list == 0 then core.log("jp10: no mistakes are marked"); return end
    local line = doc:get_selection()
    local target
    if dir > 0 then
      for _, m in ipairs(list) do if m.line > line then target = m; break end end
      target = target or list[1]
    else
      for i = #list, 1, -1 do if list[i].line < line then target = list[i]; break end end
      target = target or list[#list]
    end
    J.open_at(file, target.line)
  end
  command.add(J.in_j10, {
    ["jp10:next-mark"] = function() step(1) end,
    ["jp10:previous-mark"] = function() step(-1) end,
  })
  J.bind("f4", "jp10:next-mark")
  J.bind("shift+f4", "jp10:previous-mark")
end
