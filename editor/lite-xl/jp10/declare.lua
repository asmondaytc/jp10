-- =============================================================================
--  declare.lua - the declare key and the jump key
-- =============================================================================
--    F2    jp10:declare   declare the name under the cursor
--    F12   jp10:jump      go to its declaration; again to go back
--
--  Declare: a one-line prompt takes the whole entry, and its first word says
--  where it goes:
--
--      const N = 5            data total : i64 = 0     buffers buf : u8[64]
--      text usage = "..."     use print                regs r12 n : i64
--      stack keep : i64       uses rate                changes rcx
--
--  regs, stack, uses and changes go to the function the cursor is in.  The
--  entry goes at the end of its section, indented like the entries above it,
--  in one edit, so one undo takes it away; the cursor and the view stay where
--  they are.  A section that does not exist yet is made, in its place in the
--  order.  The name under the cursor is a hint in the prompt's list, not
--  typed text: Tab fills it in.  For regs, the list shows the free registers.
--  Nothing is added that you did not type.
--
--  Whether a name is declared, where, and which registers are free, come
--  from jp10 where.
-- =============================================================================
local core    = require "core"
local command = require "core.command"

return function(J)
  local ORDER = { "const", "struct", "data", "buffers", "text", "functions", "code" }
  local KINDS = { const = true, data = true, buffers = true, text = true, use = true,
                  regs = true, stack = true, uses = true, changes = true }

  local function dir_of(path) return path:match("^(.*)/[^/]*$") or "." end

  function J.is_library_file(path)
    return path:sub(1, #J.root + 5) == J.root .. "/lib/"
  end

  -- The name under (or just before) the cursor, or nil.
  function J.word_at_cursor(doc)
    local line, col = doc:get_selection()
    local text = doc.lines[line] or ""
    local s = col
    while s > 1 and text:sub(s - 1, s - 1):match("[%w_]") do s = s - 1 end
    local e = col
    while text:sub(e, e):match("[%w_]") do e = e + 1 end
    local word = text:sub(s, e - 1)
    if word:match("^[%a_][%w_]*$") then return word, line end
  end

  -- jp10 where for NAME on LINE of DOC's unsaved text: the place ("-" for
  -- none), the free registers, and an error message.  From a thread.
  function J.where(doc, line, name)
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 then return nil, {}, "jp10 was not found" end
    local file = doc.abs_filename
    local out, err, rc = J.capture({ jp10, "where", "--text", file, tostring(line), name },
                                   J.doc_text(doc), dir_of(file))
    if rc ~= 0 then return nil, {}, (err:match("[^\n]+") or "jp10 where failed") end
    local place = out:match("^([^\n]*)")
    local free = {}
    local list = out:match("\nfree\t([^\n]*)")
    for r in (list or ""):gmatch("%S+") do table.insert(free, r) end
    return place, free, nil
  end

  -- ---- where things are in the text -----------------------------------------
  local function top_word(text)            -- the word at column 1, or nil
    return text:match("^([%a_][%w_]*)")
  end

  -- The first line of section KW at column 1, or nil.
  local function section_line(doc, kw)
    for i, text in ipairs(doc.lines) do
      if top_word(text) == kw then return i end
    end
  end

  -- The last line that belongs to the section starting at FIRST: up to the
  -- next line with something (code or a comment) at column 1.
  local function section_last(doc, first)
    local last = first
    for i = first + 1, #doc.lines do
      local text = doc.lines[i]
      if text:match("^%S") then break end
      if text:match("%S") then last = i end
    end
    return last
  end

  -- The function the cursor's LINE is in: its first and last lines, and name.
  local function function_at(doc, line)
    for i = line, 1, -1 do
      local text = doc.lines[i]
      local name = text:match("^function%s+([%a_][%w_]*)")
      if name then
        for k = i + 1, #doc.lines do
          if doc.lines[k]:match("^}") then
            if line <= k then return i, k, name end
            return nil
          end
        end
        return i, #doc.lines, name
      end
      if i < line and text:match("^}") then return nil end
    end
  end

  local function indent_of(text) return #(text:match("^[ \t]*")) end
  local function pad(kw, width) return kw .. string.rep(" ", math.max(1, width - #kw)) end
  local function line_end(doc, line) return #doc.lines[line] end   -- before its \n

  -- A list in a block: the line starting with KW in lines (from, to], and the
  -- last of its continuation lines (more indented than KW).
  local function list_in(doc, kw, from, to)
    for i = from + 1, to do
      local lead, word, gap = doc.lines[i]:match("^([ \t]+)([%a_]+)([ \t]+)%S")
      if word == kw then
        local last = i
        for k = i + 1, to do
          local text = doc.lines[k]
          if text:match("%S") and indent_of(text) > #lead then last = k else break end
        end
        return i, last, #lead + #word + #gap
      end
    end
  end

  -- Where the entry goes: the line and column of the insert, and the text.
  local function placement(doc, cursor_line, entry)
    local kw, rest = entry:match("^%s*([%a_]+)%s+(.-)%s*$")
    if not kw or not KINDS[kw] or rest == "" then
      return nil, "start the entry with const, data, buffers, text, use, regs, stack, "
                  .. "uses or changes, then the rest of it"
    end

    if kw == "use" then
      local last
      for i, text in ipairs(doc.lines) do
        local w = top_word(text)
        if w == "use" or ((w == "program" or w == "library") and not last) then last = i end
      end
      if last then return last, line_end(doc, last), "\nuse " .. rest end
      return 1, 1, "use " .. rest .. "\n"
    end

    if kw == "const" or kw == "data" or kw == "buffers" or kw == "text" then
      local first = section_line(doc, kw)
      if first then
        local last = section_last(doc, first)
        local gap = doc.lines[first]:match("^" .. kw .. "([ \t]+)%S")
        local col
        if gap then col = #kw + #gap
        elseif last > first then col = indent_of(doc.lines[first + 1])
        else col = 8 end
        return last, line_end(doc, last), "\n" .. string.rep(" ", col) .. rest
      end
      -- a new section, before the first section that comes after it
      local after = false
      for _, k in ipairs(ORDER) do
        if after then
          local at = section_line(doc, k)
          if at then
            local blank = (k == "functions" or k == "code") and "\n" or ""
            return at, 1, pad(kw, 8) .. rest .. "\n" .. blank
          end
        end
        if k == kw then after = true end
      end
      local n = #doc.lines
      return n, #doc.lines[n] + 1, "\n" .. pad(kw, 8) .. rest .. "\n"
    end

    local ffirst, flast, fname = function_at(doc, cursor_line)
    if not ffirst then return nil, "the cursor is not in a function" end

    if kw == "regs" or kw == "stack" then
      local s, last, col = list_in(doc, kw, ffirst, flast - 1)
      if s then return last, line_end(doc, last), "\n" .. string.rep(" ", col) .. rest end
      local lead = 4
      for i = ffirst + 1, flast - 1 do
        if doc.lines[i]:match("%S") then lead = indent_of(doc.lines[i]); break end
      end
      local at = ffirst
      if kw == "stack" then
        local _, rlast = list_in(doc, "regs", ffirst, flast - 1)
        at = rlast or ffirst
      end
      return at, line_end(doc, at), "\n" .. string.rep(" ", lead) .. pad(kw, 6) .. rest
    end

    -- uses and changes: in the function's declaration under functions
    local fsec = section_line(doc, "functions")
    if not fsec then return nil, "there is no functions section to declare " .. fname .. " in" end
    local fend = section_last(doc, fsec)
    local dline
    for i = fsec, fend do
      local text = i == fsec and doc.lines[i]:gsub("^functions", "") or doc.lines[i]
      if text:match("^%s+" .. fname .. "%s*%(") then dline = i; break end
    end
    if not dline then return nil, fname .. " is not declared under functions" end
    local dlead = indent_of(doc.lines[dline])
    local blast, list_lead = dline, nil
    for i = dline + 1, fend do
      local text = doc.lines[i]
      if text:match("%S") and indent_of(text) > dlead then
        blast = i
        list_lead = list_lead or indent_of(text)
      else
        break
      end
    end
    -- the last line of this list, if there is one: add to its end
    local found
    for i = dline + 1, blast do
      if doc.lines[i]:match("^%s+" .. kw .. "%s") then found = i end
    end
    if found then
      local text = doc.lines[found]
      local code_end = #(text:gsub("\n$", ""):gsub("%s*#.*$", ""):gsub("%s+$", ""))
      return found, code_end + 1, ", " .. rest
    end
    local at = blast
    if kw == "uses" then
      for i = dline + 1, blast do
        if doc.lines[i]:match("^%s+changes%s") then at = i - 1; break end
      end
    end
    local lead = list_lead or (dlead + 4)
    return at, line_end(doc, at), "\n" .. string.rep(" ", lead) .. pad(kw, 8) .. rest
  end
  J.declare_placement = placement

  -- Put ENTRY in DOC (for the cursor on CURSOR_LINE); the cursor and the
  -- view stay where they are.  Returns the line it went to, or nil and why.
  function J.declare(doc, cursor_line, entry)
    local line, col, text = placement(doc, cursor_line, entry)
    if not line then return nil, col end
    local _, added = text:gsub("\n", "")
    local cl = doc:get_selection()
    doc:insert(line, col, text)
    -- lines added above the cursor: scroll by as much, so nothing on the
    -- screen moves; and the view must not take the cursor's new line number
    -- for a move of the cursor, which would scroll it again
    for _, view in ipairs(core.root_view.root_node:get_children()) do
      if view.doc == doc and view.scroll then
        if added > 0 and line < cl then
          local dy = added * view:get_line_height()
          view.scroll.y = view.scroll.y + dy
          view.scroll.to.y = view.scroll.to.y + dy
        end
        view.last_line1, view.last_col1, view.last_line2, view.last_col2 = doc:get_selection()
      end
    end
    return line + (text:sub(1, 1) == "\n" and 1 or 0)
  end

  -- The prompt's list: each kind of entry, with the name filled in.
  local function suggestions(name, free)
    local n = name or "NAME"
    local list = {
      { text = "const " .. n .. " = ", info = "a constant" },
      { text = "data " .. n .. " : ", info = "a variable with a starting value" },
      { text = "buffers " .. n .. " : ", info = "a buffer, filled with zeros" },
      { text = "text " .. n .. " = ", info = "a text" },
      { text = "use " .. n, info = "a library" },
    }
    for _, r in ipairs(free) do
      table.insert(list, { text = "regs " .. r .. " " .. n .. " : ", info = r .. " is free" })
    end
    if #free == 0 then table.insert(list, { text = "regs REGISTER " .. n .. " : ", info = "" }) end
    table.insert(list, { text = "stack " .. n .. " : ", info = "on this function's stack" })
    table.insert(list, { text = "uses " .. n, info = "this function reads it" })
    table.insert(list, { text = "changes " .. n, info = "this function changes it" })
    return list
  end

  local function declare_key(doc, view)
    local name, line = J.word_at_cursor(doc)
    local cursor_line = doc:get_selection()
    core.add_thread(function()
      local free = {}
      if name then
        local place, f, err = J.where(doc, line, name)
        if place and place ~= "-" then
          local file, n = place:match("^(.*):(%d+)$")
          core.log("jp10: %s is already declared, on line %s%s", name, n,
                   file ~= doc.abs_filename and (" of " .. file) or "")
          return
        end
        free = f
        if err then core.log("jp10: %s", err) end
      end
      local all = suggestions(name, free)
      core.command_view:enter(name and ("Declare " .. name .. " (Tab fills in the name)")
                              or "Declare", {
        typeahead = false,
        suggest = function(text)
          local word = text:match("^%s*(%S*)")
          local out = {}
          for _, s in ipairs(all) do
            if word == "" or s.text:sub(1, #word) == word:sub(1, #s.text) then
              table.insert(out, s)
            end
          end
          return out
        end,
        -- an entry that cannot go anywhere keeps the prompt open
        validate = function(text)
          local at, err = placement(doc, cursor_line, text)
          if not at then core.error("jp10: %s", err) end
          return at ~= nil
        end,
        submit = function(text)
          local at, err = J.declare(doc, cursor_line, text)
          if at then core.log("jp10: declared on line %d", at)
          else core.error("jp10: %s", err) end
          if view then core.set_active_view(view) end
        end,
      })
    end)
  end

  -- ---- the jump key -----------------------------------------------------------
  local back                    -- { doc, line, col, to_doc, to_line }

  local function top_sections(doc)
    for i, text in ipairs(doc.lines) do
      local w = top_word(text)
      if w and w ~= "program" and w ~= "use" and w ~= "library" then return i end
    end
    return 1
  end

  local function jump_key(doc)
    local line, col = doc:get_selection()
    if back and back.to_doc == doc and back.to_line == line then
      local b = back
      back = nil
      local view = core.root_view:open_doc(b.doc)
      b.doc:set_selection(b.line, b.col)
      view:scroll_to_line(b.line, true, true)
      core.set_active_view(view)
      return
    end
    local name, wline = J.word_at_cursor(doc)
    core.add_thread(function()
      local file, target
      if name then
        local place, _, err = J.where(doc, wline, name)
        if err then core.log("jp10: %s", err) end
        if place and place ~= "-" then
          local f, n = place:match("^(.*):(%d+)$")
          if f then
            if not f:match("^/") then f = dir_of(doc.abs_filename) .. "/" .. f end
            file, target = f, tonumber(n)
          end
        end
      end
      if not target then file, target = doc.abs_filename, top_sections(doc) end
      local view = J.open_at(file, target)
      if view then
        back = { doc = doc, line = line, col = col, to_doc = view.doc, to_line = target }
      end
    end)
  end

  command.add(J.in_j10, {
    ["jp10:declare"] = function(doc, view) declare_key(doc, view) end,
    ["jp10:jump"] = function(doc) jump_key(doc) end,
  })
  -- the jump back works from a library opened read-only too
  command.add(function()
    local v = core.active_view
    return back and v and v.doc == back.to_doc, v and v.doc
  end, {
    ["jp10:jump-back"] = function(doc) jump_key(doc) end,
  })
  J.bind("f2", "jp10:declare")
  J.bind("f12", "jp10:jump")
  J.bind("f12", "jp10:jump-back")
end
