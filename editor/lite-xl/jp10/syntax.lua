-- =============================================================================
--  syntax.lua - colours for .j10 files
-- =============================================================================
--  Keywords, instructions, jumps, types, registers, numbers, strings and
--  comments each take the theme's colour for their kind.  The raw lines of an
--  asm block are coloured as AT&T GAS, on a slightly tinted background.
--
--  The word lists are the translator's own: words.lua, which sh self/words.sh
--  writes from jp10 instructions.  A test in tests/editor holds them against
--  src/parse.c.
-- =============================================================================
local syntax  = require "core.syntax"
local style   = require "core.style"
local DocView = require "core.docview"

return function(J)
  local words = dofile(J.base .. PATHSEP .. "jp10" .. PATHSEP .. "words.lua")
  if words.format ~= 1 then
    error("words.lua has the format " .. tostring(words.format) .. ", and this plugin knows 1")
  end
  J.words = words
  J.syntax_words = { keywords = words.keywords, instructions = words.instructions,
                     jumps = words.jumps, types = words.types, registers = words.registers }

  local symbols = {}
  for _, w in ipairs(words.keywords) do symbols[w] = "keyword" end
  -- (the language's only where they stand: names elsewhere)
  for _, w in ipairs(words.statements) do symbols[w] = "keyword" end
  for _, w in ipairs(words.instructions) do symbols[w] = "function" end
  for _, w in ipairs(words.jumps) do symbols[w] = "operator" end
  for _, w in ipairs(words.types) do symbols[w] = "keyword2" end
  for _, w in ipairs(words.registers) do symbols[w] = "literal" end

  -- The raw lines of an asm block: AT&T GAS.
  local gas = {
    name = "JP10 asm lines",
    files = {},
    comment = "#",
    patterns = {
      { pattern = "%$'.",                       type = "number"   },   -- $'#: a character
      { pattern = "'.",                         type = "number"   },
      { pattern = "#.*",                        type = "comment"  },
      { pattern = { '"', '"', '\\' },           type = "string"   },
      { pattern = "%%[%a][%w]*",                type = "literal"  },   -- %rax
      { pattern = "%$%-?0x%x+",                 type = "number"   },   -- $0x10
      { pattern = "%$%-?%d+",                   type = "number"   },   -- $5
      { pattern = "%-?0x%x+",                   type = "number"   },
      { pattern = "%-?%d+",                     type = "number"   },
      { pattern = "^%s*[%w_%.]+:",              type = "keyword2" },   -- a label
      { pattern = "^%s*%.[%w_]+",               type = "keyword"  },   -- .directive
      { pattern = "^%s*[%a][%w]*",              type = "function" },   -- the mnemonic
      { pattern = "[%a_][%w_]*",                type = "normal"   },
      { pattern = "[%(%),]",                    type = "operator" },
    },
    symbols = {},
  }

  syntax.add {
    name = "JP10",
    files = { "%.j10$" },
    comment = "#",
    patterns = {
      { pattern = "#.*",                        type = "comment"  },
      -- asm ... { up to the } alone on its line: the raw lines are GAS
      { pattern = { "asm%f[^%w_][^{]*{", "^%s*}" }, type = "keyword", syntax = gas },
      { pattern = { '"', '"', '\\' },           type = "string"   },
      { pattern = "'\\?.'",                     type = "string"   },
      { pattern = "%d+%.%d+[eE][%-+]?%d+",      type = "number"   },   -- 1.5e-9 (stage 8)
      { pattern = "%d+%.%d+",                   type = "number"   },   -- 1.5
      { pattern = "0x[%x_]+",                   type = "number"   },
      { pattern = "0b[01_]+",                   type = "number"   },
      { pattern = "%d[%d_]*",                   type = "number"   },
      { pattern = "%->",                        type = "operator" },
      -- a description file (stage 8): "public c NAME(", "link pkg-config", "link lib"
      { pattern = "public%s+c%f[%s]",           type = "keyword"  },
      { pattern = "link%s+pkg%-config%f[%s]",   type = "keyword"  },
      { pattern = "link%s+lib%f[%s]",           type = "keyword"  },
      { pattern = "[%a_][%w_]*%f[(]",           type = "function" },   -- a call
      { pattern = "[%a_][%w_]*",                type = "symbol"   },
      { pattern = "[%[%]%(%){}:,.*=<>!&|+%-]",  type = "operator" },
    },
    symbols = symbols,
  }

  -- Which lines of DOC are the raw lines of an asm block (kept per change).
  local function asm_lines(doc)
    local id = doc:get_change_id()
    if doc.jp10_asm_id == id then return doc.jp10_asm end
    local set, inside = {}, false
    for i, text in ipairs(doc.lines) do
      local code = text:gsub("#.*", "")
      if inside then
        if code:match("^%s*}%s*$") then inside = false else set[i] = true end
      elseif code:match("^%s*asm%f[^%w_]") and code:match("{%s*$") then
        inside = true
      end
    end
    doc.jp10_asm, doc.jp10_asm_id = set, id
    return set
  end
  J.asm_lines = asm_lines

  -- The tint behind them: the text colour, very faint, over the background.
  local draw_line_body = DocView.draw_line_body
  function DocView:draw_line_body(line, x, y)
    if J.is_j10(self.doc) and asm_lines(self.doc)[line] then
      local c = style.text
      renderer.draw_rect(self.position.x, y, self.size.x, self:get_line_height(),
                         { c[1], c[2], c[3], 18 })
    end
    return draw_line_body(self, line, x, y)
  end
end
