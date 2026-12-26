-- =============================================================================
--  syntax.lua - colours for .j10 files
-- =============================================================================
--  Keywords, instructions, jumps, types, registers, numbers, strings and
--  comments each take the theme's colour for their kind.  The raw lines of an
--  asm block are coloured as AT&T GAS, on a slightly tinted background.
--
--  The word lists are the translator's own (src/parse.c); a test in
--  tests/editor checks that they still match.
-- =============================================================================
local syntax  = require "core.syntax"
local style   = require "core.style"
local DocView = require "core.docview"

return function(J)
  local keywords = {
    "program", "const", "struct", "data", "buffers", "text", "functions", "code",
    "function", "regs", "call", "loop", "if", "else", "break", "continue", "via",
    "use", "returns", "uses", "changes", "never", "reads", "syscall", "except",
    "sizeof", "as", "return", "preserve", "restore", "stack", "asm", "library", "public",
    "callback", "offsetof", "trap",
    "cvttsd2si", "cvttss2si", "cvtsd2si", "cvtss2si", "ud2",
  }
  -- Words that are the language's only where they stand: names elsewhere.
  local statements = { "ask", "asks" }
  local instructions = {
    "inc", "dec", "neg", "not",
    "mov", "add", "sub", "and", "or", "xor", "cmp", "test",
    "shl", "shr", "sar", "rol", "ror", "imul", "fit", "lea", "div", "idiv",
    "addsd", "subsd", "mulsd", "divsd", "sqrtsd", "ucomisd",
    "addss", "subss", "mulss", "divss", "sqrtss", "ucomiss",
    "cvtsi2sd", "cvtsi2ss", "cvtss2sd", "cvtsd2ss",
  }
  local jumps = {
    "je", "jne", "jz", "jnz", "jl", "jle", "jg", "jge",
    "jb", "jbe", "ja", "jae", "jo", "jno", "jp", "jnp",
  }
  local types = { "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64", "f32", "f64" }
  local registers = {
    "rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
    "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
    "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7",
    "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15",
  }
  J.syntax_words = { keywords = keywords, instructions = instructions,
                     jumps = jumps, types = types, registers = registers }

  local symbols = {}
  for _, w in ipairs(keywords) do symbols[w] = "keyword" end
  for _, w in ipairs(statements) do symbols[w] = "keyword" end
  for _, w in ipairs(instructions) do symbols[w] = "function" end
  for _, w in ipairs(jumps) do symbols[w] = "operator" end
  for _, w in ipairs(types) do symbols[w] = "keyword2" end
  for _, w in ipairs(registers) do symbols[w] = "literal" end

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
