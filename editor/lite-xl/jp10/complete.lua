-- =============================================================================
--  complete.lua - where an instruction can stand, Lite XL's completion offers
--  the instructions and the jumps, each with what it does
-- =============================================================================
--  Its autocomplete plugin shows words once three letters are typed.  The ones
--  here are those of words.lua, and only as the first word of a line of a
--  function, after a {, and after a } for the jump at a loop's bottom.  Not in
--  a comment, a text or an asm block.
-- =============================================================================
local core = require "core"

return function(J)
  -- LINE without its comment, and with a dot for each letter of a text or a
  -- character; and whether a text or a comment is open at its end.
  local function bare(line)
    local out, i, open = {}, 1, false
    while i <= #line do
      local c = line:sub(i, i)
      if c == "#" then return table.concat(out), true end
      if c == '"' or c == "'" then
        out[#out + 1], open = ".", true
        i = i + 1
        while i <= #line do
          local d = line:sub(i, i)
          out[#out + 1] = "."
          i = i + 1
          if d == "\\" then
            out[#out + 1] = "."
            i = i + 1
          elseif d == c then
            open = false
            break
          end
        end
      else
        out[#out + 1] = c
        i = i + 1
      end
    end
    return table.concat(out), open
  end

  -- Which lines of DOC are inside a function (kept per change).
  local function function_lines(doc)
    local id = doc:get_change_id()
    if doc.jp10_function_id == id then return doc.jp10_function end
    local set, depth, asm = {}, 0, J.asm_lines(doc)
    for i, text in ipairs(doc.lines) do
      local code = asm[i] and "" or (bare(text))
      if depth > 0 then set[i] = true end
      if depth > 0 or code:match("^%s*function%s+[%a_][%w_]*%s*{") then
        for c in code:gmatch("[{}]") do depth = math.max(0, depth + (c == "{" and 1 or -1)) end
      end
    end
    doc.jp10_function, doc.jp10_function_id = set, id
    return set
  end

  local all, jumps = {}, {}

  -- What can stand at the cursor: every word, only the jumps, or none.
  local function here()
    local doc = J.active_j10()
    if not doc then return {} end
    local line, col = doc:get_selection()
    if J.asm_lines(doc)[line] or not function_lines(doc)[line] then return {} end
    local before, open = bare((doc.lines[line] or ""):sub(1, col - 1))
    if open then return {} end
    before = before:gsub("[%a_][%w_]*$", "")
    if before:match("^%s*$") or before:match("{%s*$") then return all end
    if before:match("}%s*$") then return jumps end
    return {}
  end

  -- Once all plugins are loaded: it may be switched off.
  core.add_thread(function()
    local autocomplete = package.loaded["plugins.autocomplete"]
    if type(autocomplete) ~= "table" or not autocomplete.map then return end
    autocomplete.add { name = "JP10 instructions", files = "%.j10$", items = J.words.about }
    local list = autocomplete.map["JP10 instructions"]
    for key, item in pairs(list.items) do all[key] = item end
    local jump = {}
    for _, w in ipairs(J.words.jumps) do jump[w] = true end
    for key, item in pairs(all) do if jump[item.text] then jumps[key] = item end end
    -- It goes through them with pairs() each time, as in ask.lua.
    list.items = setmetatable({}, { __pairs = function() return next, here(), nil end })
    J.instructions = list
  end)
end
