-- =============================================================================
--  ask.lua - after the word ask, Lite XL's completion offers the system calls
-- =============================================================================
--  Its autocomplete plugin shows words once three letters are typed.  The ones
--  here are the names in lib/syscalls.j10, and only behind "ask ".
-- =============================================================================
local core = require "core"

return function(J)
  local function system_calls()
    local names = {}
    local f = io.open(J.root .. PATHSEP .. "lib" .. PATHSEP .. "syscalls.j10")
    if not f then return names end
    for line in f:lines() do
      local number, name = line:match("^syscall%s+(%d+)%s+([%w_]+)%(")
      if name then names[name] = "system call " .. number end
    end
    f:close()
    return names
  end

  -- Is a name after ask typed at the cursor?
  local function after_ask()
    local doc = J.active_j10()
    if not doc then return false end
    local line, col = doc:get_selection()
    local before = (doc.lines[line] or ""):sub(1, col - 1)
    return before:match("%f[%w_]ask%s+[%w_]*$") ~= nil and not before:match("#")
  end

  -- Once all plugins are loaded: it may be switched off.
  core.add_thread(function()
    local autocomplete = package.loaded["plugins.autocomplete"]
    if type(autocomplete) ~= "table" or not autocomplete.map then return end
    autocomplete.add { name = "JP10 system calls", files = "%.j10$", items = system_calls() }
    local list = autocomplete.map["JP10 system calls"]
    local all = list.items
    -- It goes through them with pairs() each time: elsewhere there are none.
    list.items = setmetatable({}, { __pairs = function()
      return next, after_ask() and all or {}, nil
    end })
    J.system_calls = list
  end)
end
