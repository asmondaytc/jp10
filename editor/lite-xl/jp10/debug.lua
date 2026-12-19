-- =============================================================================
--  debug.lua - debugging through gdb                    (stage 6, second half)
-- =============================================================================
--    F8              jp10:breakpoint     a breakpoint on the cursor's line, or off
--    F9              jp10:debug          save, build, start under gdb; when
--                                        stopped: continue
--    F10             jp10:next           the next line (over calls)
--    Shift+F10       jp10:step-into      into a call, a library's too
--    Ctrl+Shift+F10  jp10:step-out       to the caller
--    Ctrl+Shift+F9   jp10:pause          stop a running program where it is
--    Shift+F5        jp10:stop           end the session (build.lua's key)
--    Ctrl+Alt+I      jp10:input          lines for the program (build.lua's key)
--
--  F10 and the others only work during a session; outside one, the keys do
--  their usual work (F10 toggles line wrapping).  The program starts with the
--  arguments of the last run (Ctrl+Shift+F5 sets them).  It stops at the first
--  breakpoint, or at start's first line when there is none.
--
--  At each stop the register panel shows, for the line where it stopped (the
--  state just before that line runs, from jp10 regs), each register's value,
--  and the function's stack numbers and data; what the last step changed
--  stands out.  A register with no value, or flags that are not set, show no
--  number.  The lights show the flags and the selected register or variable;
--  clicking a light flips that bit in the program.
--
--  The program's input and output go through two named pipes: its output to
--  the panel "jp10 output", its input from Ctrl+Alt+I's prompt (or from the
--  file, when the arguments end with "< FILE").
--
--  gdb runs with --interpreter=mi3; one thread reads its records, so the
--  editor never waits.  The MI parser is nasmkit's.
--
--      config.plugins.jp10.gdb = "/path/to/gdb"   default: gdb in PATH
-- =============================================================================
local core    = require "core"
local command = require "core.command"
local config  = require "core.config"
local style   = require "core.style"
local Doc     = require "core.doc"
local DocView = require "core.docview"

return function(J)
  if config.plugins.jp10.gdb == nil then config.plugins.jp10.gdb = false end

  local REGS = { "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
                 "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15" }
  local FLAG_BIT = { CF = 0, PF = 2, ZF = 6, SF = 7, OF = 11 }
  -- the xmm registers (stage 8): read with one printf at each stop
  local XMM = {}
  for i = 0, 15 do XMM[i + 1] = "xmm" .. i end

  -- ---- GDB/MI values (from nasmkit) -------------------------------------------
  local parse_value
  local function parse_cstring(s, i)
    local out, j = {}, i + 1
    while j <= #s do
      local c = s:sub(j, j)
      if c == '"' then return table.concat(out), j + 1 end
      if c == "\\" then
        local n = s:sub(j + 1, j + 1)
        local oct = s:match("^[0-7][0-7][0-7]", j + 1)
        if oct then table.insert(out, string.char(tonumber(oct, 8) % 256)); j = j + 4
        else
          table.insert(out, ({ n = "\n", t = "\t", r = "\r", e = "\27", a = "\a" })[n] or n)
          j = j + 2
        end
      else
        table.insert(out, c); j = j + 1
      end
    end
    return table.concat(out), j
  end
  local function parse_results(s, i, close)
    local t = {}
    while i <= #s and s:sub(i, i) ~= close do
      local name, j = s:match("^([%w_%-]+)=()", i)
      if not name then break end
      local v
      v, i = parse_value(s, j)
      t[name] = v
      if s:sub(i, i) == "," then i = i + 1 end
    end
    return t, i
  end
  function parse_value(s, i)
    local c = s:sub(i, i)
    if c == '"' then return parse_cstring(s, i) end
    if c == "{" then
      local t, j = parse_results(s, i + 1, "}")
      return t, j + 1
    end
    if c == "[" then
      local t, j = {}, i + 1
      while j <= #s and s:sub(j, j) ~= "]" do
        local v
        if s:match("^[%w_%-]+=", j) then
          local _; _, j = s:match("^([%w_%-]+)=()", j)
        end
        v, j = parse_value(s, j)
        table.insert(t, v)
        if s:sub(j, j) == "," then j = j + 1 end
      end
      return t, j + 1
    end
    return nil, i + 1
  end

  local function mi_quote(s) return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"' end

  local function dir_of(path) return path:match("^(.*)/[^/]*$") or "." end

  -- ---- numbers ------------------------------------------------------------------
  -- Values are Lua integers: 64 bits, two's complement.
  local function to_int(text)
    local n = text and tonumber(text)
    return n and math.tointeger(n)
  end
  local function type_bits(t)
    if not t or t == "-" then return 64, false, false end
    if t:find("*", 1, true) then return 64, false, true end
    local f = t:match("^f(%d+)$")
    if f then return tonumber(f), false, false, true end
    local s, n = t:match("([iu])(%d+)")
    return tonumber(n) or 64, s == "i", false
  end
  local function narrow(v, bits, signed)
    if bits < 64 then
      v = v & ((1 << bits) - 1)
      if signed and (v >> (bits - 1)) & 1 == 1 then v = v - (1 << bits) end
    end
    return v
  end
  local function unsigned_text(v)
    if v >= 0 then return tostring(v) end
    local q = (v >> 1) // 5
    return tostring(q) .. tostring(v - q * 10)
  end
  -- A decimal's bits as a Lua number.
  local function decimal_of(v, bits)
    if bits == 32 then return (string.unpack("<f", string.pack("<I4", v & 0xffffffff))) end
    return (string.unpack("<d", string.pack("<i8", v)))
  end
  -- A decimal as print writes it: the shortest digits that read back the
  -- same, plain from 1e-6 up to 1e21, otherwise with an exponent.
  local function decimal_text(v, bits)
    local x = decimal_of(v, bits)
    if x ~= x then return "nan" end
    if x == math.huge then return "inf" end
    if x == -math.huge then return "-inf" end
    if x == 0 then return ((v >> (bits - 1)) & 1 == 1) and "-0.0" or "0.0" end
    local same = function(t)
      local y = tonumber(t)
      if bits == 32 then y = decimal_of(string.unpack("<I4", string.pack("<f", y)), 32) end
      return y == x
    end
    local e
    for p = 1, 17 do
      e = string.format("%." .. (p - 1) .. "e", x)
      if same(e) then break end
    end
    local sign, d1, rest, ex = e:match("^(%-?)(%d)%.?(%d*)e([-+]%d+)$")
    local digits = (d1 .. rest):gsub("0+$", "")
    if digits == "" then digits = "0" end
    local e10 = tonumber(ex)
    if e10 < -6 or e10 >= 21 then
      local m = digits:sub(1, 1) .. (#digits > 1 and ("." .. digits:sub(2)) or "")
      return string.format("%s%se%s%02d", sign, m, e10 < 0 and "-" or "+", math.abs(e10))
    end
    if e10 < 0 then return sign .. "0." .. string.rep("0", -e10 - 1) .. digits end
    if #digits <= e10 + 1 then return sign .. digits .. string.rep("0", e10 + 1 - #digits) .. ".0" end
    return sign .. digits:sub(1, e10 + 1) .. "." .. digits:sub(e10 + 2)
  end
  J.decimal_text = decimal_text

  -- The parts of a decimal, in words: "sign +  exponent 1023 (2^0)  fraction 0x8000000000000"
  function J.decimal_parts(v, bits)
    local ebits, fbits = bits == 64 and 11 or 8, bits == 64 and 52 or 23
    local bias = (1 << (ebits - 1)) - 1
    local sign = (v >> (bits - 1)) & 1
    local e = (v >> fbits) & ((1 << ebits) - 1)
    local f = v & ((1 << fbits) - 1)
    local what
    if e == (1 << ebits) - 1 then what = f == 0 and "(infinity)" or "(not a number)"
    elseif e == 0 then what = f == 0 and "(zero)" or string.format("(below normal: 2^%d)", 1 - bias)
    else what = string.format("(2^%d)", e - bias) end
    return string.format("sign %s  exponent %d %s  fraction 0x%x", sign == 1 and "-" or "+", e, what, f)
  end

  -- "10  0xa" for a number, "0x404010" for a pointer, "1.5  0x3ff8000000000000"
  -- for a decimal
  function J.value_text(v, t)
    local bits, signed, ptr, dec = type_bits(t)
    local raw = bits < 64 and (v & ((1 << bits) - 1)) or v
    local hex = string.format("0x%x", raw)
    if ptr then return hex end
    if dec then return decimal_text(v, bits) .. "  " .. hex end
    local n = narrow(v, bits, signed)
    return (signed and tostring(n) or unsigned_text(n)) .. "  " .. hex
  end
  J.narrow = narrow
  J.type_bits = type_bits
  function J.bit_of(v, bit) return (v >> bit) & 1 end

  -- ---- the session ----------------------------------------------------------------
  local S
  function J.debug_session() return S end
  function J.debugging() return S ~= nil end

  local function handle_line(sess, line)
    local kind = line:sub(1, 1)
    if kind == "~" or kind == "&" or kind == "@" then
      table.insert(sess.console, (parse_cstring(line, 2)))
      return
    end
    local token, cls, rest = line:match("^(%d*)%^([%w%-]+),?(.*)$")
    if cls then
      local rec = { class = cls, data = parse_results(rest, 1, "\0"),
                    console = table.concat(sess.console) }
      sess.console = {}
      if token ~= "" then sess.results[tonumber(token)] = rec end
      if cls == "running" then sess.running = true end
      return
    end
    local async, arest = line:match("^[%*=]([%w%-]+),?(.*)$")
    if not async then return end
    local data = parse_results(arest or "", 1, "\0")
    if kind == "*" then
      if async == "running" then
        sess.running = true
      elseif async == "stopped" then
        sess.running = false
        sess.stop = data
        sess.stop_count = sess.stop_count + 1
        local r = data.reason
        if r == "exited-normally" then sess.exit = { code = 0 }
        elseif r == "exited" then sess.exit = { code = tonumber(data["exit-code"] or "0", 8) }
        elseif r == "exited-signalled" then sess.exit = { signal = data["signal-name"] } end
      end
    elseif async == "thread-group-started" then
      sess.pid = tonumber(data.pid)
    elseif async == "thread-group-exited" and not sess.exit then
      sess.exit = { code = tonumber(data["exit-code"] or "0", 8) }
    end
  end

  local function reader(sess)
    local buf = ""
    while true do
      local chunk = sess.proc:read_stdout(65536)
      if chunk and #chunk > 0 then
        buf = buf .. chunk
        while true do
          local nl = buf:find("\n", 1, true)
          if not nl then break end
          local line = buf:sub(1, nl - 1):gsub("\r$", "")
          buf = buf:sub(nl + 1)
          handle_line(sess, line)
        end
      elseif not sess.proc:running() then
        sess.dead = true
        break
      else
        coroutine.yield(0.01)
      end
    end
  end

  -- An MI command, and its result (yields while waiting); nil if gdb went away.
  local function cmd(sess, text, timeout)
    if sess.dead then return nil end
    sess.token = sess.token + 1
    local token = sess.token
    sess.proc:write(token .. text .. "\n")
    local t0 = system.get_time()
    while not sess.results[token] do
      if sess.dead then return nil end
      if system.get_time() - t0 > (timeout or 30) then return nil end
      coroutine.yield(0.005)
    end
    local r = sess.results[token]
    sess.results[token] = nil
    return r
  end
  local function console(sess, text)
    return cmd(sess, "-interpreter-exec console " .. mi_quote(text))
  end

  -- ---- breakpoints ---------------------------------------------------------------
  -- breakpoints[file] = { [line] = true }; they move with their lines.
  local breakpoints = {}
  J.breakpoints = breakpoints
  local bp_number = {}           -- ["file:line"] = gdb's number, in a session

  local function bp_key(file, line) return file .. ":" .. line end

  local function insert_bp(sess, file, line)
    local r = cmd(sess, "-break-insert " .. mi_quote(file .. ":" .. line))
    if r and r.class == "done" and r.data.bkpt then
      bp_number[bp_key(file, line)] = r.data.bkpt.number
      return true
    end
  end

  local function toggle_breakpoint(doc)
    local file = doc.abs_filename
    local line = doc:get_selection()
    breakpoints[file] = breakpoints[file] or {}
    local on = not breakpoints[file][line]
    breakpoints[file][line] = on or nil
    if S and not S.dead then
      local sess = S
      core.add_thread(function()
        if on then
          insert_bp(sess, file, line)
        else
          local n = bp_number[bp_key(file, line)]
          if n then cmd(sess, "-break-delete " .. n) end
          bp_number[bp_key(file, line)] = nil
        end
      end)
    end
  end

  -- breakpoints follow their lines (lines added or removed above them)
  local raw_insert = Doc.raw_insert
  function Doc:raw_insert(line, col, text, ...)
    local set = self.abs_filename and breakpoints[self.abs_filename]
    if set and not self.jp10_readonly then
      local _, n = text:gsub("\n", "")
      if n > 0 then
        local lead = #((self.lines[line] or ""):match("^[ \t]*"))
        local moved = {}
        for l in pairs(set) do
          if l > line or (l == line and col <= lead + 1) then moved[l + n] = true else moved[l] = true end
        end
        breakpoints[self.abs_filename] = moved
      end
    end
    return raw_insert(self, line, col, text, ...)
  end
  local raw_remove = Doc.raw_remove
  function Doc:raw_remove(line1, col1, line2, col2, ...)
    local set = self.abs_filename and breakpoints[self.abs_filename]
    if set and line2 > line1 and not self.jp10_readonly then
      local head_kept = (self.lines[line1] or ""):sub(1, col1 - 1):match("%S") ~= nil
      local tail_kept = (self.lines[line2] or ""):sub(col2):match("%S") ~= nil
      local moved = {}
      for l in pairs(set) do
        if l > line2 then moved[l - (line2 - line1)] = true
        elseif l == line2 then if tail_kept then moved[line1] = true end
        elseif l == line1 then if head_kept then moved[l] = true end
        elseif l < line1 then moved[l] = true end
      end
      breakpoints[self.abs_filename] = moved
    end
    return raw_remove(self, line1, col1, line2, col2, ...)
  end

  -- a round mark in the gutter; the line where the program stopped, a bar
  local draw_line_gutter = DocView.draw_line_gutter
  function DocView:draw_line_gutter(line, x, y, width)
    local lh = draw_line_gutter(self, line, x, y, width)
    local set = self.doc.abs_filename and breakpoints[self.doc.abs_filename]
    if set and set[line] then
      -- beside the line number, in the gutter's padding on its left: past
      -- the mistake mark's bar (3 pixels at x), short of the digits
      local pad = style.padding.x
      local r = math.max(2, math.min(math.floor(self:get_line_height() / 4),
                                     math.floor((pad - 6 * SCALE) / 2)))
      local cx = x + math.floor(pad / 2 + 1.5 * SCALE)
      local cy = y + math.floor(self:get_line_height() / 2)
      for dy = -r, r do
        local w = math.floor(math.sqrt(r * r - dy * dy) + 0.5)
        renderer.draw_rect(cx - w, cy + dy, 2 * w + 1, 1, style.error)
      end
    end
    return lh
  end
  local draw_line_body = DocView.draw_line_body
  function DocView:draw_line_body(line, x, y)
    if S and S.where and not S.running and self.doc.abs_filename == S.where.file
       and line == S.where.line then
      local c = style.accent
      renderer.draw_rect(self.position.x, y, self.size.x, self:get_line_height(),
                         { c[1], c[2], c[3], 70 })
    end
    return draw_line_body(self, line, x, y)
  end

  -- ---- what the program holds at a stop ------------------------------------------
  local function read_bytes(sess, addr, size)
    local r = cmd(sess, string.format("-data-read-memory-bytes 0x%x %d", addr, size))
    local m = r and r.class == "done" and r.data.memory and r.data.memory[1]
    if not m or not m.contents then return nil end
    local v = 0
    for i = size, 1, -1 do
      v = (v << 8) | tonumber(m.contents:sub(2 * i - 1, 2 * i), 16)
    end
    return v
  end

  local function symbol_address(sess, sym)
    sess.addresses = sess.addresses or {}
    if sess.addresses[sym] == nil then
      local r = cmd(sess, "-data-evaluate-expression " .. mi_quote("&" .. sym))
      local a = r and r.class == "done" and r.data.value and r.data.value:match("0x%x+")
      sess.addresses[sym] = a and to_int(a) or false
    end
    return sess.addresses[sym] or nil
  end

  -- What jp10 regs says about FILE: the program's from the editor, a
  -- library's asked once (its source is read-only, so it never changes).
  local lib_info = {}
  function J.file_info(file)
    if S and file == S.file then return S.doc.jp10_info end
    return lib_info[file]
  end
  local function fetch_lib_info(file)
    if lib_info[file] ~= nil then return lib_info[file] end
    local jp10 = J.find_tool("jp10", "jp10")
    if not jp10 then return nil end
    local out, _, rc = J.capture({ jp10, "regs", file }, nil, dir_of(file))
    lib_info[file] = rc == 0 and { blocks = J.parse_blocks(out), places = J.parse_places(out),
                                   asm = {}, old = false, library = true } or false
    return lib_info[file]
  end

  -- Read everything at a stop: where, the registers, the flags, and the
  -- function's stack numbers and data.  The values of the last stop are
  -- kept, so what changed can stand out.
  local function read_state(sess)
    local f = cmd(sess, "-stack-info-frame")
    local fr = f and f.data and f.data.frame or {}
    -- (a library's own functions are LIB.name in the program)
    local snap = { regs = {}, vars = {}, func = fr.func and fr.func:gsub("^[%w_]+%.", ""),
                   file = fr.fullname, line = tonumber(fr.line) }
    local r = cmd(sess, "-data-list-register-values x " .. sess.reg_numbers)
    for _, rv in ipairs(r and r.data["register-values"] or {}) do
      local name = sess.reg_by_number[tonumber(rv.number)]
      if name == "eflags" then snap.eflags = to_int(rv.value)
      elseif name then snap.regs[name] = to_int(rv.value) end
    end
    -- the xmm registers: the low 64 bits of each, in one printf
    local args = {}
    for _, x in ipairs(XMM) do table.insert(args, "$" .. x .. ".v2_int64[0]") end
    local xr = console(sess, "printf \"" .. string.rep("%lx ", #XMM) .. "\\n\", "
                             .. table.concat(args, ", "))
    local k = 1
    for hex in (xr and xr.console or ""):gmatch("%x+") do
      if XMM[k] then snap.regs[XMM[k]] = math.tointeger(tonumber("0x" .. hex)) end
      k = k + 1
    end
    local c = console(sess, "info frame")
    local cfa = c and c.console:match("Previous frame's sp is (0x%x+)")
    snap.cfa = cfa and to_int(cfa)
    -- the function's numbers, from jp10 regs (on the library, in a library)
    local info = snap.file and (snap.file == sess.file and sess.doc.jp10_info
                                or fetch_lib_info(snap.file))
    local places = info and info.places and info.places[snap.func]
    if places then
      for _, v in ipairs(places.stack) do
        local bits = type_bits(v.type)
        local val = snap.cfa and read_bytes(sess, snap.cfa + v.offset, bits // 8)
        snap.vars[v.name] = { value = val, type = v.type, addr = snap.cfa and snap.cfa + v.offset,
                              kind = "stack" }
      end
      for _, v in ipairs(places.data) do
        -- (quoted: a library's symbols have a dot in them)
        local addr = symbol_address(sess, "'" .. v.symbol .. "'")
        local bits = type_bits(v.type)
        snap.vars[v.name] = { value = addr and read_bytes(sess, addr, bits // 8), type = v.type,
                              addr = addr, kind = "data" }
      end
    end
    -- what changed since the last stop
    local prev = sess.snap
    snap.changed = {}
    if prev then
      for k, v in pairs(snap.regs) do if prev.regs[k] ~= v then snap.changed["reg:" .. k] = true end end
      for k, v in pairs(snap.vars) do
        if prev.vars[k] and prev.vars[k].value ~= v.value then snap.changed["var:" .. k] = true end
      end
      if prev.eflags ~= snap.eflags then snap.changed.flags = true end
    end
    sess.snap = snap
    sess.where = { file = snap.file, line = snap.line, func = snap.func }
    core.redraw = true
    return snap
  end

  -- Show where it stopped: the file (a library read-only), the line.
  local function show_stop(sess)
    local w = sess.where
    if not (w and w.file and w.line) then return end
    local view = J.open_at(w.file, w.line)
    if view then J.stop_cursor = { doc = view.doc, line = w.line } end
  end

  -- ---- ending ------------------------------------------------------------------------
  local function cleanup(sess)
    if sess.ended then return end
    sess.ended = true
    if sess.pid then os.execute("kill -9 " .. sess.pid .. " 2>/dev/null") end
    -- (not ipairs: a full-screen session has no reader, and ipairs stops at it)
    for _, key in ipairs { "proc", "reader", "term" } do
      local p = sess[key]
      if p and p:running() then pcall(p.kill, p) end
    end
    if sess.tty_file then os.remove(sess.tty_file) end
    if sess.input then sess.input:close(); sess.input = nil end
    for _, path in ipairs(sess.fifos or {}) do os.remove(path) end
    if S == sess then S = nil end
    core.redraw = true
  end
  J.debug_cleanup = function() if S then cleanup(S) end end

  local function finish(sess, note)
    if sess.ended then return end
    -- let the program's last output reach the panel first
    local t0 = system.get_time()
    while sess.reader and sess.reader:running() and system.get_time() - t0 < 1 do
      coroutine.yield(0.02)
    end
    coroutine.yield(0.05)
    local view = J.panel_view(J.OUTPUT)
    local tail = view and view.doc.lines[#view.doc.lines] or ""
    J.append_panel(J.OUTPUT, (tail ~= "" and "\n" or "") .. note .. "\n")
    if view then view.title = "output - " .. sess.name .. " - " .. note end
    cleanup(sess)
  end

  local function exit_note(e)
    if e.signal then return "ended by " .. e.signal end
    return "exited with " .. (e.code or 0)
  end

  -- After gdb stops: the program ended, or read what it holds.
  local function after_stop(sess)
    if sess.exit then finish(sess, exit_note(sess.exit)); return end
    if sess.dead then finish(sess, "gdb ended"); return end
    read_state(sess)
    show_stop(sess)
    local s = sess.stop or {}
    if s.reason == "signal-received" then
      core.log("jp10: %s stopped: %s", sess.name, s["signal-meaning"] or s["signal-name"] or "a signal")
    end
  end

  -- Run an execution command and wait for the stop that follows it.
  local function exec(sess, text)
    if sess.running or sess.busy then return end
    sess.busy = true
    local n = sess.stop_count
    local r = cmd(sess, text)
    if r and r.class == "error" then
      sess.busy = false
      core.error("jp10: %s", r.data.msg or "gdb refused it")
      return
    end
    while sess.stop_count == n and not sess.exit and not sess.dead and not sess.ended do
      coroutine.yield(0.01)
    end
    -- busy until the stop has been read in, so nothing acts on the old one
    if not sess.ended then after_stop(sess) end
    sess.busy = false
  end

  -- ---- starting -----------------------------------------------------------------------
  local function name_of(path) return path:match("([^/]*)$") end

  -- A full-screen program (stage 7): a terminal window that only shows the
  -- program's input and output.  Returns the window's process and its
  -- terminal's name, such as /dev/pts/3, or nil.
  -- notty (editor/lite-xl/jp10/notty.j10), built once into Lite XL's user
  -- folder: the window's shell runs it to give up the terminal, so that
  -- gdb can make it the debugged program's controlling terminal.  Without
  -- it, gdb says it failed to, in the window.  nil if it cannot be built.
  local notty_built
  local function notty()
    if notty_built ~= nil then return notty_built or nil end
    notty_built = false
    local jp10 = J.find_tool("jp10", "jp10")
    local f0 = io.open(J.base .. "/jp10/notty.j10", "rb")
    local src = f0 and f0:read("a")
    if f0 then f0:close() end
    if not (jp10 and src) then return nil end
    local dir = USERDIR .. PATHSEP .. "jp10"
    system.mkdir(dir)
    local f = io.open(dir .. "/notty.j10", "wb")
    if not f then return nil end
    f:write(src)
    f:close()
    local _, _, rc = J.capture({ jp10, "build", dir .. "/notty.j10" }, nil, dir)
    if rc == 0 then notty_built = dir .. "/notty" end
    return notty_built or nil
  end

  local function program_terminal(sess)
    sess.tty_file = os.tmpname()
    local helper = notty()
    local script = "tty > " .. J.quoted(sess.tty_file) .. "\n"
      .. "printf '%s runs here while Lite XL debugs it.\\n' " .. J.quoted(sess.name) .. "\n"
      .. (helper and ("trap '' HUP\nexec " .. J.quoted(helper) .. "\n")
                 or "exec sleep 2147483647\n")
    local proc = J.start_terminal(script, sess.name .. " (debugging)")
    if not proc then return nil end
    local t0 = system.get_time()
    while system.get_time() - t0 < 15 do
      local f = io.open(sess.tty_file, "r")
      local tty = f and f:read("*l")
      if f then f:close() end
      if tty and tty:match("^/dev/") then return proc, tty end
      if not proc:running() then break end
      coroutine.yield(0.05)
    end
    core.error("jp10: the terminal window did not start")
    if proc:running() then proc:kill() end
    return nil
  end

  -- What every session tells gdb first: its settings, the registers, and
  -- the breakpoints (or start's first line).
  local function setup(sess)
    cmd(sess, "-gdb-set mi-async on")
    cmd(sess, "-gdb-set pagination off")
    cmd(sess, "-gdb-set confirm off")
    -- the program gets the editor's environment, as it would from a shell
    -- (gdb adds the terminal's size otherwise)
    console(sess, "unset environment LINES")
    console(sess, "unset environment COLUMNS")
    local r = cmd(sess, "-data-list-register-names")
    local names = r and r.data["register-names"] or {}
    local want = { eflags = true }
    for _, n in ipairs(REGS) do want[n] = true end
    sess.reg_by_number, sess.reg_numbers = {}, ""
    local nums = {}
    for i, n in ipairs(names) do
      if want[n] then sess.reg_by_number[i - 1] = n; table.insert(nums, tostring(i - 1)) end
    end
    sess.reg_numbers = table.concat(nums, " ")
    bp_number = {}
    local any = false
    for f, set in pairs(breakpoints) do
      for line in pairs(set) do
        if insert_bp(sess, f, line) then any = true end
      end
    end
    if not any then cmd(sess, "-break-insert -t start") end
  end

  local function begin(doc, binary, gdb, full_screen)
    local file = doc.abs_filename
    local args = J.args_of[file] or ""
    local reads_file = args:match("<%s*%S+%s*$") ~= nil
    if full_screen then
      if reads_file then
        core.error("jp10: %s uses term, so it reads keys from its terminal, not from a file: "
                   .. "remove the < FILE from its arguments", name_of(binary))
        return
      end
      local sess = { token = 0, results = {}, console = {}, stop_count = 0, doc = doc,
                     file = file, binary = binary, name = name_of(binary) }
      local term, tty = program_terminal(sess)
      if not term then cleanup(sess); return end
      sess.term = term
      sess.proc = J.start({ gdb, "--interpreter=mi3", "--quiet", "--nx", binary },
                          { cwd = dir_of(binary), stdin = process.REDIRECT_PIPE,
                            stdout = process.REDIRECT_PIPE, stderr = process.REDIRECT_STDOUT })
      if not sess.proc then
        core.error("jp10: cannot start gdb")
        cleanup(sess)
        return
      end
      S = sess
      core.add_thread(function() reader(sess) end)
      local view = J.panel_view(J.OUTPUT)
      J.append_panel(J.OUTPUT, "$ gdb ./" .. sess.name .. (args ~= "" and (" " .. args) or "")
                     .. "   (its input and output in a terminal window: it uses term)\n")
      if view then view.title = "output - " .. sess.name .. " - debugging - Shift+F5 stops" end
      J.set_job({ proc = term, kind = "debug", name = sess.name, in_terminal = true,
                  reads_file = true })
      core.add_thread(function()
        setup(sess)
        cmd(sess, "-inferior-tty-set " .. tty)
        cmd(sess, "-exec-arguments " .. args)
        exec(sess, "-exec-run")
      end)
      return
    end
    local base = os.tmpname()
    os.remove(base)
    local fifo_in, fifo_out = base .. ".in", base .. ".out"
    local _, err, rc = J.capture({ "mkfifo", fifo_in, fifo_out })
    if rc ~= 0 then core.error("jp10: cannot make the program's pipes: %s", err); return end

    local sess = { token = 0, results = {}, console = {}, stop_count = 0, doc = doc, file = file,
                   binary = binary, name = name_of(binary), fifos = { fifo_in, fifo_out } }
    -- A process started here keeps the open ends of every pipe the editor
    -- had when it started: so gdb comes first, then the program's output
    -- reader, and the input last, opened by the editor itself.
    sess.proc = J.start({ gdb, "--interpreter=mi3", "--quiet", "--nx", binary },
                        { cwd = dir_of(binary), stdin = process.REDIRECT_PIPE,
                          stdout = process.REDIRECT_PIPE, stderr = process.REDIRECT_STDOUT })
    sess.reader = J.start({ "sh", "-c", 'exec cat "$0"', fifo_out },
                          { stdout = process.REDIRECT_PIPE, stderr = process.REDIRECT_STDOUT })
    if not reads_file then
      -- read and write: on Linux this does not wait for the program to open
      -- its end; closing it is the end of the input
      local f = io.open(fifo_in, "r+")
      if f then
        f:setvbuf("no")
        sess.input = f
        sess.feeder = {
          write = function(_, text) if sess.input then sess.input:write(text) end; return #text end,
          close_stream = function()
            if sess.input then sess.input:close(); sess.input = nil end
          end,
          running = function() return sess.input ~= nil and not sess.ended end,
        }
      end
    end
    if not (sess.proc and sess.reader) then
      core.error("jp10: cannot start gdb")
      cleanup(sess)
      return
    end
    S = sess
    core.add_thread(function() reader(sess) end)

    local view = J.panel_view(J.OUTPUT)
    J.append_panel(J.OUTPUT, "$ gdb ./" .. sess.name .. (args ~= "" and (" " .. args) or "") .. "\n")
    if view then view.title = "output - " .. sess.name .. " - debugging - Shift+F5 stops" end
    local job = { proc = sess.feeder or sess.reader, kind = "debug", name = sess.name,
                  reads_file = reads_file, note = function() return nil end }
    J.set_job(job)
    core.add_thread(function() J.read_output(sess.reader, view, sess.name, job) end)

    core.add_thread(function()
      setup(sess)
      cmd(sess, "-exec-arguments " .. args .. (reads_file and "" or (" < " .. fifo_in))
                .. " > " .. fifo_out .. " 2>&1")
      exec(sess, "-exec-run")
    end)
  end

  local function start_or_continue(doc)
    if S then
      if S.running or S.busy then return end
      local sess = S
      core.add_thread(function() exec(sess, "-exec-continue") end)
      return
    end
    local gdb = J.find_tool("gdb", "gdb")
    if not gdb then return end
    if J.job() and J.job().proc:running() then
      core.error("jp10: %s is still running: Shift+F5 stops it", J.job().name)
      return
    end
    J.build(doc, false, function(ok, binary)
      if ok then begin(doc, binary, gdb, J.uses_term(doc.abs_filename)) end
    end)
  end

  local function step(what)
    if not S or S.running or S.busy then return end
    local sess = S
    core.add_thread(function() exec(sess, what) end)
  end

  local function pause()
    if not (S and S.running) then return end
    local sess = S
    core.add_thread(function() cmd(sess, "-exec-interrupt") end)
  end

  -- Shift+F5 during a session ends it.
  function J.debug_stop()
    if not S then return false end
    local sess = S
    core.add_thread(function()
      if not sess.dead then
        sess.proc:write("-gdb-exit\n")
        local t0 = system.get_time()
        while sess.proc:running() and system.get_time() - t0 < 1 do coroutine.yield(0.02) end
      end
      finish(sess, "stopped")
    end)
    return true
  end

  -- When the editor closes: nothing left running (proc.lua stops the rest).
  local on_quit = core.on_quit_project
  core.on_quit_project = function(...)
    if S then cleanup(S) end
    return on_quit(...)
  end

  -- ---- the lights, and flipping a bit -------------------------------------------------
  -- The jumps the flags take, among those the flags are good for.
  local function taken(eflags, allowed)
    local Z, Sg, C, O = (eflags >> 6) & 1 == 1, (eflags >> 7) & 1 == 1, eflags & 1 == 1,
                        (eflags >> 11) & 1 == 1
    local cond = {
      je = Z, jz = Z, jne = not Z, jnz = not Z,
      jl = Sg ~= O, jle = Z or Sg ~= O, jg = not Z and Sg == O, jge = Sg == O,
      jb = C, jbe = C or Z, ja = not C and not Z, jae = not C,
      jo = O, jno = not O,
      jp = (eflags >> 2) & 1 == 1, jnp = (eflags >> 2) & 1 == 0,
    }
    local out = {}
    for j in (allowed or ""):gmatch("%S+") do if cond[j] then table.insert(out, j) end end
    return table.concat(out, " ")
  end
  J.jumps_taken = taken

  -- The state jp10 regs gives for the line where the program stopped.
  function J.stop_block()
    if not (S and S.snap and S.snap.file and not S.running) then return nil end
    local info = J.file_info(S.snap.file)
    local text = info and info.blocks[S.snap.line]
    return text and J.parse_regs_block(text)
  end

  -- What the lights show (regpanel.lua draws them).
  function J.lights()
    if not (S and S.snap and not S.running) then return nil end
    local snap, b = S.snap, J.stop_block()
    local l = { bits = 64 }
    local fl = b and b.flags
    if fl and fl.state == "set" then
      l.flags = {}
      for f, bit in pairs(FLAG_BIT) do l.flags[f] = (snap.eflags >> bit) & 1 end
      local t = taken(snap.eflags, fl.jumps)
      l.taken = t ~= "" and t or "none"
    else
      l.taken = (fl and fl.state == "destroyed") and ("flags destroyed by line " .. fl.line)
                or "flags not set"
    end
    -- the selected register or variable
    local item = J.selected_item and J.selected_item()
    if item then
      local bits, _, _, dec = type_bits(item.type)
      l.bits = bits
      l.decimal = dec and bits or nil   -- the lights split into sign, exponent and fraction
      if item.value then
        l.value = item.value
        l.label = item.label .. " = " .. J.value_text(item.value, item.type)
      else
        l.label = item.label .. ": no value"
      end
    else
      l.label = "click a register or a variable to see its bits"
    end
    return l
  end

  -- Flip a flag or a bit of the selected item in the stopped program.
  function J.flip(hit)
    if not (S and S.snap and not S.running and not S.busy) then
      core.log("jp10: the program is not stopped")
      return
    end
    local sess = S
    local l = J.lights()
    core.add_thread(function()
      if hit.flag then
        if not (l and l.flags) then
          core.log("jp10: the flags have no meaning here, so there is nothing to flip")
          return
        end
        console(sess, string.format("set var $eflags = $eflags ^ 0x%x", 1 << FLAG_BIT[hit.flag]))
      else
        local item = J.selected_item and J.selected_item()
        if not (item and item.value) then
          core.log("jp10: select a register or variable with a value first")
          return
        end
        if hit.bit >= type_bits(item.type) then return end
        local new = item.value ~ (1 << hit.bit)
        if item.reg and item.reg:match("^xmm") then
          console(sess, string.format("set var $%s.v2_int64[0] = 0x%x", item.reg, new))
        elseif item.reg then
          console(sess, string.format("set var $%s = 0x%x", item.reg, new))
        elseif item.addr then
          local bytes = type_bits(item.type) // 8
          local hex = {}
          for i = 0, bytes - 1 do table.insert(hex, string.format("%02x", (new >> (8 * i)) & 0xff)) end
          cmd(sess, string.format("-data-write-memory-bytes 0x%x %s", item.addr, table.concat(hex)))
        end
      end
      local prev = sess.snap
      read_state(sess)
      sess.snap.changed = prev.changed      -- a flip is not a step
      sess.flips = (sess.flips or 0) + 1
    end)
  end

  -- ---- commands and keys ------------------------------------------------------------------
  -- During a session the stepping keys work in the code, in a library's
  -- source and in JP10's panels.
  local function in_session()
    if not S then return false end
    local v = core.active_view
    if J.active_j10() or (v and v.jp10_panel) then return true end
    return v and v.doc and S.where and v.doc.abs_filename == S.where.file or false
  end

  command.add(J.in_j10, {
    ["jp10:breakpoint"] = function(doc) toggle_breakpoint(doc) end,
    ["jp10:debug"] = function(doc) start_or_continue(doc) end,
  })
  command.add(function() return in_session() and not J.active_j10() end, {
    ["jp10:debug-continue"] = function() start_or_continue(S.doc) end,
  })
  command.add(in_session, {
    ["jp10:next"] = function() step("-exec-next") end,
    ["jp10:step-into"] = function() step("-exec-step") end,
    ["jp10:step-out"] = function() step("-exec-finish") end,
  })
  -- Ctrl+Shift+F9 is JP10's in a .j10 file even outside a session, so no
  -- other kit's debugger starts on a .j10 file
  command.add(function() return in_session() or J.active_j10() ~= nil end, {
    ["jp10:pause"] = function()
      if S and S.running then pause()
      elseif S then core.log("jp10: the program is already stopped")
      else core.log("jp10: nothing is being debugged") end
    end,
  })
  -- Shift+F5 and Ctrl+Alt+I from a library's source too
  command.add(function() return in_session() and not J.active_j10() end, {
    ["jp10:debug-stop"] = function() J.debug_stop() end,
    ["jp10:debug-input"] = function() command.perform("jp10:input") end,
  })

  J.bind("f8", "jp10:breakpoint")
  J.bind("f9", "jp10:debug")
  J.bind("f9", "jp10:debug-continue")
  J.bind("f10", "jp10:next")
  J.bind("shift+f10", "jp10:step-into")
  J.bind("ctrl+shift+f10", "jp10:step-out")
  J.bind("ctrl+shift+f9", "jp10:pause")
  J.bind("shift+f5", "jp10:debug-stop")
end
