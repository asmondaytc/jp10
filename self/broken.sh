#!/bin/sh
# self/broken.sh - does a test fail without the fix it is for?
#
#   sh self/broken.sh
#   sh self/broken.sh fit [FILE]
#   sh self/broken.sh run FILE
#
# Each row below breaks one line of a copy of the translator, builds the copy,
# and compares it with ./jp10-seed on the test named: the listing, and the .s of a
# program.  The two have to differ.  The copy as it is has to agree on every
# test first, or a difference would say nothing.  A copy that does not build was
# not tested: that is a failure, and never counts as caught.  The same goes for a file that
# check.j10 does not use, and for a program that a test makes of the copy's files.  Nor was one that a
# time limit stopped, here or in the test: that may say only that the computer was busy.
# Below a caught row is the check that failed, so a row caught by another check than the one
# it is for can be seen.  When a test fails with nothing broken, what it said is shown, and
# all of it is kept in self/scratch/broken.said.
# It is not part of
# self/test.sh: run it after changing a function named here, or its test.
# JP10_JOBS is how many run at once: 4 unless it is set, and fewer when there is
# little memory (self/jobs.sh).
#
# fit builds nothing: it says which rows can no longer be applied, and why, or how
# many there are.  self/ftest.sh runs it in the gate.  The rows are those below, or
# those of FILE, with tabs between.  run is a run with the rows of FILE.

cd "$(dirname "$0")/.." || exit 2
mkdir -p self/scratch
export TMPDIR=self/scratch

# row TEST FUNCTION OLD NEW: OLD is in one line of FUNCTION, and only one.  "OLD @@ OLD"
# with "NEW @@ NEW" changes two lines, for what is moved.  A ~~ in NEW is a new line.
#
# A TEST 152:NAME is NAME, for a mistake that never ends, or that is itself far too much
# work: the copy MUST be ended by the limit on its processor time, which is status 152
# (128 + SIGXCPU).  With any other end the row is missed, also when the test sees
# another difference.  In a row that does not say 152, a copy that uses up its
# processor time is not tested.
#
# Why that limit may decide, and one of time on the clock never does: a program is
# charged only for its own work.  On a busy computer it waits longer for its turn, and
# the clock counts that, so a good copy can be stopped too.  Its own work stays the same,
# and a good copy needs far less than the limit, while one that spins reaches any limit.
#
# A TEST check:NAME is NAME with --check, test:NAME in the test build, and
# both:NAME with the two together.  regs:NAME is jp10 regs on it.  The TEST drive
# is self/dtest.sh, map self/ltest.sh, vals self/vtest.sh, trap self/ttest.sh, elseif
# self/etest.sh, calltest self/qtest.sh, notes self/ntest.sh, ask self/ktest.sh, upgrade
# self/gtest.sh, deep self/xtest.sh, lists self/stest.sh, loud self/wtest.sh,
# wasc self/otest.sh, samples self/ztest.sh, readmap self/maptest.sh,
# report self/reptest.sh, find self/findtest.sh, time self/timetest.sh,
# and learnread self/learntest.sh, whose copy is of learnshow.j10, and learn the same with work, of
# learnwork.j10.  learncmd is self/cmdtest.sh, of jp10 learn itself.
# grid is a ninth of self/grid.sh.  guard:PART is that part of self/jtest.sh.  FUNCTION is in self/check.j10, or in self/drive.j10,
# self/scan.j10, self/users.j10, self/guard.j10, self/samples.j10, self/readmap.j10, self/report.j10,
# self/time.j10, self/findlib.j10, self/linemap.j10 or self/header.j10.
#
# No row may name send_signal: a copy in which that function is broken could send a signal
# to every process there is.  fit refuses one, and "run" too.
rows() {
    # jp10 learn, what gcc and objdump say of a C file
    row learnread magnitude 'mov ALL_ONES / 10, limit' 'mov ALL_ONES / 16, limit'
    row learnread magnitude 'if base = 8 { mov ALL_ONES / 8, limit }' ''
    row learnread magnitude 'if letter = '"'"'-'"'"' { mov 1, number_minus }' ''
    row learnread unsigned_number 'if too_big = 1 {' 'if too_big = 2 {'
    row learnread magnitude 'mov 16, base' 'mov 10, base'
    row learnread magnitude 'if chars[0] = '"'"'0'"'"' { mov 8, base }' ''
    row learnread word_length 'FOR_REG && letter = '"'"'_'"'"' {' 'FOR_REG && letter = 1 {'
    # (a name is never cut: jpterm's copies learn_call_cut and learn_call_odd_letter, and others)
    row learnread word_length 'if letter = '"'"'+'"'"' || letter' 'if letter'
    row learnread word_length '|| letter = '"'"'-'"'"' || letter = '"'"'>'"'"' {' '|| letter = '"'"'>'"'"' {'
    row learnread word_length '|| letter = '"'"'-'"'"' || letter = '"'"'>'"'"' {' '|| letter = '"'"'-'"'"' {'
    row learnread word_length 'if letter = '"'"' '"'"' || letter = '"'"'\t'"'"' { mov 0, good }' 'if letter = '"'"'$'"'"' { mov 0, good }'
    row learnread word_length 'if letter = '"'"' '"'"' || letter = '"'"'\t'"'"' { mov 0, good }' 'if letter > 127 { mov 0, good }'
    row learnread split_operands 'if j = 0 && count = 0 { return 0 }' 'if j = 0 && count = 0 { return 0 } ~~ if j > 79 { mov 79, j }'
    row learnread spell 'mov spelled.p, made' 'mov spelled.p, made ~~ mov spelled.length, one ~~ if one > 159 { mov 0, made[159] }'
    row learnread read_insn 'mov text_piece(here, length), name' 'if length > 199 { mov 199, length } ~~ mov text_piece(here, length), name'
    row learnread read_relocation 'FOR_SYMBOL, ANY_LENGTH' 'FOR_SYMBOL, 99'
    row learnread read_jump 'FOR_SYMBOL, ANY_LENGTH' 'FOR_SYMBOL, 99'
    row learnread function_line 'FOR_FUNCTION, ANY_LENGTH' 'FOR_FUNCTION, 199'
    row learnread read_sections 'FOR_SECTION, ANY_LENGTH' 'FOR_SECTION, 199'
    row learn type_or_none 'if made = 0 { mov zero_room(1), made }' 'if made = 0 { mov zero_room(1), made } else if made[0] = '"'"'*'"'"' && made[1] = '"'"'S'"'"' { mov 0, made[95] }'
    row learnread one_more 'imul number, total' 'imul each, total'
    row learnread one_more 'shl 1, total' ''
    row learnread brace_only '&& letter != '"'"'}'"'"' && letter != '"'"'\r'"'"' { break }' '{ break }'
    row learnread location_reg 'mov begins(name, "DW_OP_regx"), yes' 'mov begins(name, "DW_OP_regy"), yes'
    row learnread location_reg 'mov find_words(where, "DW_OP_stack_value"), found' 'mov find_words(where, "DW_OP_stack_valu_"), found'
    row learnread location_reg 'mov find_words(where, "DW_OP_entry_value"), found' 'mov find_words(where, "DW_OP_entry_valu_"), found'
    row learnread location_reg 'mov find_words(where, "DW_OP_piece"), found' 'mov find_words(where, "DW_OP_piec_"), found'
    row learnread location_reg 'sub 17 - XMM_FIRST, reg' ''
    row learnread attribute_name 'mov find_words(from, "): "), found' 'mov find_words(from, ")_ "), found'
    row learnread build_function 'if entry.has_high = 0 { mov 0, whole }' ''
    row learnread read_places 'if open = 1 { call add_range(line) }' 'if open = 0 { call add_range(line) }'
    row learnread read_places 'mov find_words(line, "location view pair"), found' 'mov find_words(line, "location view_pair"), found'
    row learnread kind_of 'if what = 6 || what = 8 { mov LT_CHAR, kind }' 'if what = 6 { mov LT_CHAR, kind }'
    row learnread add_members 'if value != depth { continue }' ''
    row learnread build_types 'if j = LT_POINTER { mov 8, value }' ''
    row learnread build_types 'if entry.encoding = 5 ' 'if entry.encoding = 7 '
    row learnread build_types 'if found != 0 && type.size = 0 {' 'if found != 0 && type.size = 9 {'
    row learnread build_types 'imul type.count, value' ''
    row learnread build_function 'if entry.has_low = 1 && entry.declared = 0 {' 'if entry.has_low = 1 {'
    row learnread build_function 'if entry.tag = TAG_PARAM && value = depth {' 'if entry.tag = TAG_PARAM {'
    row learnread build_function '} else if entry.tag = TAG_VAR && entry.name != 0 {' '} else if entry.tag = TAG_VAR {'
    row learnread reg_named 'if letter = '"'"'w'"'"' { mov 16, size }' ''
    row learnread reg_named 'add XMM_FIRST, short' ''
    row learnread read_operand 'if reg = NO_REG || reg = RIP { mov OP_NONE, to.kind }' 'if reg = NO_REG { mov OP_NONE, to.kind }'
    row learnread read_operand 'if value = 0 { mov OP_NONE, to.kind }' ''
    row learnread read_operand 'if letter != 0 && letter != '"'"' '"'"' { mov OP_NONE, to.kind }' ''
    row learnread read_indirect 'if comma != 0 && comma < found {' 'if comma != 0 {'
    row learnread split_operands 'if letter = '"'"')'"'"' { dec depth }' ''
    row learnread split_operands 'if count = 3 { return -1 }' 'if count = 3 { return 3 }'
    row learnread spell 'if from[0] = '"'"'p'"'"' { mov 64, one }' ''
    row learnread spell 'if operand.kind = OP_REG && operand.bits <= 64 { mov operand.bits, bits }' 'if operand.kind = OP_REG { mov operand.bits, bits }'
    row learnread spell 'sub one, value' ''
    row learnread spell 'if from != here && from[0] = '"'"'('"'"' {' 'if from != here {'
    row learnread read_insn 'mov begins(here, "data16 "), yes' 'mov begins(here, "data17 "), yes'
    row learnread read_jump 'if is_call = 0 { mov 1, to.has_target }' 'mov 1, to.has_target'
    row learnread read_jump 'if to.has_target = 0 && to.callee != 0 {' 'if to.callee != 0 {'
    row learnread read_insn 'mov value, operand.added' ''
    row learnread function_line 'if same = 1 { mov func, to[0] }' 'if same = 1 && to[0] = 0 { mov func, to[0] }'
    row learnread read_insns 'mov func.high, value' 'mov 0, value'
    row learnread read_bytes 'cmp 4, pairs' 'cmp 5, pairs'
    row learnread read_bytes 'cmp 4, group' 'cmp 3, group'
    row learnread read_line_table 'if insn.line = 0 { mov last, insn.line }' ''
    row learnread read_sections 'mov begins(name, ".rodata"), yes' 'mov begins(name, ".rodata."), yes'
    row learnread run_tool 'if status != 0 { mov zero_room(1), said }' 'if status = 99 { mov zero_room(1), said }'
    row learnread run_tool 'if status < 0 { call learn_not_started(name) }' ''
    row learnread run_tool 'if length >= LONGEST {' 'if length > LONGEST {'
    row learnread run_tool 'if length >= LONGEST {' 'if length >= LONGEST - 1 {'
    row learnread learn_read 'if tool_status = 126 || tool_status = 127 {' 'if tool_status = 127 {'
    row learnread learn_read 'if tool_status = 126 || tool_status = 127 {' 'if tool_status = 126 {'
    row learnread learn_read 'mov joined("-c ", given, " ", learn_gcc_options, " -o '"'"'"), made' 'mov joined("-c ", learn_gcc_options, " ", given, " -o '"'"'"), made'
    row learnread read_insns 'call bad_objdump("the instructions", line)' 'call print("")'
    row learnread put_byte 'if place >= to.room {' 'if place > to.room {'
    row learnread function_line 'if func.defined = 1 && func.low' 'if func.defined != 9 && func.low'
    row learnread add_range 'if size > MOST_PLACE { mov MOST_PLACE, size }' ''
    row learnread scanned_number 'if digit < 0 {' 'if digit < -1 {'
    # jp10 learn, the blocks and the values of each function
    row learn gcc_name 'if entry.match = START { break }' 'if entry.match = START && size > 0 { break }'
    row learn gcc_name 'letter = '"'"'b'"'"' || ' ''
    row learn gcc_name '&& its[size + 1] = 0' ''
    row learn second_of 'mov entry.second, second' 'mov S_READ, second'
    row learn is_nop '&& op[0].bits = 16' ''
    row learn find_ctype 'if same_text(words, wanted) = 1 {' 'if same_text(words, wanted) = 2 {'
    row learn use_struct 'if its.nmembers = 0 {' 'if its.nmembers = 9 {'
    row learn use_struct '&& inner.count > 0' ''
    row learn type_of 'size != 8 {' 'size != 16 {'
    row learn type_of 'if its.is_signed != 0 {' 'if its.is_signed = 0 {'
    row learn type_of 'if same_text(first, "signed char") = 1 {' 'if same_text(first, "signed char") = 0 {'
    row learn type_of 'mov 1, reads_only' ''
    row learn bits_of_type 'if type[0] = '"'"'*'"'"' { return }' ''
    row learn bits_of_type 'if type[0] = '"'"'r'"'"' && type[1] = '"'"'e'"'"' { return }    # reads' ''
    row learn holds_decimal 'if bare.kind != LT_CONST { break }' 'break'
    row learn param_place 'if yes = 1 { inc decimals } else { inc whole }' 'inc whole'
    row learn param_place 'if whole < 6 {' 'if whole < 5 {'
    row learn read_decl 'decl.nparams >= 8' 'decl.nparams >= 3'
    row learn read_decl 'mov 1, decl.more' ''
    row learn section_text 'letter != '"'"'\t'"'"' && ' ''
    row learn section_text '|| letter = 127' ''
    row learn format_kinds '&& letter != 39' ''
    row learn format_kinds 'if letter = '"'"'*'"'"' {' 'if letter = '"'"'Y'"'"' {'
    row learn format_kinds 'if here[0] = '"'"'*'"'"' {' 'if here[0] = '"'"'Y'"'"' {'
    row learn format_kinds '&& letter != '"'"'z'"'"'' ''
    row learn writer_before 'cmp block, all[j]' 'cmp block, block'
    row learn writer_before 'if same_text(words, "call") = 1 { break }' ''
    row learn writer_before 'entry.instr = I_CMP || ' ''
    row learn writer_before ' || entry.instr = I_TEST' ''
    row learn add_arg 'if decimals < 8 {' 'if decimals < 9 {'
    row learn read_format 'mov found, its.counted_at' ''
    row learn read_format 'if op.number = decimals { return 1 }' 'return 1'
    row learn read_call 'if to != 0 {' 'if to != 0 && where > 99999 {'
    row learn read_call 'if same_text(words, "callback") = 1 {' 'if same_text(words, "callbac_") = 1 {'
    row learn prologue 'if same_text(words, "push") = 0 { break }' 'if same_text(words, "push") = 1 { break }'
    row learn prologue 'work.lined_up = 0 || ' ''
    row learn make_blocks 'if same_text(words, "ret") = 1 { mov 1, leads[i + 1] }' ''
    row learn end_block 'if block.ends = ENDS_JUMP { return 1 }' ''
    row learn order_blocks 'if seen[i] = 0 {' 'if seen[i] = 9 {'
    row learn is_above 'mov 0, yes' 'mov 1, yes'
    row learn way_out 'if depth > 3 {' 'if depth > 9 {'
    row learn way_out 'if same_text(words, "pop") = 1 { continue }' ''
    row learn way_out 'if one.nfrom > 1 && one.ends != ENDS_RETURN {' 'if one.nfrom > 1 {'
    row learn way_out 'add count, more' ''
    row learn fill_loop 'if body[its] = 1 { return }' ''
    row learn smallest_loop 'i != skipped && ' ''
    row learn find_loops 'if lines <= 3 {' 'if lines <= 2 {'
    row learn find_loops '(loop0.after < 0 || block_number = loop0.head)' 'loop0.after < 0'
    row learn add_width 'inc its.nwidths' ''
    row learn call_effect 'if call0.counted_at >= 0 { or AX_BIT, its.read }' ''
    row learn call_effect 'or AX_BIT, its.read' ''
    row learn operand_widths 'if kind = IK_SHIFT && left = 2 { mov 1, shift }' ''
    row learn operand_widths 'if kind = IK_COMPARE { mov 1, reads_last }' ''
    row learn operand_widths 'if last.kind = OP_REG { mov last.bits, address }' ''
    row learn operand_widths '|| mask != 0 {' '{'
    row learn reads_of 'if last.kind = OP_REG { mov mask, its.written } else { mov mask, its.read }' 'mov mask, its.written'
    row learn reads_of 'if entry.instr = I_IMUL && insn.nops != 3 { mov S_BOTH, does }' 'if entry.instr = I_IMUL { mov S_BOTH, does }'
    row learn reads_of 'insn.nops = 1 || entry.instr = I_DIV' 'entry.instr = I_DIV'
    row learn reads_of 'if does = S_READ || last.kind = OP_MEM {' 'if does = S_READ {'
    row learn reads_of 'op.base = last.reg && op.index' 'op.index'
    row learn reads_of '&& op.index != last.reg' ''
    row learn is_there 'range.low <= at' 'range.low < at'
    row learn is_there '&& at < range.high' ''
    row learn line_assigns 'if after[0] = '"'"'+'"'"' && after[1] = '"'"'+'"'"' { return }' ''
    row learn line_assigns 'if after[0] = '"'"'-'"'"' && after[1] = '"'"'-'"'"' { return }' ''
    row learn line_assigns 'if before = '"'"'+'"'"' && before2 = '"'"'+'"'"' { return }' ''
    row learn line_assigns 'if before = '"'"'-'"'"' && before2 = '"'"'-'"'"' { return }' ''
    row learn line_assigns 'cmp '"'"' '"'"', after[0]' 'cmp '"'"'_'"'"', after[0]'
    row learn line_assigns 'if letter = '"'"'='"'"' && next != '"'"'='"'"' { return }' 'if letter = '"'"'='"'"' { return }'
    row learn line_assigns 'letter = '"'"'+'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'-'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'*'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'/'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'%'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'&'"'"' || ' ''
    row learn line_assigns 'letter = '"'"'|'"'"' || ' ''
    row learn line_assigns 'if (letter = '"'"'<'"'"' || letter = '"'"'>'"'"') && next = letter && after[2] = '"'"'='"'"' { return }' ''
    row learn name_at 'if line_assigns(file0, number, words) = 1 {' 'if line_assigns(file0, number, words) = 2 {'
    row learn find_live 'or effect.lost, writes' ''
    row learn join_defs 'if root < first {' 'if root > first {'
    row learn name_ends 'if reg < FIRST_XMM || name = 0 {' 'if name = 0 {'
    row learn name_ends 'xor 1, yes' 'mov 0, yes'
    row learn make_defs 'mov insn.next, at' 'mov insn.at, at'
    row learn make_defs '} else if also != 0 {' '} else if also = 0 {'
    row learn pass_insn 'if mask != 0 && now0[reg_number - 1] >= 0 {' 'if mask != 0 && now0[reg_number - 1] < 0 {'
    row learn pass_insn '} else if rest = 0 {' '} else if rest != 0 {'
    row learn pass_on 'if mask = 0 { continue }' ''
    row learn note_width 'bits = 64 && web.whole_at = 0 && copies = 0' 'bits = 64 && copies = 0'
    row learn note_width 'bits = 64 && web.whole_at = 0 && copies = 0' 'bits = 64 && web.whole_at = 0'
    row learn note_width 'web.least = 0 || ' ''
    row learn make_webs '&& def.by = BY_INSN' ''
    row learn make_webs 'if def.by = AT_START { mov -1, web.first }' ''
    row learn make_webs 'inc web.param' ''
    row learn make_webs 'if i < web.first { mov i, web.first }' ''
    row learn web_widths 'if bits > found.written { mov bits, found.written }' 'mov bits, found.written'
    row learn can_move 'if i = goal && written = 1 {' 'if i = goal {'
    row learn can_move 'if made[copied] >= 0 {' 'if made[copied] >= 0 && i < 0 {'
    row learn can_move 'if made[its] >= 0 { mov 1, written }' 'if made[its] >= 0 && i > goal { mov 1, written }'
    row learn can_move 'add place, next' ''
    row learn can_move 'if seen[next] = 0 {' 'if next != 0 {'
    row learn sort_works 'if low < one.low {' 'if low > one.low {'
    row learn first_look 'if yes = 0 {' 'if yes = 9 {'
    row learn first_look 'if func.nparams > 6 {' 'if func.nparams > 7 {'
    row learn moves_number 'words[2] != '"'"'v'"'"' {' 'words[2] != '"'"'v'"'"' || words[3] = '"'"'+'"'"' {'
    row learn moves_number 'if op.kind = OP_IMM {' 'if op.kind != 99 {'
    row learn types_of_vars 'if var.name = 0 {' 'if var.name = 0 && left > 9 {'
    row learn types_of_vars 'sub left, number' 'mov 0, number'
    # (an entry that points to another for its name)
    row learnread take_origin 'if other.at = place {' 'if other.at != place {'
    row learnread take_origin 'mov name, entry.name' ''
    row learnread take_origin 'mov value, entry.type_at' ''
    row learnread take_origin 'mov value, entry.external' ''
    row learnread take_origin 'mov value, entry.line' ''
    row learnread fill_entry 'if which = AT_TYPE { mov number, to.type_at }' 'if which != 99 { mov number, to.type_at }'
    row learnread fill_entry '} else if which = AT_TYPE || which = AT_ORIGIN {' '} else if which = AT_TYPE {'
    row learnread build_function 'if entry.name = 0 && entry.has_low = 1 && entry.declared = 0 {' 'if entry.name = 0 && entry.has_low = 9 {'
    row learnread build_function 'if entry.name = 0 && entry.has_low = 1 && entry.declared = 0 {' 'if entry.name = 0 && entry.has_low = 1 {'
    row learnread build_function 'if value <= inlined { mov 0, inlined }' ''
    row learnread build_function 'if value <= inlined { mov 0, inlined }' 'if value < inlined { mov 0, inlined }'
    row learnread build_function 'if inlined = 0 && entry.tag = TAG_INLINED {' 'if inlined = 99 {'
    row learnread build_function 'if inlined = 0 && entry.tag = TAG_INLINED {' 'if entry.tag = TAG_INLINED {'
    row learnread build_function 'if inlined = 0 && has_origin != 0 {' 'if inlined = 0 {'
    row learnread build_function 'if inlined = 0 && has_origin != 0 {' 'if has_origin != 0 {'
    row learnread function_line 'if func.defined = 1 && func.low = begins_at {' 'if func.defined = 1 {'
    row learnread value_of_hex 'sub '"'"'a'"'"' - 10, value' 'sub '"'"'a'"'"', value'
    row learnread value_of_hex 'sub '"'"'A'"'"' - 10, value' 'sub '"'"'A'"'"', value'
    row learnread skip_blanks 'if letter != '"'"' '"'"' &&' 'if letter != 8 &&'
    row learnread signed_number 'if number_minus = 1 {' 'if number_minus = 2 {'
    row learnread signed_number 'size > 9223372036854775807 {' 'size > 2147483647 {'
    row learnread find_words 'cmp place[i], other' 'cmp place[0], other'
    row learnread find_words 'mov 0, place' ''
    row learnread find_letter 'mov 0, place' ''
    row learnread find_last 'if here = letter {' 'if here = letter && place = 0 {'
    row learnread text_piece 'cmp size, i' 'cmp 1, i'
    row learnread split_lines 'mov 0, here[0]' ''
    row learnread bad_objdump 'call leave(1)' 'call leave(2)'
    row learnread attribute_value 'cmp '"'"' '"'"', letter' 'cmp 1, letter'
    row learnread which_tag 'mov i, tag' 'mov NTAGS, tag'
    row learnread which_attribute 'mov i, least' 'mov 0, least'
    row learnread new_entry 'mov depth, entry.depth' 'mov 0, entry.depth'
    row learnread read_entries 'dec count' 'mov 0, count'
    row learnread learn_type 'if type.at = at { return }' 'if type.at >= at { return }'
    row learnread learn_strip 'if bare.kind != LT_TYPEDEF' 'if bare.kind = LT_TYPEDEF'
    row learnread fill_var 'mov value, to.line' 'mov 0, to.line'
    row learnread fill_var 'if list.at = value {' 'if list.at != value {'
    row learnread needs_size 'cmp 25, i' 'cmp 24, i'
    row learnread size_letter 'if bits = 16 {' 'if bits = 17 {'
    row learnread section_name 'mov here, name' 'mov 0, name'
    row learnread set_line 'xor 1, yes' ''
    row learnread learn_not_started 'call leave(1)' 'call leave(2)'
    row learnread objdump '" '"'"'", its' '" ", its'
    row learn make_blocks 'if insn.has_target != 0 || words[0] = '"'"'j'"'"' {' 'if insn.has_target != 0 {'
    row learn cut_reads 'if of = W_IMPLIED && entry.does != G_WIDE { return 1 }' ''
    # (the types of the values)
    row learn names_pointer 'if type[0] = '"'"'*'"'"' {' 'if type[0] != '"'"'*'"'"' {'
    row learn pointee 'if rest[0] = 0 {' 'if rest[0] != 0 {'
    row learn pointee_struct 'if name = 0 {' 'if name != 0 {'
    row learn pointee_size 'if rest = 0 {' 'if rest != 0 {'
    row learn pointee_size 'if yes = 1 {' 'if yes != 1 {'
    row learn pointee_size 'if found != 0 {' 'if found = 0 {'
    row learn web_read 'if def >= 0 {' 'if def > 0 {'
    row learn give_sign 'if first.sign < 0 {' 'if first.sign <= 0 {'
    row learn sign_read 'if sign = ONLY_SIGNED {' 'if sign != ONLY_SIGNED {'
    row learn sign_read 'if sign = ONLY_UNSIGNED {' 'if sign != ONLY_UNSIGNED {'
    row learn jump_sign 'if same_text(first, word) = 1 {' 'if same_text(first, word) != 1 {'
    row learn jump_sign 'if row >= JMP_JL && row <= JMP_JGE {' 'if row <= JMP_JGE {'
    row learn jump_sign 'if row >= JMP_JB && row <= JMP_JAE {' 'if row <= JMP_JAE {'
    row learn jump_sign 'if row >= JMP_JB && row <= JMP_JAE {' 'if row >= JMP_JB {'
    row learn jump_sign 'if its[0] = '"'"'j'"'"' && ((its[1] = '"'"'s'"'"' && its[2] = 0) || (its[1] = '"'"'n'"'"' && its[2] = '"'"'s'"'"' && its[3] = 0)) {' 'if its[0] = '"'"'j'"'"' {'
    row learn widened 'if letter = '"'"'i'"'"' {' 'if letter != '"'"'i'"'"' {'
    row learn widened 'if letter = '"'"'u'"'"' {' 'if letter != '"'"'u'"'"' {'
    row learn number_type 'if its = 1 {' 'if its != 1 {'
    row learn learn_types 'if named_types(work) = 0 {' 'if named_types(work) != 0 {'
    row learn learn_types 'if cut_reads(work, which, W_OPERAND) = 0 {' 'if cut_reads(work, which, W_OPERAND) != 0 {'
    row learn learn_types 'if cut_results(work, which) = 0 {' 'if cut_results(work, which) != 0 {'
    row learn learn_types 'if cut_reads(work, which, W_ADDRESS) = 0 {' 'if cut_reads(work, which, W_ADDRESS) != 0 {'
    row learn learn_types 'if cut_reads(work, which, W_IMPLIED) = 0 {' 'if cut_reads(work, which, W_IMPLIED) != 0 {'
    row learn learn_types 'if part_written(work, which) = 0 {' 'if part_written(work, which) != 0 {'
    row learn ctype_of 'if found != 0 {' 'if found = 0 {'
    row learn named_types 'if name != 0 {' 'if name = 0 {'
    row learn named_types 'if ctype != 0 {' 'if ctype = 0 {'
    row learn named_types 'if made[0] = 0 {' 'if made[0] != 0 {'
    row learn named_types 'if words[0] = '"'"'i'"'"' {' 'if words[0] != '"'"'i'"'"' {'
    row learn named_types 'if web.pointer = 0 && web.param = 0 && web.most > many {' 'if web.pointer = 0 && web.most > many {'
    row learn named_types 'if web.pointer = 0 && web.param = 0 && web.most > many {' 'if web.pointer = 0 && web.param = 0 {'
    row learn scaled_size 'if all[where] != 0 || all[where + 1] != 0 {' 'if all[where + 1] != 0 {'
    row learn scaled_size 'if all[where] != 0 || all[where + 1] != 0 {' 'if all[where] != 0 {'
    row learn scaled_size 'if all[where + 1] != block {' 'if all[where + 1] = block {'
    row learn scaled_size 'if entry.instr != I_MOV {' 'if entry.instr = I_MOV {'
    row learn scaled_size 'if entry.instr != I_SHL {' 'if entry.instr = I_SHL {'
    row learn scaled_size 'if shift[0].kind != OP_IMM || shift[1].kind != OP_REG || shift[1].reg != reg {' 'if shift[0].kind != OP_IMM || shift[1].kind != OP_REG {'
    row learn scaled_size 'if bits < 4 || bits > 12 {' 'if bits <= 4 || bits > 12 {'
    row learn fold_indexes 'if items = 0 {' 'if items != 0 {'
    row learn fold_indexes 'if index.pointer = 1 {' 'if index.pointer != 1 {'
    row learn fold_indexes 'if folds_address(work, which, size) = 0 {' 'if folds_address(work, which, size) != 0 {'
    row learn fold_indexes 'if only_index(work, which, size) = 0 {' 'if only_index(work, which, size) != 0 {'
    row learn folds_address 'if all[where + 2] != block {' 'if all[where + 2] = block {'
    row learn folds_address 'if entry = 0 {' 'if entry != 0 {'
    row learn folds_address 'if entry.instr != I_ADD {' 'if entry.instr = I_ADD {'
    row learn folds_address 'if insn.nops != 2 {' 'if insn.nops = 2 {'
    row learn folds_address 'if op[1].reg != reg || op[1].bits != 64 {' 'if op[1].reg != reg {'
    row learn folds_address 'if base.pointer = 0 {' 'if base.pointer != 0 {'
    row learn folds_address 'if struct_type = 0 {' 'if struct_type != 0 {'
    row learn folds_address 'if bytes != items {' 'if bytes = items {'
    row learn folds_address 'if web.type[0] = 0 {' 'if web.type[0] != 0 {'
    row learn only_index 'if entry = 0 {' 'if entry != 0 {'
    row learn only_index 'if mask = 0 {' 'if mask != 0 {'
    row learn only_index 'if web != made {' 'if web = made {'
    row learn only_index 'if op.kind = OP_REG && op.reg = reg {' 'if op.reg = reg {'
    row learn only_index 'if op.kind = OP_REG && op.reg = reg {' 'if op.kind = OP_REG {'
    row learn only_index 'if op.kind = OP_MEM && op.base = reg {' 'if op.kind = OP_MEM {'
    row learn only_index 'if web = 0 {' 'if web != 0 {'
    row learn only_index 'if web.pointer = 0 {' 'if web.pointer != 0 {'
    row learn only_index 'if struct_type = 0 {' 'if struct_type != 0 {'
    row learn only_index 'if bytes != items {' 'if bytes = items {'
    row learn only_index 'if web != index {' 'if web = index {'
    row learn only_index 'if can_move(work, reg0, copy, from, upto) = 0 {' 'if can_move(work, reg0, copy, from, upto) != 0 {'
    row learn join_kinds 'if entry = 0 {' 'if entry != 0 {'
    row learn join_kinds 'if insn.nops != 2 {' 'if insn.nops = 2 {'
    row learn join_kinds 'if instr = I_LEA {' 'if instr != I_LEA {'
    row learn join_kinds 'if op[0].kind != OP_MEM || op[0].base < 0 || op[0].base >= GENERAL {' 'if op[0].kind != OP_MEM || op[0].base >= GENERAL {'
    row learn join_kinds 'if op[0].kind != OP_MEM || op[0].base < 0 || op[0].base >= GENERAL {' 'if op[0].kind != OP_MEM || op[0].base <= 0 || op[0].base >= GENERAL {'
    row learn join_kinds 'if instr != I_MOV && instr != I_ADD && instr != I_SUB && instr != I_CMP && instr != I_AND && instr != I_OR && instr != I_XOR && instr != I_IMUL {' 'if instr != I_ADD && instr != I_SUB && instr != I_CMP && instr != I_AND && instr != I_OR && instr != I_XOR && instr != I_IMUL {'
    row learn join_kinds 'if instr != I_MOV && instr != I_ADD && instr != I_SUB && instr != I_CMP && instr != I_AND && instr != I_OR && instr != I_XOR && instr != I_IMUL {' 'if instr != I_MOV && instr != I_SUB && instr != I_CMP && instr != I_AND && instr != I_OR && instr != I_XOR && instr != I_IMUL {'
    row learn join_kinds 'if instr = I_CMP {' 'if instr != I_CMP {'
    row learn join_kinds 'if one.pointer = 1 || web.pointer = 1 {' 'if web.pointer = 1 {'
    row learn is_narrow_test 'if entry.instr != I_TEST || its.nops != 2 {' 'if its.nops != 2 {'
    row learn is_narrow_test 'if op[0].kind != OP_IMM || op[1].kind != OP_REG {' 'if op[1].kind != OP_REG {'
    row learn is_narrow_test 'if bits >= 64 || bits < 8 || op[0].number < 0 {' 'if bits >= 64 || bits <= 8 || op[0].number < 0 {'
    row learn is_narrow_test 'if op[0].number >= most {' 'if op[0].number < most {'
    row learn is_narrow_test 'if op[0].number >= most {' 'if op[0].number > most {'
    row learn find_signs 'if found = 0 {' 'if found != 0 {'
    row learn find_signs 'if entry.does = G_CALL {' 'if entry.does != G_CALL {'
    row learn find_signs 'if insn.nops = 0 {' 'if insn.nops != 0 {'
    row learn find_signs 'if (entry.instr = I_CMP || entry.instr = I_TEST) {' 'if (entry.instr != I_CMP || entry.instr = I_TEST) {'
    row learn find_signs 'if which < work.ninsns {' 'if which >= work.ninsns {'
    row learn find_signs 'if sign >= 0 && op[0].kind = OP_REG && op[0].reg < GENERAL {' 'if sign >= 0 && op[0].reg < GENERAL {'
    row learn find_signs 'if sign >= 0 && left > 1 && op[1].kind = OP_REG && op[1].reg < GENERAL {' 'if sign > 0 && left > 1 && op[1].kind = OP_REG && op[1].reg < GENERAL {'
    row learn find_signs 'if is_narrow_test(insn1) = 1 && op[1].reg < GENERAL {' 'if op[1].reg < GENERAL {'
    row learn find_signs 'if sign < 0 {' 'if sign >= 0 {'
    row learn find_signs 'if sign < 0 {' 'if sign <= 0 {'
    row learn find_signs 'if entry.does = G_WIDE {' 'if entry.does != G_WIDE {'
    row learn find_signs 'if entry.instr = I_DIV || entry.instr = I_IDIV {' 'if entry.instr = I_IDIV {'
    row learn find_signs 'if insn.nops != 1 {' 'if insn.nops = 1 {'
    row learn find_signs 'if entry.does = G_INSTR {' 'if entry.does != G_INSTR {'
    row learn find_signs 'if op.reg >= GENERAL && entry.does = G_OTHER {' 'if entry.does = G_OTHER {'
    row learn known_signs 'if type[0] != 0 && web.pointer = 0 {' 'if web.pointer = 0 {'
    row learn known_signs 'if type[0] != 0 && web.pointer = 0 {' 'if type[0] != 0 {'
    row learn result_type 'if call0 = 0 {' 'if call0 != 0 {'
    row learn result_type 'if web = 0 {' 'if web != 0 {'
    row learn result_type 'if words[0] = 0 {' 'if words[0] != 0 {'
    row learn result_type 'if type[0] != 0 {' 'if type[0] = 0 {'
    row learn result_type 'if words[0] = '"'"'i'"'"' {' 'if words[0] != '"'"'i'"'"' {'
    row learn follow_pointers 'if entry = 0 {' 'if entry != 0 {'
    row learn follow_pointers 'if instr != I_MOV && instr != I_LEA {' 'if instr != I_LEA {'
    row learn follow_pointers 'if instr != I_MOV && instr != I_LEA {' 'if instr != I_MOV {'
    row learn follow_pointers 'if last = 0 {' 'if last != 0 {'
    row learn follow_pointers 'if words[0] != 0 {' 'if words[0] = 0 {'
    row learn follow_pointers 'if instr = I_MOV && op.kind = OP_REG && op.reg < GENERAL {' 'if instr = I_MOV && op.reg < GENERAL {'
    row learn follow_pointers 'if op.base >= 0 && op.base < GENERAL && (instr = I_LEA || op.kind = OP_MEM) {' 'if op.base < GENERAL && (instr = I_LEA || op.kind = OP_MEM) {'
    row learn follow_pointers 'if op.base >= 0 && op.base < GENERAL && (instr = I_LEA || op.kind = OP_MEM) {' 'if op.base > 0 && op.base < GENERAL && (instr = I_LEA || op.kind = OP_MEM) {'
    row learn follow_pointers 'if instr = I_LEA && web.pointer = 0 && op.index >= 0 && op.index < GENERAL {' 'if instr = I_LEA && op.index >= 0 && op.index < GENERAL {'
    row learn follow_pointers 'if instr = I_LEA && web.pointer = 0 && op.index >= 0 && op.index < GENERAL {' 'if instr = I_LEA && web.pointer = 0 && op.index < GENERAL {'
    row learn follow_pointers 'if web.pointer = 0 {' 'if web.pointer != 0 {'
    row learn follow_pointers 'if instr = I_MOV && op.kind = OP_MEM {' 'if op.kind = OP_MEM {'
    row learn follow_pointers 'if instr = I_MOV && op.kind = OP_MEM {' 'if instr = I_MOV {'
    row learn follow_pointers 'if bytes != 8 {' 'if bytes = 8 {'
    row learn follow_pointers 'if names_pointer(words) = 0 {' 'if names_pointer(words) != 0 {'
    row learn decimal_types 'if entry = 0 {' 'if entry != 0 {'
    row learn decimal_types 'if entry.instr = I_CVTSI2SS {' 'if entry.instr != I_CVTSI2SS {'
    row learn decimal_types 'if length >= 2 && words[length - 1] = '"'"'s'"'"' && (words[length - 2] = '"'"'s'"'"' || words[length - 2] = '"'"'p'"'"') {' 'if length >= 2 && (words[length - 2] = '"'"'s'"'"' || words[length - 2] = '"'"'p'"'"') {'
    row learn decimal_types 'if last = 0 {' 'if last != 0 {'
    row learn decimal_types 'if op.kind != OP_REG || op.reg < GENERAL {' 'if op.kind != OP_REG {'
    row learn decimal_types 'if op.kind != OP_REG || op.reg < GENERAL {' 'if op.kind != OP_REG || op.reg <= GENERAL {'
    row learn decimal_types 'if web = 0 {' 'if web != 0 {'
    row learn decimal_types 'if type[0] != 0 {' 'if type[0] = 0 {'
    row learn decimal_types 'if single = 1 {' 'if single != 1 {'
    row learn division_types 'if entry = 0 {' 'if entry != 0 {'
    row learn division_types 'if entry.instr != I_DIV && entry.instr != I_IDIV {' 'if entry.instr != I_IDIV {'
    row learn division_types 'if entry.instr != I_DIV && entry.instr != I_IDIV {' 'if entry.instr != I_DIV {'
    row learn division_types 'if entry.instr = I_IDIV {' 'if entry.instr != I_IDIV {'
    row learn division_types 'if insn.nops != 1 {' 'if insn.nops = 1 {'
    row learn left_type 'if web = 0 {' 'if web != 0 {'
    row learn left_type 'if type[0] != 0 || web.read = 0 {' 'if web.read = 0 {'
    row learn left_type 'if type[0] != 0 || web.read = 0 {' 'if type[0] != 0 {'
    row learn left_type 'if web.most != 0 {' 'if web.most = 0 {'
    row learn named_sign 'if found = first {' 'if found != first {'
    row learn named_sign 'if type[0] = '"'"'i'"'"' {' 'if type[0] != '"'"'i'"'"' {'
    row learn other_types 'if type[0] = 0 && (web.read != 0 || web.first < NOT_YET) {' 'if (web.read != 0 || web.first < NOT_YET) {'
    row learn other_types 'if type[0] = 0 && (web.read != 0 || web.first < NOT_YET) {' 'if type[0] = 0 {'
    row learn other_types 'if web.written != 0 {' 'if web.written = 0 {'
    row learn other_types 'if web.most != 0 {' 'if web.most = 0 {'
    row learn other_types 'if bits = 8 {' 'if bits != 8 {'
    row learn other_types 'if words[0] != 0 {' 'if words[0] = 0 {'
    row learn cut_reads 'if of = W_IMPLIED && entry.does != G_WIDE {' 'if entry.does != G_WIDE {'
    row learn cut_reads 'if of = W_IMPLIED && entry.does != G_WIDE {' 'if of = W_IMPLIED {'
    row learn cut_reads 'if of = W_ADDRESS && (entry.instr != I_LEA || insn.nops != 2) {' 'if (entry.instr != I_LEA || insn.nops != 2) {'
    row learn cut_reads 'if of = W_ADDRESS && (entry.instr != I_LEA || insn.nops != 2) {' 'if of = W_ADDRESS {'
    row learn cut_reads 'if of = W_OPERAND {' 'if of != W_OPERAND {'
    row learn cut_reads 'if is_narrow_test(insn1) = 1 {' 'if is_narrow_test(insn1) != 1 {'
    row learn cut_reads 'if width.of = of && width.reg < GENERAL && bits > 0 && (of != W_ADDRESS || bits = 32) {' 'if width.reg < GENERAL && bits > 0 && (of != W_ADDRESS || bits = 32) {'
    row learn cut_reads 'if width.of = of && width.reg < GENERAL && bits > 0 && (of != W_ADDRESS || bits = 32) {' 'if width.of = of && width.reg < GENERAL && (of != W_ADDRESS || bits = 32) {'
    row learn cut_results 'if entry.instr != I_DIV && entry.instr != I_IDIV {' 'if entry.instr != I_IDIV {'
    row learn cut_results 'if entry.instr != I_DIV && entry.instr != I_IDIV {' 'if entry.instr != I_DIV {'
    row learn cut_results 'if insn.nops != 1 {' 'if insn.nops = 1 {'
    row learn cut_results 'if web != 0 && web.read != 0 && web.pointer = 0 && web.bits != 0 && web.bits < bits {' 'if web != 0 && web.read != 0 && web.pointer = 0 && web.bits != 0 {'
    row learn cut_results 'if web != 0 && web.read != 0 && web.pointer = 0 && web.bits != 0 && web.bits < bits {' 'if web != 0 && web.read != 0 && web.pointer = 0 && web.bits != 0 && web.bits <= bits {'
    row learn cut_results 'if reg = DX {' 'if reg != DX {'
    row learn leaves_zeros 'if entry.instr = I_DIV {' 'if entry.instr != I_DIV {'
    row learn leaves_zeros 'if op.kind = OP_IMM && op.number < 0 {' 'if op.kind = OP_IMM {'
    row learn leaves_zeros 'if op.kind = OP_IMM && op.number < 0 {' 'if op.kind = OP_IMM && op.number <= 0 {'
    row learn leaves_zeros 'if entry.instr = I_MOV || entry.instr = I_LEA {' 'if entry.instr = I_LEA {'
    row learn leaves_zeros 'if entry.instr = I_MOV || entry.instr = I_LEA {' 'if entry.instr = I_MOV {'
    row learn leaves_zeros 'if entry.does = G_OTHER && entry.sign = ONLY_UNSIGNED {' 'if entry.does = G_OTHER {'
    row learn leaves_zeros 'if entry.instr = I_XOR && op.kind = OP_REG && op.reg = which {' 'if op.kind = OP_REG && op.reg = which {'
    row learn part_written 'if entry.does = G_CALL {' 'if entry.does != G_CALL {'
    row learn part_written 'if entry.instr = I_DIV || entry.instr = I_IDIV {' 'if entry.instr = I_DIV {'
    row learn part_written 'if last = 0 {' 'if last != 0 {'
    row learn part_written 'if last != 1 {' 'if last = 1 {'
    row learn part_written 'if bits <= 0 {' 'if bits > 0 {'
    row learn part_written 'if bits <= 0 {' 'if bits < 0 {'
    row learn part_written 'if divides = 0 {' 'if divides != 0 {'
    row learn part_written 'if web != 0 && web.read != 0 && web.pointer = 0 {' 'if web.read != 0 && web.pointer = 0 {'
    row learn part_written 'if web != 0 && web.read != 0 && web.pointer = 0 {' 'if web != 0 && web.pointer = 0 {'
    row learn part_written 'if bits = 32 || web.bits > read {' 'if web.bits > read {'
    row learn part_written 'if read > bits {' 'if read <= bits {'
    row learn part_written 'if read > bits {' 'if read >= bits {'
    row learn part_written 'if bits = 32 {' 'if bits != 32 {'
    row learn part_written 'if leaves_zeros(insn1, reg1) = 0 {' 'if leaves_zeros(insn1, reg1) != 0 {'
    row learn part_written 'if divides = 0 || reg = DX {' 'if divides = 0 || reg = AX {'
    row learn read_whole 'if web.whole_at > 0 && web.bits = 32 && type[0] = '"'"'i'"'"' {' 'if web.bits = 32 && type[0] = '"'"'i'"'"' {'
    row learn read_whole 'if web.whole_at > 0 && web.bits = 32 && type[0] = '"'"'i'"'"' {' 'if web.whole_at >= 0 && web.bits = 32 && type[0] = '"'"'i'"'"' {'
    row learn jump_sign 'if row >= JMP_JL && row <= JMP_JGE {' 'if row > JMP_JL && row <= JMP_JGE {'
    row learn scaled_size 'if bits < 4 || bits > 12 {' 'if bits > 12 {'
    row learn folds_address 'if op[1].reg != reg || op[1].bits != 64 {' 'if op[1].bits != 64 {'
    row learn only_index 'if op.scale != 1 || op.base < 0 || op.base >= GENERAL {' 'if op.base < 0 || op.base >= GENERAL {'
    row learn find_signs 'if sign >= 0 && op[0].kind = OP_REG && op[0].reg < GENERAL {' 'if sign > 0 && op[0].kind = OP_REG && op[0].reg < GENERAL {'
    row learn find_signs 'if sign >= 0 && left > 1 && op[1].kind = OP_REG && op[1].reg < GENERAL {' 'if sign >= 0 && left > 1 && op[1].reg < GENERAL {'
    row learn known_signs 'if type[0] = '"'"'i'"'"' {' 'if type[0] != '"'"'i'"'"' {'
    row learn named_sign 'if web.name != 0 && type[0] != 0 && web.pointer = 0 {' 'if type[0] != 0 && web.pointer = 0 {'
    row learn part_written 'if entry.instr = I_DIV || entry.instr = I_IDIV {' 'if entry.instr = I_IDIV {'
    row learn learn_types 'call known_signs(work)' ''
    row learn decimal_types 'if entry.instr = I_CVTSI2SS { mov 1, single }' ''
    row learn same_kind 'mov place, first.joined_to' 'mov place, other.joined_to'
    row learn give_type 'mov yes, its.pointer' 'mov 0, its.pointer'
    row learn learn_types 'call fold_indexes(work)' ''
    row learn learn_types 'call join_kinds(work)' ''
    row learn learn_types 'call find_signs(work)' ''
    row learn learn_types 'call follow_pointers(work)' ''
    row learn learn_types 'call decimal_types(work)' ''
    row learn learn_types 'call division_types(work)' ''
    row learn learn_types 'if cut_reads(work, which, W_OPERAND) = 0 { return 0 }' 'mov 1, which'
    row learn learn_types 'if cut_results(work, which) = 0 { return 0 }' 'mov 1, which'
    row learn learn_types 'if cut_reads(work, which, W_ADDRESS) = 0 { return 0 }' 'mov 1, which'
    row learn learn_types 'if cut_reads(work, which, W_IMPLIED) = 0 { return 0 }' 'mov 1, which'
    row learn learn_types 'if part_written(work, which) = 0 { return 0 }' 'mov 1, which'
    row learn learn_types 'mov read_whole(work), which' 'mov 1, which'
    row learn named_types 'mov 0, web.sign' 'mov -1, web.sign'
    row learn named_types 'mov ctype, web.ctype' 'mov 0, web.ctype'
    row learn named_types 'mov made, web.note' 'mov 0, web.note'
    row learn fold_indexes 'mov place, made.scaled_of' 'mov place, index.scaled_of'
    row learn fold_indexes 'mov i, made.scaled_at' 'mov 0, made.scaled_at'
    row learn fold_indexes 'mov FOLDED, all[i + 1]' 'mov FOLDED, all[i]'
    row learn folds_address 'mov place, web.lea_of' 'mov 1, web.lea_of'
    row learn only_index 'add 2, after' 'add 0, after'
    row learn only_index 'mov 1, any' 'mov 0, any'
    row learn only_index 'return any' 'return 1'
    row learn join_kinds 'mov op[0].base, reg' 'mov op[1].reg, reg'
    row learn is_narrow_test 'dec bits' 'add 0, bits'
    row learn find_signs 'call read_sign(work, which, reg, 0)' 'call read_sign(work, which, reg, 1)'
    row learn find_signs 'call read_sign(work, which, AX, its)' 'call read_sign(work, which, DX, its)'
    row learn find_signs 'call made_sign(work, which, AX, its)' 'call made_sign(work, which, DX, its)'
    row learn find_signs 'call made_sign(work, which, DX, its)' 'call made_sign(work, which, AX, its)'
    row learn find_signs 'dec left' 'mov 0, left'
    row learn result_type 'mov 0, to.sign' 'mov -1, to.sign'
    row learn follow_pointers 'cmp ROUNDS, round' 'cmp 3, round'
    row learn follow_pointers 'cmp ROUNDS, round' 'cmp 5, round'
    row learn follow_pointers 'mov op.index, reg' 'mov op.base, reg'
    row learn division_types 'call left_type(work, which, bits, its, AX)' ''
    row learn division_types 'call left_type(work, which, bits, its, DX)' ''
    row learn learn_types 'call multiple_types(work)' ''
    row learn given_by 'if same_block(work, which, other) = 0 { break }' 'if k < 0 { break }'
    row learn value_from 'if found < 0 { return }' 'if found < 0 || found = 0 { return }'
    row learn value_from 'if less = 0 { return }' 'if less = -99 { return }'
    row learn value_from 'if high.kind != Q_NUMBER || other.kind = Q_NUMBER { return }' 'if high.kind != Q_NUMBER { mov 0x4924924924924925, high.factor }'
    row learn value_from 'if op.kind != OP_MEM || op.symbol != 0 || op.offset != 0 || op.scale > 1 { return }' 'if op.kind != OP_MEM || op.symbol != 0 || op.scale > 1 { return }'
    row learn value_from 'if op.kind != OP_MEM || op.symbol != 0 || op.offset != 0 || op.scale > 1 { return }' 'if op.kind != OP_MEM || op.symbol != 0 || op.offset != 0 { return }'
    row learn value_from 'if nops = 2 { mov op.number, number }' ''
    row learn value_from 'if number = 63 {' 'if number >= 62 {'
    row learn value_from 'if high.kind != Q_HIGH || high.shift != 0 || number <= 0 || number > 63 { return }' 'if high.kind != Q_HIGH || number <= 0 || number > 63 { return }'
    row learn value_from 'mov high.added, its' 'mov 0, its'
    row learn value_from 'if high.kind != Q_HIGH || other.kind != Q_SIGN { return }' 'if high.kind != Q_HIGH && high.kind != Q_SIGN { return }'
    row learn value_from 'if its != high.of { return }' ''
    row learn value_from 'if high.added != given as i64 { return }' ''
    row learn value_from 'if high.added != given as i64 { return }' 'if high.added != 0 { return }'
    row learn value_from 'if high.kind != Q_HIGH || high.added != 0 || high.shift != 0 { return }' 'if high.kind != Q_HIGH || high.shift != 0 { return }'
    row learn value_from 'if high.kind != Q_HIGH || high.added != 0 || high.shift != 0 { return }' 'if high.kind != Q_HIGH || high.added != 0 { return }'
    row learn only_multiple 'if k = shifted0 || k = taken0 { continue }' 'if k = shifted0 || k >= taken0 { continue }'
    row learn only_multiple 'if other = its && k != copy0 { break }' ''
    row learn only_multiple 'if other = its && k != copy0 { break }' 'if other = its { break }'
    row learn only_multiple 'if instr != I_MOV && instr != I_ADD && instr != I_SUB { break }' ''
    row learn only_multiple 'if instr != I_MOV && instr != I_ADD && instr != I_SUB { break }' 'if instr != I_ADD && instr != I_SUB { break }'
    row learn only_multiple 'if instr != I_MOV && instr != I_ADD && instr != I_SUB { break }' 'if instr != I_MOV && instr != I_SUB { break }'
    row learn only_multiple 'if instr != I_MOV && instr != I_ADD && instr != I_SUB { break }' 'if instr != I_MOV && instr != I_ADD { break }'
    row learn only_multiple 'lea op[1], one' 'lea op[0], one'
    row learn multiple_types 'if entry.instr != I_SUB { continue }' 'if entry.instr != I_SUB && entry.instr != I_ADD { continue }'
    row learn multiple_types 'if op.kind != OP_MEM || op.symbol != 0 || op.offset != 0 { continue }' 'if op.kind != OP_MEM || op.symbol != 0 { continue }'
    row learn multiple_types 'if op.base >= 0 { continue }' ''
    row learn multiple_types 'if op.scale = 2 { mov 1, k }' ''
    row learn multiple_types 'if op.scale = 4 { mov 2, k }' ''
    row learn multiple_types 'if op.scale = 8 { mov 3, k }' ''
    row learn multiple_types 'mov 1, k               # gcc' 'mov 0, k               # gcc'
    row learn multiple_types 'if op.kind != OP_IMM { continue }' 'if op.kind != OP_IMM { mov 3, op.number }'
    row learn multiple_types 'if k < 1 || k > 62 { continue }' 'if k > 62 { continue }'
    row learn multiple_types 'if number != taken_of.id { continue }' ''
    row learn multiple_types 'if most > taken_of.divisor { continue }' ''
    row learn multiple_types 'if most > taken_of.divisor { continue }' 'if most >= taken_of.divisor { continue }'
    row learn multiple_types 'if web.name != 0 || type[0] != 0 || web.pointer != 0 || web.param != 0 { continue }' ''
    row learn multiple_types 'if only_multiple(work, to, its, shift1, taken) = 0 { continue }' ''
    row learn multiple_types 'mov 0, web.sign' ''
    row learn value_from 'if its != other.id { return }' ''
    row learn value_from 'mov 1, number' 'mov 0, number'
    row learn left_type 'mov its, web.sign' 'mov 0, web.sign'
    row learn named_sign 'mov -1, sign' 'mov 0, sign'
    row learn other_types 'mov 64, bits' 'mov 32, bits'
    row learn other_types 'mov web.written, bits' 'mov 64, bits'
    row learn other_types 'mov web.most, bits' 'mov web.least, bits'
    row learn other_types 'mov sign, web.sign' ''
    row learn other_types 'mov 1, sign' 'mov 0, sign'
    row learn cut_results 'cmp DX, reg' 'cmp AX, reg'
    row learn cut_results 'mov AX, reg' 'mov DX, reg'
    row learn cut_results 'lea remainder, three' 'lea quotient, three'
    row learn part_written 'mov web.bits, read' 'mov bits, read'
    row learn operand_widths 'call add_width(to, which, bits, W_OPERAND)' 'call add_width(to, which, bits, W_IMPLIED)'
    row learn jump_sign 'if row >= JMP_JL && row <= JMP_JGE { mov 1, sign }' 'if row >= JMP_JL && row <= JMP_JGE { mov 0, sign }'
    # the names of the values
    row learn name_taken 'if web != own && its[0] != 0 {' 'if web != own {'
    row 152:learn name_taken 'if web != own && its[0] != 0 {' 'if web = own && its[0] != 0 {'
    row learn name_taken 'if found != 0 {' 'if found != 0 && its[0] = 0 {'
    row learn name_taken 'lea high_u64, wanted' 'lea high_i64, wanted'
    row learn name_taken 'lea high_i64, wanted' 'lea high_u64, wanted'
    row learn numbered 'mov joined(first, digits, "", "", ""), made' 'mov joined(digits, first, "", "", ""), made'
    row learn first_word 'if its[many] = 0 || its[many] = '"'"' '"'"' { break }' 'if its[many] = 0 { break }'
    row learn why_here 'if entry.instr = I_DIV || entry.instr = I_IDIV {' 'if entry.instr = I_IDIV {'
    row learn why_here 'mov web_read(work, which, AX), other' 'mov web_read(work, which, DX), other'
    row learn why_here 'if other = its { mov 1, through }' 'if other = its { mov 0, through }'
    row learn why_here 'inc calls' 'mov 1, calls'
    row learn why_here 'if entry.does != G_WIDE { continue }' 'if entry.does != G_SET { continue }'
    row learn why_here 'and KEPT, mask' 'and LOST, mask'
    row learn why_here 'if calls > 1 {' 'if calls > 2 {'
    row learn why_here 'if op.kind = OP_REG && (op.reg = AX || op.reg = DX) {' 'if op.kind = OP_REG && op.reg = AX {'
    row learn why_here 'if op.kind = OP_REG && (op.reg = AX || op.reg = DX) {' 'if op.kind = OP_REG && op.reg = DX {'
    row learn naming_key 'if web.param != 0 {' 'if web.param > 1 {'
    row learn name_order 'if key < least {' 'if key <= least {'
    row learn name_order 'mov key, least' 'mov least, key'
    row learn name_web 'if number > 2 && its.note = 0 {' 'if number > 2 {'
    row learn name_web 'if number > 2 && its.note = 0 {' 'if its.note = 0 {'
    row learn name_web 'if found != 0 { mov 1, taken }' 'if found != 0 { mov 0, taken }'
    row learn learn_names 'if (web.read = 0 && web.param = 0) || web.scaled_of > 0 { continue }' 'if web.read = 0 || web.scaled_of > 0 { continue }'
    row learn learn_names 'if (web.read = 0 && web.param = 0) || web.scaled_of > 0 { continue }' 'if web.read = 0 && web.param = 0 { continue }'
    row learn learn_names 'inc unnamed' 'add 2, unnamed'
    # what folds into the line of another instruction
    row learn is_move 'if entry.instr != I_MOV {' 'if entry.instr = I_MOV {'
    row learn is_move 'xor 1, yes' 'mov 1, yes'
    row learn begins_as 'add instr, all' 'add 0, all'
    row learn read_elsewhere 'if j = but { continue }' 'if j > but { continue }'
    row learn read_elsewhere 'if after = but && entry.does = G_IMPLIED {' 'if after = but && entry.does = G_CALL {'
    row learn read_elsewhere 'if other != its { continue }' 'if other = 0 { continue }'
    row learn read_elsewhere 'if mask = 0 { continue }' 'if mask = 1 { continue }'
    row learn same_block 'if yes = blocks[another] { mov 1, yes } else { mov 0, yes }' 'mov 1, yes'
    row learn fills_argument 'if its.counted_at = i {' 'if its.counted_at = -2 {'
    row learn fills_argument 'cmp its.nargs, k' 'cmp 1, k'
    row learn fold_arguments 'if all[j] != 0 { continue }' ''
    row learn fold_arguments 'if fills_argument(work, which, other, reg) = 0 { break }' 'if fills_argument(work, which, other, reg) = 0 { continue }'
    row learn fold_arguments 'if read_elsewhere(work, made, other) = 1 { break }' 'if read_elsewhere(work, made, other) = 2 { break }'
    row learn fold_result 'if op[0].kind != OP_REG || op[0].reg != AX || op[0].bits != 64 { return }' 'if op[0].kind != OP_REG || op[0].reg != AX { return }'
    row learn fold_result 'if op[0].kind != OP_REG || op[0].reg != AX || op[0].bits != 64 { return }' 'if op[0].kind != OP_REG || op[0].bits != 64 { return }'
    row learn fold_result 'if read_elsewhere(work, value, other) = 1 { return }' 'if read_elsewhere(work, value, other) = 2 { return }'
    row learn fold_result 'mov TAKEN, other' 'mov SAID, other'
    row learn fold_wide 'if read_elsewhere(work, value, other) = 1 { continue }' 'if read_elsewhere(work, value, other) = 0 { continue }'
    row learn fold_wide 'if all[j] != 0 || reg0 = AX { return }' 'if all[j] != 0 || reg0 != AX { return }'
    row learn fold_wide 'if op[0].kind != OP_REG || op[0].reg >= GENERAL || op[0].bits != 64 { return }' 'if op[0].kind != OP_REG || op[0].bits != 32 { return }'
    row learn fold_wide 'if read_elsewhere(work, value, other) = 1 { return }' 'if read_elsewhere(work, value, other) = 0 { return }'
    row learn fold_zero 'if op[0].number != 0 { return }' 'if op[0].number = 0 { return }'
    row learn fold_zero 'if read_elsewhere(work, value, other) = 1 { return }' 'if read_elsewhere(work, value, other) = 0 { return }'
    row learn fold_zero 'if op[0].kind != OP_REG || op[0].reg != DX { return }' 'if op[0].kind != OP_REG || op[0].reg = DX { return }'
    row learn learn_folds 'if which < work.ninsns {' 'if which > work.ninsns {'
    row learn learn_folds 'if same_text(words, "cltd") = 0 { continue }' 'continue'
    # the shape and the text: what jp10 learn writes of a function
    row learn learn_struct 'if place >= 0 && place < nctypes {' 'if place >= 0 {'
    row learn refuse 'if work.refused = 0 {' 'if work.refused != 0 {'
    row learn same_text 'if one = 0 || another = 0 {' 'if another = 0 {'
    row learn same_text 'if order = 0 {' 'if order != 0 {'
    row learn starts 'if letter = 0 {' 'if letter != 0 {'
    row learn bit_of 'if reg >= 0 && reg < LEARN_REGS {' 'if reg < LEARN_REGS {'
    row learn goes_to 'if way = 0 {' 'if way != 0 {'
    row learn is_taken 'if name = 0 {' 'if name != 0 {'
    row learn result_place 'if type = 0 {' 'if type != 0 {'
    row learn result_place 'if yes = 1 {' 'if yes != 1 {'
    row learn trimmed 'if letter != '"'"' '"'"' && letter != '"'"'\t'"'"' {' 'if letter != '"'"'\t'"'"' {'
    row learn place_of 'if starts(here, word) = 1 {' 'if starts(here, word) != 1 {'
    row learn place_of 'if from[i] = 0 {' 'if from[i] != 0 {'
    row learn read_decls 'if status != 0 {' 'if status = 0 {'
    row learn read_decls 'if next[0] = 0 || next[0] = '"'"'\n'"'"' {' 'if next[0] = 0 {'
    row learn find_cdecl 'if decls_read = 0 {' 'if decls_read != 0 {'
    row learn find_cdecl 'if same_text(words, wanted) = 1 {' 'if same_text(words, wanted) != 1 {'
    row 152:learn find_work 'if same_text(words, wanted) = 1 {' 'if same_text(words, wanted) != 1 {'
    row learn on_stack_pointer 'if entry.instr != row {' 'if entry.instr = row {'
    row learn on_stack_pointer 'if op[1].kind = OP_REG && op[1].reg = SP {' 'if op[1].kind = OP_REG {'
    row learn add_from 'if next < 0 {' 'if next <= 0 {'
    row learn regs_of 'if op.kind = OP_REG {' 'if op.kind != OP_REG {'
    row learn regs_of 'if op.kind != OP_MEM {' 'if op.kind = OP_MEM {'
    row learn word_letter 'if (letter >= '"'"'a'"'"' && letter <= '"'"'z'"'"') || (letter >= '"'"'A'"'"' && letter <= '"'"'Z'"'"') || (letter >= '"'"'0'"'"' && letter <= '"'"'9'"'"') || letter = '"'"'_'"'"' {' 'if (letter >= '"'"'a'"'"' && letter <= '"'"'z'"'"') || (letter >= '"'"'0'"'"' && letter <= '"'"'9'"'"') || letter = '"'"'_'"'"' {'
    row learn var_of 'if place < func.nparams {' 'if place <= func.nparams {'
    row learn follow_values 'if next >= 0 {' 'if next > 0 {'
    row learn learn_works 'if func.defined != 0 {' 'if func.defined = 0 {'
    row learn learn_values 'if prologue(work) = 0 {' 'if prologue(work) != 0 {'
    row learn learn_values 'if reads_of(work, which) = 0 {' 'if reads_of(work, which) != 0 {'
    row learn say_note 'if note != 0 {' 'if note = 0 {'
    row learn say_note 'if length = 0 {' 'if length != 0 {'
    row learn line_insn 'if many < LINE_INSNS {' 'if many <= LINE_INSNS {'
    row learn insn_line 'if steps != 0 {' 'if steps = 0 {'
    row learn word_text 'if word = 0 {' 'if word != 0 {'
    row learn hex_text 'if digit > '"'"'9'"'"' {' 'if digit >= '"'"'9'"'"' {'
    row learn typed_number 'if sign != 0 {' 'if sign = 0 {'
    row learn typed_number 'if sign = 0 && value > 0xFFFFFFFF {' 'if sign = 0 {'
    row learn const_text 'if letter = 0 {' 'if letter != 0 {'
    row learn const_text 'if letter = '"'"'\r'"'"' {' 'if letter != '"'"'\r'"'"' {'
    row learn field_place 'if bare.kind = LT_ARRAY || bare.kind = LT_STRUCT {' 'if bare.kind = LT_STRUCT {'
    row learn field_place 'if many != 0 && count != many {' 'if many != 0 {'
    row learn memory_text 'if base.pointer = 0 {' 'if base.pointer != 0 {'
    row learn memory_text 'if left != 0 {' 'if left = 0 {'
    row learn memory_text 'if item != 0 {' 'if item = 0 {'
    row learn operand_text 'if from.symbol != 0 {' 'if from.symbol = 0 {'
    row learn operand_text 'if from.kind = OP_MEM {' 'if from.kind != OP_MEM {'
    row learn jump_row 'if same_text(first, word) = 1 {' 'if same_text(first, word) != 1 {'
    row learn opposite_of 'if row != NO_JUMP {' 'if row = NO_JUMP {'
    row learn bits_tested 'if op[1].reg != mask0 {' 'if op[1].reg = mask0 {'
    row learn bits_tested '} else if op[1].reg = mask0 && op[0].kind = OP_IMM && op[0].number = 1 {' '} else if op[1].reg = mask0 && op[0].kind = OP_IMM {'
    row learn bit_list 'if made0 = 0 {' 'if made0 != 0 {'
    row learn bit_list 'if made = 0 {' 'if made != 0 {'
    row learn flags_known 'if its >= 0 && its = work.jp10_flags {' 'if its = work.jp10_flags {'
    row learn jump_words 'if rel[0] = 0 {' 'if rel[0] != 0 {'
    row learn jump_words 'if instr0 = I_TEST && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if instr0 = I_TEST && op[1].kind = OP_REG {'
    row learn jump_words 'if equal = 1 {' 'if equal != 1 {'
    row learn compares_decimals 'if yes = 0 {' 'if yes != 0 {'
    row learn cast_sign 'if letter != '"'"'i'"'"' && letter != '"'"'u'"'"' && letter != '"'"'f'"'"' {' 'if letter != '"'"'i'"'"' && letter != '"'"'f'"'"' {'
    row learn cast_sign 'if letter = other {' 'if letter != other {'
    row learn cast_type 'if from = 0 || into = 0 {' 'if from = 0 {'
    row learn cast_type 'if yes = 0 {' 'if yes != 0 {'
    row learn widen_text 'if yes = 1 {' 'if yes != 1 {'
    row learn widen_text 'if from[0] != '"'"'i'"'"' {' 'if from[0] = '"'"'i'"'"' {'
    row learn bits_widened 'if its[4] = '"'"'b'"'"' {' 'if its[4] != '"'"'b'"'"' {'
    row learn bits_widened 'if its[4] = '"'"'l'"'"' {' 'if its[4] != '"'"'l'"'"' {'
    row 152:learn extra_name 'if yes = 0 {' 'if yes != 0 {'
    row learn take_over 'if was = now {' 'if was != now {'
    row learn read_after 'if next >= 0 {' 'if next > 0 {'
    row learn to_decimal 'if made = 0 {' 'if made != 0 {'
    row learn to_decimal 'if found = 0 {' 'if found != 0 {'
    row learn write_decimal 'if entry.does = G_ZERO {' 'if entry.does != G_ZERO {'
    row learn write_decimal 'if both = S_BOTH {' 'if both != S_BOTH {'
    row learn write_decimal 'if third[0] = '"'"'c'"'"' {' 'if third[0] != '"'"'c'"'"' {'
    row learn power_over 'if high != 0 || rest >= number {' 'if high != 0 {'
    row learn power_over 'if digits = 0 {' 'if digits != 0 {'
    row learn divided_by 'if its = 0 {' 'if its != 0 {'
    row learn divided_by 'if part <= 0 || part > 63 {' 'if part > 63 {'
    row learn argument_text 'if same_text(first, "call") = 1 {' 'if same_text(first, "call") != 1 {'
    row learn argument_text 'if skips[j] = SAID && op[1].kind = OP_REG && op[1].reg = reg0 {' 'if skips[j] = SAID && op[1].kind = OP_REG {'
    row learn write_call 'if words = 0 {' 'if words != 0 {'
    row learn write_call 'if keeps != 0 {' 'if keeps = 0 {'
    row learn write_call 'if call0.to = 0 {' 'if call0.to != 0 {'
    row learn may_be_wide 'if op.bits != 64 {' 'if op.bits = 64 {'
    row learn may_be_wide 'if same_text(first, "wide") = 1 {' 'if same_text(first, "wide") != 1 {'
    row learn wide_number 'if op[1].reg = reg0 && found0 < 0 {' 'if found0 < 0 {'
    row learn wide_number 'if sign0 = 1 && number < 0 {' 'if sign0 = 1 {'
    row learn write_wide 'if entry.instr = I_IMUL {' 'if entry.instr != I_IMUL {'
    row learn write_wide 'if same_block(work, which, other) = 0 {' 'if same_block(work, which, other) != 0 {'
    row learn write_wide 'if number = 1 {' 'if number != 1 {'
    row learn say_divisor 'if insn.nops != 2 {' 'if insn.nops = 2 {'
    row learn say_divisor 'if insn.nops = 2 {' 'if insn.nops != 2 {'
    row learn write_sums 'if op.index >= 0 {' 'if op.index > 0 {'
    row learn write_sums 'if index = 0 {' 'if index != 0 {'
    row learn write_sums 'if index_in = 0 {' 'if index_in != 0 {'
    row learn say_name 'if first != 0 {' 'if first = 0 {'
    row learn say_name 'if find_words(first, second) != 0 {' 'if find_words(first, second) = 0 {'
    row learn write_return 'if which > 0 {' 'if which >= 0 {'
    row learn write_return 'if read_elsewhere(work, web, other) = 0 {' 'if read_elsewhere(work, web, other) != 0 {'
    row learn write_return 'if many = size {' 'if many != size {'
    row learn return_moved 'if was != 0 {' 'if was = 0 {'
    row learn return_moved 'if many > want {' 'if many >= want {'
    row learn return_moved 'if signs = 1 || first[3] = '"'"'z'"'"' {' 'if signs = 1 {'
    row learn write_set 'if place.kind != OP_REG {' 'if place.kind = OP_REG {'
    row learn write_set 'if compares_decimals(first) = 1 {' 'if compares_decimals(first) != 1 {'
    row learn write_set 'if words = 0 {' 'if words != 0 {'
    row learn take_back 'if k < 0 {' 'if k <= 0 {'
    row learn take_back 'if line.insns[0] = i {' 'if line.insns[0] != i {'
    row learn write_division 'if left.read != 0 {' 'if left.read = 0 {'
    row learn write_division 'if place[0].kind = OP_REG && place[0].reg = DX && place[1].kind = OP_MEM {' 'if place[0].kind = OP_REG && place[0].reg = DX {'
    row learn write_division 'if first[0] != '"'"'c'"'"' {' 'if first[0] = '"'"'c'"'"' {'
    row learn write_address 'if base != 0 {' 'if base = 0 {'
    row learn write_address 'if op.scale = items && op.offset = 0 {' 'if op.offset = 0 {'
    row learn write_move 'if out.read = 0 && out.param = 0 {' 'if out.param = 0 {'
    row learn write_move 'if was != 0 && many > out.bits && op.kind != OP_MEM {' 'if was != 0 && op.kind != OP_MEM {'
    row learn write_move 'if was != 0 && (signs = 1 || first[3] = '"'"'z'"'"') && (many = out.bits || op.kind = OP_MEM) {' 'if was != 0 && (many = out.bits || op.kind = OP_MEM) {'
    row learn write_compare 'if yes = 1 && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if op[0].kind = OP_REG && op[1].kind = OP_REG {'
    row learn write_compare 'if is_narrow_test(here) = 1 && type_right != 0 {' 'if type_right != 0 {'
    row learn write_compare 'if many > op[1].bits {' 'if many >= op[1].bits {'
    row learn write_shift 'if instr0 = I_ROL || instr0 = I_ROR {' 'if instr0 = I_ROR {'
    row learn write_shift 'if instr0 = I_SAR && first[0] = '"'"'u'"'"' {' 'if first[0] = '"'"'u'"'"' {'
    row learn write_step 'if insn.nops = 1 {' 'if insn.nops != 1 {'
    row learn write_step 'if out != 0 && op.kind = OP_REG {' 'if op.kind = OP_REG {'
    row learn write_step 'if instr0 = I_SUB && first != 0 && type0 != 0 {' 'if first != 0 && type0 != 0 {'
    row learn write_insn 'if does0 = G_WIDE {' 'if does0 != G_WIDE {'
    row learn write_insn 'if instr0 = I_XOR && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if instr0 = I_XOR && op[1].kind = OP_REG {'
    row learn write_insn 'if instr0 = I_ADD || instr0 = I_SUB || instr0 = I_AND || instr0 = I_OR || instr0 = I_XOR || instr0 = I_IMUL {' 'if instr0 = I_ADD || instr0 = I_AND || instr0 = I_OR || instr0 = I_XOR || instr0 = I_IMUL {'
    row learn is_test_jump 'if first[0] != '"'"'j'"'"' {' 'if first[0] = '"'"'j'"'"' {'
    row learn needs_jp 'if yes = 0 {' 'if yes != 0 {'
    row learn needs_jp 'if row = JMP_JB || row = JMP_JBE || row = JMP_JE || row = JMP_JZ {' 'if row = JMP_JB || row = JMP_JBE || row = JMP_JZ {'
    row learn small_block 'if block.ends = ENDS_JUMP {' 'if block.ends != ENDS_JUMP {'
    row learn small_block 'if many <= 1 {' 'if many < 1 {'
    row learn leaves_loop 'if k < 0 {' 'if k <= 0 {'
    row learn leaves_loop 'if loop0.after = b0 {' 'if loop0.after != b0 {'
    row learn loop_word 'if loop0.name = 0 {' 'if loop0.name != 0 {'
    row learn loop_word 'if number = 0 {' 'if number != 0 {'
    row learn starts_loop 'if loop0.head = b0 {' 'if loop0.head != b0 {'
    row learn starts_loop 'if open0 = 0 {' 'if open0 != 0 {'
    row learn meeting 'if body[next] = 0 {' 'if body[next] != 0 {'
    row learn meeting 'if block.ends = ENDS_RETURN {' 'if block.ends != ENDS_RETURN {'
    row learn write_chain 'if write_insn(work, which, other) = 0 {' 'if write_insn(work, which, other) != 0 {'
    row learn write_chain 'if block.ends = ENDS_RETURN {' 'if block.ends != ENDS_RETURN {'
    row learn open_test 'if words = 0 {' 'if words != 0 {'
    row learn open_test 'if how0 = T_TO_IT || how0 = T_JP + T_TO_IT {' 'if how0 = T_JP + T_TO_IT {'
    row learn say_if 'if line.insns[0] != its {' 'if line.insns[0] = its {'
    row learn say_if 'if type_right[0] = '"'"'i'"'"' && sign0 = 0 {' 'if type_right[0] = '"'"'i'"'"' {'
    row learn say_if 'if answer = 0 {' 'if answer != 0 {'
    row learn write_loop 'if which > opened && last.kind = L_JBREAK && last.indent = inner && loop0.name = 0 {' 'if which > opened && last.indent = inner && loop0.name = 0 {'
    row learn write_loop 'if loop0.name != 0 {' 'if loop0.name = 0 {'
    row learn write_seq 'if out != 0 || falls != 0 {' 'if falls != 0 {'
    row learn write_seq 'if answer = NO_JUMP {' 'if answer != NO_JUMP {'
    row learn write_seq 'if chain = 0 {' 'if chain != 0 {'
    row learn learn_lines 'if work.npushed > 0 {' 'if work.npushed >= 0 {'
    row learn learn_lines 'if work.has_result = 0 && place > 0 {' 'if place > 0 {'
    row learn put_words 'if status != 0 {' 'if status = 0 {'
    row learn put_row 'if code0[0] != 0 {' 'if code0[0] = 0 {'
    row learn put_row 'if wide >= 40 {' 'if wide > 40 {'
    row learn register_list 'if status != 0 {' 'if status = 0 {'
    row learn register_list 'if text0.length > 0 {' 'if text0.length >= 0 {'
    row learn reg_word 'if reg < GENERAL {' 'if reg <= GENERAL {'
    row learn goes_on 'if letter >= '"'"'A'"'"' && letter <= '"'"'Z'"'"' {' 'if letter <= '"'"'Z'"'"' {'
    row learn goes_on 'if letter = '"'"'_'"'"' {' 'if letter != '"'"'_'"'"' {'
    row learn name_written 'if place = 0 {' 'if place != 0 {'
    row learn name_written 'if joins = 0 {' 'if joins != 0 {'
    row learn written_set 'if insn0.nops = 1 {' 'if insn0.nops != 1 {'
    row learn written_set 'if same_block(work, which, other) = 0 {' 'if same_block(work, which, other) != 0 {'
    row learn source_line 'if from[0] = '"'"' '"'"' {' 'if from[0] != '"'"' '"'"' {'
    row learn source_line 'if size = 0 {' 'if size != 0 {'
    row learn line_comment 'if seen[number] != 0 {' 'if seen[number] = 0 {'
    row learn line_comment 'if second != 0 {' 'if second = 0 {'
    row learn declaring_line 'if seen[number] = 0 {' 'if seen[number] != 0 {'
    row learn declaring_line 'if text1 != 0 {' 'if text1 = 0 {'
    row learn join_short 'if inner.indent != deep {' 'if inner.indent = deep {'
    row learn join_short 'if first[0] = 0 {' 'if first[0] != 0 {'
    row learn put_regs 'if first[0] = 0 {' 'if first[0] != 0 {'
    row learn put_regs 'if yes != 0 {' 'if yes = 0 {'
    row learn put_preserve 'if work.npushed = 0 {' 'if work.npushed != 0 {'
    row learn declare 'if param != k {' 'if param = k {'
    row learn declare 'if work.changed != 0 {' 'if work.changed = 0 {'
    row learn learn_text 'if found != 0 {' 'if found = 0 {'
    row learn learn_text 'if work.npushed > 0 {' 'if work.npushed >= 0 {'
    row learn say_note '} else if length < MOST_NOTE - 3 {' '} else if length <= MOST_NOTE - 3 {'
    row learn field_place 'if bare.kind = LT_ARRAY || bare.kind = LT_STRUCT {' 'if bare.kind = LT_ARRAY {'
    row learn say_divisor 'if op[1].reg = reg0 && op[0].kind = OP_IMM && this_factor != 0 {' 'if op[1].reg = reg0 && op[0].kind = OP_IMM && have = 0 {'
    row learn say_divisor 'if op[1].reg = AX && op[0].kind = OP_REG && this_name != 0 {' 'if op[1].reg = AX && op[0].kind = OP_REG && name = 0 {'
    row learn bits_tested 'if op[1].reg = CX && op[0].kind = OP_REG && said = 0 {' 'if op[0].kind = OP_REG && said = 0 {'
    row learn write_decimal 'if op[0].kind = OP_REG {' 'if op[0].kind != OP_REG {'
    row learn source_line 'if size = 1 && (from[0] = '"'"'{'"'"' || from[0] = '"'"'}'"'"') {' 'if size = 1 {'
    row learn write_step 'if out.lea_of > 0 && other = FOLDED && size = FOLDED {' 'if other = FOLDED && size = FOLDED {'
    row learn write_step 'if out.lea_of > 0 && other = FOLDED && size = FOLDED {' 'if out.lea_of > 0 && size = FOLDED {'
    row learn write_compare 'if type_right[0] = '"'"'u'"'"' && sign0 = 1 {' 'if sign0 = 1 {'
    row learn source_line 'if number < 1 || number > file0.nlines {' 'if number < 1 {'
    row learn widen_text 'if many >= wide {' 'if many > wide {'
    row learn write_address 'if op.scale = items && op.offset = 0 {' 'if op.scale = items {'
    row learn widen_text 'if many != 32 {' 'if many = 32 {'
    row learn jump_words 'if instr0 = I_TEST && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if op[0].kind = OP_REG && op[1].kind = OP_REG {'
    row learn jump_words 'if instr0 = I_TEST && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if instr0 = I_TEST && op[0].kind = OP_REG {'
    row learn cast_type 'if bare[0] = '"'"'*'"'"' && bare2[0] = '"'"'*'"'"' && (into[0] = '"'"'r'"'"' || from[0] != '"'"'r'"'"') {' 'if bare2[0] = '"'"'*'"'"' && (into[0] = '"'"'r'"'"' || from[0] != '"'"'r'"'"') {'
    row learn write_set 'if row = JMP_JB || row = JMP_JBE || row = JMP_JE {' 'if row = JMP_JB || row = JMP_JBE {'
    row learn write_compare 'if sign0 >= 0 {' 'if sign0 > 0 {'
    row learn write_compare 'if yes = 1 && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if yes = 1 && op[1].kind = OP_REG {'
    row learn widen_text 'if yes = 0 {' 'if yes != 0 {'
    row learn say_divisor 'if op[1].kind = OP_REG && op[1].reg = DX && op[0].kind = OP_IMM {' 'if op[1].kind = OP_REG && op[1].reg = DX {'
    row learn write_return 'if (first[0] = '"'"'i'"'"' || first[0] = '"'"'u'"'"') && (second[0] = '"'"'i'"'"' || second[0] = '"'"'u'"'"') {' 'if first[0] = '"'"'i'"'"' || first[0] = '"'"'u'"'"' {'
    row learn return_moved 'if signs = 1 && was[0] = '"'"'i'"'"' && second[0] = '"'"'u'"'"' && many < want {' 'if signs = 1 && second[0] = '"'"'u'"'"' && many < want {'
    row learn return_moved 'if signs = 1 && was[0] = '"'"'i'"'"' && second[0] = '"'"'u'"'"' && many < want {' 'if signs = 1 && was[0] = '"'"'i'"'"' && second[0] = '"'"'u'"'"' {'
    row learn write_move 'if was != 0 && signs = 1 && was[0] = '"'"'i'"'"' && first[0] = '"'"'u'"'"' && many < out.bits {' 'if was != 0 && signs = 1 && was[0] = '"'"'i'"'"' && first[0] = '"'"'u'"'"' {'
    row learn same_text 'if one = 0 || another = 0 {' 'if one = 0 {'
    row learn memory_text 'if from.symbol != 0 || from.base = RIP {' 'if from.base = RIP {'
    row learn bits_tested 'if op[1].reg = CX && op[0].kind = OP_REG && said = 0 {' 'if op[1].reg = CX && op[0].kind = OP_REG {'
    row learn jump_words 'if op[1].kind = OP_REG && op[1].reg < GENERAL {' 'if op[1].reg < GENERAL {'
    row learn may_be_wide 'if other0 = 0 {' 'if other0 != 0 {'
    row learn write_division 'if words[0] != '"'"'_'"'"' || words[1] != 0 {' 'if words[1] != 0 {'
    row learn write_move 'if was != 0 && signs = 1 && was[0] = '"'"'i'"'"' && first[0] = '"'"'u'"'"' && many < out.bits {' 'if was != 0 && was[0] = '"'"'i'"'"' && first[0] = '"'"'u'"'"' && many < out.bits {'
    row learn write_insn 'if instr0 = I_XOR && op[0].kind = OP_REG && op[1].kind = OP_REG {' 'if instr0 = I_XOR && op[0].kind = OP_REG {'
    row learn small_block 'if block.ends = ENDS_TEST || block.ends = ENDS_RETURN {' 'if block.ends = ENDS_RETURN {'
    row learn small_block 'if next != stop || next < 0 {' 'if next != stop {'
    row learn small_block 'if skips[i] = 0 && insn.has_target = 0 {' 'if skips[i] = 0 {'
    row learn write_loop 'if other >= MOST_OPEN {' 'if other > MOST_OPEN {'
    row learn byte_before 'if here != first {' 'if here = first {'
    row learn open_test 'if how0 = T_TO_IT || how0 = T_JP + T_TO_IT {' 'if how0 = T_TO_IT {'
    row learn write_loop 'if which > opened && last.kind = L_JBREAK && last.indent = inner && loop0.name = 0 {' 'if which > opened && last.kind = L_JBREAK && last.indent = inner {'
    row learn write_seq 'if falls = 1 && many = falls_of {' 'if falls = 1 {'
    row learn small_block 'if skips[i] = 0 && insn.has_target = 0 {' 'if insn.has_target = 0 {'
    row learn write_call 'if call0.counted_at >= 0 {' 'if call0.counted_at > 0 {'
    row learn read_decls 'if next[0] = 0 || next[0] = '"'"'\n'"'"' {' 'if next[0] = '"'"'\n'"'"' {'
    row learn learn_count 'mov nworks, count' 'mov 0, count'
    row learn written_number 'mov number, kept' 'mov number, kept ~~ inc kept'
    row learn insn_of 'lea insn[i], insn' 'lea insn[0], insn'
    row learn learn_block 'lea block[block_number], block' 'lea block[0], block'
    row learn refuse_call '"a call to "' '"calls "'
    row learn refuse_as 'mov its, at_insn' 'mov 0, at_insn'
    row learn insn_at 'mov -1, i' 'mov 0, i'
    row learn walk_blocks 'mov goes_to(work, its, 1), next' 'mov goes_to(work, its, 0), next'
    row learn new_loop 'cmp its, found.head' 'cmp 0, found.head'
    row learn new_loop 'mov 1, body[its]' 'mov 0, body[its]'
    row learn first_def 'mov def, root' 'mov 0, root'
    row learn new_def 'mov place, def.joined_to' 'mov 0, def.joined_to'
    row learn web_at 'mov of[def], def' ''
    row learn web_made 'shl 5, i' 'shl 4, i'
    row learn kind_web 'cmp first.place, next' 'cmp next, next'
    row learn entry_at 'lea effects[i], effects' 'lea effects[0], effects'
    row learn read_sign 'mov its, given' 'mov 0, given'
    row learn made_sign 'mov its, given' 'mov 0, given'
    row learn refuse_cut 'mov bits, number' 'mov was, number'
    row learn refuse_part 'mov more, number' 'mov its, number'
    row learn refuse_zeros 'mov more, number' 'mov its, number'
    row learn copy_insn 'cmp sizeof(LearnInsn) / 8, i' 'cmp 1, i'
    row learn set_skip 'mov why, all[i]' 'mov 0, all[i]'
    row learn begin_line 'mov its, line.indent' 'mov 0, line.indent'
    row learn instr_of 'mov entry.instr, instr' 'mov 0, instr'
    row learn not_written 'after, last, end)' 'after, last, "")'
    row learn odd_index 'mov insn.words, words' 'mov insn.name, words'
    row learn odd_scale 'mov scale, number' 'mov size, number'
    row learn odd_width 'shl 3, number' 'shl 2, number'
    row learn put_two 'from, ", ", to)' 'to, ", ", from)'
    row learn line_mov 'instrs[I_MOV].name' 'instrs[I_MOV + 1].name'
    row learn note_gcc 'mov insn.words, text1' 'mov insn.name, text1'
    row learn refuse_insn 'mov insn.words, text1' 'mov insn.name, text1'
    row learn set_flags 'mov setter, work.gcc_flags' ''
    row learn remove_line 'dec left' 'sub 2, left'
    row learn put_spaces 'mov many, left' 'mov 0, left'

    # jp10 learn, the whole file: the structs, the contracts, the check and the command
    row learncmd field_row 'if size > wide { mov size, wide }' 'if size > wide { mov wide, wide }'
    row learncmd field_row 'inc many' ''
    row learncmd field_row 'sub size, many' 'sub 1, many'
    row learncmd pad_row 'if place = 1 {' 'if place = 2 {'
    row learncmd pad_row 'inc place' 'mov 1, place'
    row learncmd struct_rows 'inc npads' ''
    row learncmd struct_rows 'add bare.size, at' 'add 1, at'
    row learncmd struct_rows 'if bare.kind = LT_ARRAY {' 'if bare.kind = 99 {'
    row learncmd struct_rows '} else if bare.kind = LT_STRUCT {' '} else if bare.kind = 99 {'
    row learncmd struct_rows 'mov type1.size, bytes' 'mov at, bytes'
    row learncmd put_struct 'if place = 0 {' 'if place = 1 {'
    row learncmd put_struct 'mov struct_rows(0, its, 0), wide' 'mov 0, wide'
    row learncmd refuse_callers 'if callee.refused = 0 { continue }' 'if callee.refused != 0 { continue }'
    row 152:learncmd refuse_callers 'if one.refused != 0 { break }' 'if one.refused = 0 { break }'
    row learncmd refuse_callers 'mov 1, again' 'mov 0, again'
    row learncmd contract_of 'if work.uses_r11 != 0 {' 'if work.uses_r11 = 5 {'
    row learncmd contract_of 'or work.wide_changes, all' ''
    row learncmd contract_of 'if work.uses_c != 0 {          # all that C destroys' 'if work.uses_c = 5 {'
    row learncmd contract_of 'if work.has_result != 0 {' 'if work.has_result = 5 {'
    row learncmd contract_of 'and result, all' ''
    row learncmd contract_of 'cmp work.npushed, i' 'cmp 0, i'
    row learncmd contracts 'if callee = 0 || callee = one { continue }' 'continue'
    row learncmd contracts 'if callee.refused != 0 { continue }' 'if callee.refused = 0 { continue }'
    row learncmd contracts 'mov callee, one' ''
    row learncmd contracts 'mov 1, again' 'mov 0, again'
    row learncmd line_to_come '{ inc number }' '{ inc i }'
    row learncmd line_to_come 'mov i, text_seen' 'mov 0, text_seen'
    row learncmd space_out 'if same = 0 {' 'if same = 5 {'
    row learncmd space_out 'if same = 0 {' 'if same != 5 {'
    row learncmd put_refused 'if number > 0 {' 'if number > 1000000 {'
    row learncmd put_refused 'if which >= 0 && which < work.ninsns {' 'if which >= 0 && which < 0 {'
    row learncmd whole_text 'if only1 != 0 {' 'if only1 = 0 {'
    row learncmd whole_text 'if shown_options != 0 {' 'if shown_options = 0 {'
    row learncmd whole_text 'test 2, uses_c1' 'test 1, uses_c1'
    row learncmd whole_text 'test 1, uses_c1' 'test 2, uses_c1'
    row learncmd whole_text 'if uses_wide1 != 0 {' 'if uses_wide1 = 5 {'
    row learncmd whole_text 'if place > 0 {' 'if place > 1 {'
    row learncmd whole_text 'mov 0, one.declared_to' ''
    row learncmd whole_text 'call space_out(into)' ''
    row learncmd is_asked 'if only != 0 {' 'if only = 0 {'
    row learncmd cut_message 'if ends = 1 && from[i + 1] = '"' '"' {' 'if ends = 1 && from[i + 1] = 0 {'
    row learncmd cut_message 'if found[0] != 0 { add 1, found }' ''
    row learncmd check_text 'if status0 = 0 && whole[0] = 0 {' 'if status0 = 1 && whole[0] = 0 {'
    row learncmd check_text 'if line >= one.declared_from && line < one.declared_to { break }' 'if line >= one.declared_from && line <= one.declared_to { break }'
    row learncmd check_text 'if line >= one.written_from && line < one.written_to { break }' ''
    row learncmd check_text 'if made != 0 {' 'if made = 0 {'
    row learncmd gcc_options 'if found != 0 {' 'if found = 0 {'
    row learncmd gcc_options 'if made = 0 {' 'if made != 0 {'
    row learncmd gcc_options 'if shown = 0 {' 'if shown != 0 {'
    row learncmd check_base "if yes = 0 || (base0[0] >= '0' && base0[0] <= '9') {" "if yes = 0 {"
    row learncmd check_base "if yes = 0 || (base0[0] >= '0' && base0[0] <= '9') {" "if base0[0] >= '0' && base0[0] <= '9' {"
    row learncmd check_base 'if yes != 0 {' 'if yes = 5 {'
    row learncmd learn_run 'if left < 3 || left > 4 {' 'if left < 3 || left > 5 {'
    row learncmd learn_run 'if left < 3 || left > 4 {' 'if left < 2 || left > 4 {'
    row learncmd learn_run 'if left >= 3 {' 'if left >= 2 {'
    row learncmd learn_run 'if dashes = 4 { mov words[3], only1 }' ''
    row learncmd learn_run 'if found = 0 {' 'if found != 0 {'
    row learncmd learn_run 'if why[0] = 0 { break }' 'break'
    row learncmd learn_run 'call refuse_callers()' ''
    row learncmd learn_run 'call contracts()' ''
    row learncmd learn_run 'if only1 != 0 { mov 1, left }' ''
    row learncmd learn_run 'if left = 1 { lea no_text, why }' ''
    row learncmd learn_run 'if refused1 > 0 {' 'if refused1 > 1 {'
    row learncmd learn_run 'mov same_text(first, "main"), same' 'mov 0, same'
    row learncmd find_self 'if size <= 0 {' 'if size > 0 {'

    # jp10 time: starting the program, and what it needs for that
    row time get_map 'if st = -ENOMEM { call no_memory() }' ''
    row time get_map 'if st = BAD_MAP {' 'if st = 99 {'
    row time get_map 'if yes = -ENOMEM { call no_memory() }' ''
    row time get_map 'if yes != 1 {' 'if yes = 99 {'
    row time has_id 'if yes != -12 { mov 0, yes }' 'mov 0, yes'
    row time has_id 'if at != 0 && head.size = ID_AT + ID_SIZE {' 'if at = 0 {'
    row time has_id 'add 2, k' ''
    row time has_id 'cmp ID_SIZE, i' 'cmp ID_SIZE - 1, i'
    row time start_it 'mov start_[1], fd                  # the child'"'"'s own copy' 'mov -1, fd'
    row time start_it 'mov 0, list[k + 1]' ''
    row time start_it 'mov joined("./", base, "", "", ""), c' 'mov joined("", base, "", "", ""), c'
    row time start_it 'if k = 4 {' 'if k = 5 {'
    row time become 'if got != 1 { ask exit_group(127) }' ''
    row time no_samples 'if n > 2 {' 'if n > 3 {'
    row time no_samples 'if n > 2 {' 'if n > 1 {'
    row time no_samples 'if e = -EPERM || e = -EACCES {' 'if e = -EPERM {'
    row time no_samples 'if e = -EPERM || e = -EACCES {' 'if e = -EACCES {'
    row guard:time start_it 'mov start_[1], fd                  # the child'"'"'s own copy' 'mov -1, fd'
    row guard:time become 'if got != 1 { ask exit_group(127) }' ''
    # jp10 ignores TERM (15) while the program runs; and the program has it blocked (its bit)
    row guard:time start_it 'mov ask rt_sigaction(SIGQUIT, new as reads *u8, old as *u8, 8), _' 'mov ask rt_sigaction(SIGQUIT, new as reads *u8, old as *u8, 8), _ ~~ lea act, new ~~ mov 0, old ~~ mov ask rt_sigaction(15, new as reads *u8, old as *u8, 8), _'
    row guard:time become 'call set_mask(SETMASK, mask)' 'mov 16384, mask ~~ call set_mask(SETMASK, mask)'
    row guard:timed become 'call set_mask(SETMASK, mask)' 'mov 0, mask'
    row guard:timed start_it 'mov SIG_IGN, act.handler' 'mov 0, act.handler'
    row guard:timed start_it 'mov ask rt_sigaction(SIGQUIT,' 'mov ask rt_sigaction(SIGINT,'
    row guard:timed start_it 'mov ask rt_sigaction(SIGINT,' 'mov ask rt_sigaction(SIGQUIT,'
    # What it takes while the program runs
    row time follow_program 'call wait_for_it(WNOHANG)' ''
    row time follow_program 'call wait_for_end()' ''
    row time wait_for_end 'if ended = 0 { mov ask poll(0, 0, 1), _ }' 'break'
    row time wait_for_it 'not clock' ''
    row time wait_for_it 'mov ask clock_gettime(clock, time), _' ''
    row time take_samples 'if what = NO_MEMORY {' 'if what = 99 {'
    row time take_samples 'if e < 0 {' 'if e = 99 {'
    row time take_samples 'call add_no_line(rep)' ''
    row time take_samples 'mov s.in_linux, in_l' 'mov 0, in_l'
    row time take_samples 'if one != 0 { mov one.name, file }' ''
    # Its times, what is said of them, and its status
    row time time_program 'add used.system[0], ns' ''
    row time time_program 'imul 1000000, ns' 'imul 1000, ns'
    row time time_program 'add used.user[1], ns' ''
    row time time_program 'sub itself, ns                 # Linux gives both in one sum' ''
    row time time_program 'mov itself, r.worked' 'mov ns, r.worked'
    row time time_program 'mov s.lost as i64, ns' 'mov 0, ns'
    row time time_program 'mov s.clock, ns' 'mov 0, ns'
    row time time_program 'mov s.hidden, ns' 'mov 0, ns'
    row time time_program 'if r.hidden != 0 {' 'if r.hidden = 99 {'
    row time time_program 'if no_room != 0 { call no_memory() }' ''
    row time time_program 'if e = -ENOMEM { call no_memory() }' ''
    row time time_program 'mov all, r.whole' ''
    row time time_program 'add 128, w' ''
    row time time_program 'sar 8, w' ''
    # What is lost at the end, which no record says
    row time time_program 'call count_lost(sam)' ''
    row time time_program 'mov s.unsure, ns' 'mov 0, ns'
    row time count_lost 'mov says[1], s.lost via rax' ''
    row time count_lost 'mov 0, s.unsure' ''
    row time count_lost 'if got != 16 { return }' ''
    row samples open_samples '} else if r = -EINVAL {' '} else if r = -99 {'
    row samples next_sample 'if size > 0 { mov 0, s.unsure }' ''
    row samples next_sample 'if size > NEARLY { mov 1, s.unsure }' ''
    row samples next_sample 'if size > NEARLY { mov 1, s.unsure }' 'if size >= NEARLY { mov 1, s.unsure }'
    row report what_to_know 'if r.unsure != 0 {' 'if r.unsure = 99 {'
    # The command line, and the guardian
    row time start 'if whole = 0 {' 'if whole = 99 {'
    row time start 'if check_on != 0 { break }' ''
    row time start 'if runs = 0 {                      # what runs gets' 'if runs != 99 {                      # what runs gets'
    row time start 'if argc >= 4 && runs != 2 {' 'if argc >= 4 {'
    row guard:mistaken start 'if runs = 2 { mov TO_TIME, way }' 'if runs = 2 { mov TO_BUILD, way }'
    row guard:mistaken start_guard 'if to = TO_RUN || to = TO_TIME {' 'if to = TO_RUN {'
    # The report of jp10 time
    row report is_part 'if count >= r.total && count > 0 { mov 1, yes }' 'if count > r.total && count > 0 { mov 1, yes }'
    row report is_part 'if count >= r.total && count > 0 { mov 1, yes }' 'mov 1, yes'
    row report file_count 'if x >= r.total { mov 1, r.f_shown }' 'mov 1, r.f_shown'
    row report file_count 'if x >= r.total { mov 1, r.f_shown }' 'if x > r.total { mov 1, r.f_shown }'
    row report file_count 'if one.file = number {' 'if one.file >= number {'
    row report file_count 'if r.whole != 0 { mov 1, r.f_shown }' ''
    row report one_file 'mov is_part(r, x, FUNC_PART), yes' 'mov is_part(r, x, LINE_PART), yes'
    row report one_file 'if yes = 0 { break }' ''
    row report all_files 'if n = last && k <= which { continue }' ''
    row report all_files 'if n = last && k <= which { continue }' 'if n = last { continue }'
    row report all_files 'if n > best {' 'if n >= best {'
    row report next_func 'if n < last || (n = last && i > after) {' 'if n < last {'
    row report next_func 'if n > best {' 'if n >= best {'
    row report next_func 'if one.file = number {' 'if one.file != 0 {'
    row report share 'sar 1, by' 'mov 0, by'
    row report share 'call put_right(r, whole, 3)' 'call put_i64(r, whole)'
    row report shares 'if yes != 0 && r.hidden = 0 {' 'if yes != 0 {'
    row report shares 'mov is_part(r, x, LINE_PART), yes' 'mov 1, yes'
    row report shares 'if yes = 0 { mov is_part(r, all, LINE_PART), yes }' 'mov is_part(r, all, LINE_PART), yes'
    row report seconds 'add 5000000, v' ''
    row report seconds 'call say_text(r, "0")' ''
    row report put_right 'dec left' ''
    row report first_line 'if n = 0 { sub 4, long }' 'sub 4, long'
    row report first_line 'if long > 4 {' 'if long >= 4 {'
    row report first_line 'add n, name' ''
    row report first_line 'if r.clock = 0 {' 'if r.clock != 99 {'
    row report first_line 'if r.started >= A_HUNDREDTH {' 'if r.started > A_HUNDREDTH {'
    row report first_line 'if r.started >= A_HUNDREDTH {' 'if r.started > 0 {'
    row report what_to_know 'and IS_CHECK, b' ''
    row report what_to_know 'and IS_TEST, b' ''
    row report what_to_know 'if r.total < TOO_FEW {' 'if r.total <= TOO_FEW {'
    row report what_to_know 'if r.lost != 0 {' 'if r.lost > 1 {'
    row report write_report 'if r.hidden = 0 {' 'if r.hidden != 99 {'
    row report write_report 'if r.total > 0 {' 'if r.total >= 0 {'
    row report write_report 'call sum_loops(m)' ''
    row report add_all 'mov r.no_line, n' 'mov 0, n'
    row report add_all 'add o.all, n' ''
    row report add_sample 'add linux, one.linux' ''
    row report add_sample 'if c = 0 { break }' ''
    row report file_name 'add st, path' ''
    row report file_name 'mov strbuf_add_bytes(b, s, n), st' 'mov 0, st'
    row report read_source 'if long = one.size {' 'if long != -99 {'
    row report read_source 'if h = one.sum { mov 0, r.changed }' 'mov 0, r.changed'
    row report fill_lines 'add x, line.all' 'mov x, line.all'
    row report fill_lines 'add x, line.linux' 'mov x, line.linux'
    row report fill_lines 'if line.a_loop < 0 { mov k, line.a_loop }' 'mov k, line.a_loop'
    row report loops_from 'if one.first = line {' 'if one.first != 99 {'
    row report loops_from 'mov is_part(r, x, LINE_PART), yes' 'mov 1, yes'
    row report loops_from 'if one.from >= to { break }' 'break'
    row report loops_from 'if s = 0 { mov one.name, s }' 'mov one.name, s'
    row report say_gap 'if before >= k { return }' ''
    row report say_gap 'if r.whole != 0 || before = 0 { return }' 'if r.whole != 0 { return }'
    row report say_gap 'if r.whole != 0 || before = 0 { return }' 'if before = 0 { return }'
    row report say_gap 'mov 0, b0' 'mov 1, b0'
    row report some_lines 'if k <= end { mov say_gap(r, before, k), before }' ''
    row report some_lines 'if k <= end { mov say_gap(r, before, k), before }' 'mov say_gap(r, before, k), before'
    row report has_line 'if r.whole != 0 && r.changed = 0 { return }' 'if r.whole != 0 { return }'
    row report the_rest 'if n < last || (n = last && k > after) {' 'if n < last {'
    row report the_rest 'mov is_part(r, x, LINE_PART), yes' 'mov 1, yes'
    row report the_rest 'if found = x { mov 1, force }          # a test of --check, however rare' ''
    row report the_rest 'mov x, one.linux' ''
    row report the_rest 'if many = 1 {' 'if many = 0 {'
    row report the_rest 'if r.whole = 0 && many > 0 {' 'if many > 0 {'
    row report write_report 'if r.no_room != 0 { return }' ''
    row report write_report 'mov eprint_end() as i64, e' 'call eprint_end() ~~ mov 0, e'
    row report say_bytes 'if st < 0 { mov 1, r.no_room }' ''
    row report say_text 'if st < 0 { mov 1, r.no_room }' ''
    row report read_source 'if e = -ENOMEM { return }' ''
    # The line map, read for jp10 time
    row readmap last_from "if one.from <= at {" "if one.from < at {"
    row readmap last_from "mov l.n, high" "mov l.n, high ~~ dec high"
    row readmap last_from "mov 0, low" "mov 1, low"
    row readmap line_of "if at >= one.to { mov -1, k }" "if at > one.to { mov -1, k }"
    row readmap line_of "if at >= one.to { mov -1, k }" ""
    row readmap func_of "if at >= one.to { mov -1, k }" "if at > one.to { mov -1, k }"
    row readmap loop_of "if at < one.to { return }" "if at <= one.to { return }"
    row readmap loop_of "mov one.up, k" "mov -1, k"
    row readmap count_at "mov m.loops.at, one @@ mov m.lines.at, one" "mov m.lines.at, one @@ mov m.loops.at, one"
    row readmap sum_loops "add n, around.all" ""
    row readmap sum_loops "add n, around.linux" ""
    row readmap in_order "if from >= to {" "if from > to {"
    row readmap in_order "if from >= before.to { mov 1, yes }" "mov 1, yes"
    row readmap in_order "if from >= before.to { mov 1, yes }" "if from >= before.from { mov 1, yes }"
    row readmap in_order "if from >= before.to { mov 1, yes }" "if from > before.to { mov 1, yes }"
    row readmap in_order "if from < before.from {" "if from <= before.from {"
    row readmap in_order "if from < before.from {" "if from = 99 {"
    row readmap in_order "if from < before.to { break }" "if from <= before.to { break }"
    row readmap in_order "mov k, one.up" ""
    row readmap in_order "if to <= before.to { mov 1, yes }" "mov 1, yes"
    row readmap in_order "if to <= before.to { mov 1, yes }" "if to < before.to { mov 1, yes }"
    row readmap take_range "if n > m.n_files || m.entries < 0 { mov 1, wrong }" "if m.entries < 0 { mov 1, wrong }"
    row readmap take_range "if n > m.n_files || m.entries < 0 { mov 1, wrong }" "if n > m.n_files { mov 1, wrong }"
    row readmap take_range "if kind0 != OF_FUNC || x != 0 || one.last != 0 { mov 1, wrong }" ""
    row readmap take_range "} else if x = 0 || x > one.last {" "} else if x = 0 {"
    row readmap take_range "mov 0, p[-1]" ""
    row readmap take_range "mov p, one.own" ""
    row readmap take_range "if c = 0 { mov 1, wrong }" ""
    row readmap take_file "if n != m.n_files || m.entries < 0 { mov 1, wrong }" "if m.entries < 0 { mov 1, wrong }"
    row readmap take_file "if n != m.n_files || m.entries < 0 { mov 1, wrong }" "if n != m.n_files { mov 1, wrong }"
    row readmap take_file "call unescape(path)" ""
    row readmap take_line "if m.done != 0 { return }" ""
    row readmap take_line "if n = 1 && wrong = 0 {" "if wrong = 0 {"
    row readmap take_line "if n = b && wrong = 0 {" "if wrong = 0 {"
    row readmap take_line "if m.id = 0 || m.entries >= 0 { return }" "if m.id = 0 { return }"
    row readmap take_line "if m.id = 0 || m.entries >= 0 { return }" "if m.entries >= 0 { return }"
    row readmap take_line "if m.id = 0 {" "if m.id = 0 || m.id != 0 {"
    row readmap take_map "if r = 0 && left = 0 && m.done = 1 { return }" "if r = 0 && left = 0 { return }"
    row readmap take_map "if r = -ENOMEM { return }" ""
    row readmap take_map "mov n, m.bad" "mov n, m.bad ~~ dec m.bad"
    row readmap decimal "if left = MAX_DIGITS || left < 0 { mov 1, wrong }" "if left = MAX_DIGITS { mov 1, wrong }"
    row readmap decimal "if left = MAX_DIGITS || left < 0 { mov 1, wrong }" "if left < 0 { mov 1, wrong }"
    row readmap decimal "if c != 0 { mov 1, wrong }" ""
    row readmap hex_number "if k = 0 || k > 16 { mov 1, wrong }" "if k = 0 { mov 1, wrong }"
    row readmap hex_number "if digits != 0 && k != digits { mov 1, wrong }" ""
    row readmap hex_value "if c >= 'a' && c <= 'f' {" "if c >= 'a' && c <= 'e' {"
    row readmap is_id "if k = ID_DIGITS && c = 0 { mov 1, yes }" "if k = ID_DIGITS { mov 1, yes }"
    row readmap is_id "if k = ID_DIGITS && c = 0 { mov 1, yes }" "if c = 0 { mov 1, yes }"
    row readmap rest "if p[0] = 0 { mov 1, wrong }" ""
    row readmap unescape "mov '\\n', c" "mov 'n', c"
    row readmap take_build "mov IS_CHECK + IS_TEST, m.build" "mov IS_TEST, m.build"
    row readmap take_file "mov more(old, many, sizeof(MapFile)), p" "mov more(old, many, sizeof(MapFile)), p ~~ if p = 0 { mov m.files as *u8, p }"
    row readmap new_range "mov more(old, many, sizeof(Range)), p" "mov more(old, many, sizeof(Range)), p ~~ if p = 0 { mov l0.at as *u8, p }"
    # The samples of jp10 time
    row samples next_sample "if w = regs_ip { dec regs_ip }" ""
    row samples next_sample "if w = 0 || s.n_maps = 0 {" "if w = 0 {"
    row samples next_sample "if w = 0 || s.n_maps = 0 {" "if s.n_maps = 0 {"
    row samples next_sample "mov head, page[TAIL]" ""
    row samples next_sample "mov 1, s.in_linux" ""
    row samples next_sample "mov 0, s.in_linux" ""
    row samples next_sample "and MODE, top" ""
    row samples next_sample "add w, s.lost" "mov w, s.lost"
    row samples next_sample "add w, s.lost" "inc s.lost"
    row samples next_sample "if size < 8 { trap }" "if size < 9 { trap }"
    row samples next_sample "if size < 8 { trap }" ""
    row samples word "and RING - 1, place" ""
    row samples word "add after, place" ""
    row samples keep_mapped "add one.from, w" ""
    row samples keep_mapped "add 16, s.room" ""
    row samples keep_mapped "add 16, s.room" "add 17, s.room"
    row samples keep_mapped "inc s.n_maps" ""
    # No memory for it, and not said, at each step
    row samples next_sample "mov keep_mapped(s, t, size), yes" "mov keep_mapped(s, t, size), yes ~~ mov 1, yes"
    row samples next_sample "mov NO_MEMORY, what" "mov NO_MORE, what"
    row samples keep_mapped "mov heap_alloc(want), p" "mov heap_alloc(want), p ~~ if p = 0 { ~~ mov 1, yes ~~ return ~~ }"
    row samples keep_mapped "mov heap_resize(old, want), p" "mov heap_resize(old, want), p ~~ if p = 0 { mov s.maps as *u8, p }"
    row samples keep_mapped "mov heap_alloc(need), p" "mov heap_alloc(need), p ~~ if p = 0 { ~~ mov 1, yes ~~ return ~~ }"
    row samples file_at "if at >= one.from && at < one.to { return }" "if at > one.from && at < one.to { return }"
    row samples file_at "if at >= one.from && at < one.to { return }" "if at >= one.from && at <= one.to { return }"
    row samples open_samples "if r = -EACCES || r = -EPERM {" "if r = -EACCES {"
    row samples open_samples "or NO_KERNEL, counter.bits" ""
    row samples open_samples "} else if r = -ENOENT || r = -EOPNOTSUPP || r = -ENODEV {" "} else if r = -ENOENT || r = -EOPNOTSUPP {"
    row samples open_samples "mov 1, counter.kind" ""
    row samples open_samples "mov 250000, counter.period" ""
    row samples open_samples "mov r, s.fd" ""
    row samples map_samples "if r < 0 && r > -4096 { return }" ""
    row samples close_samples "mov ask munmap(page, ALL_OF_IT), _" ""
    row samples close_samples "mov ask close(fd), _" ""
    # What cannot be written is reported
    row wasc number_of "if c != ' ' && (c < 9 || c > 13) { break }" "if c != ' ' && (c < 9 || c > 12) { break }"
    row wasc number_of "if c != ' ' && (c < 9 || c > 13) { break }" "if c != ' ' && (c < 8 || c > 13) { break }"
    row wasc number_of "if c != ' ' && (c < 9 || c > 13) { break }" "if c < 9 || c > 13 { break }"
    row wasc number_of 'inc most' ''
    row wasc number_of 'mov 1, minus' ''
    row wasc number_of "if c = '-' || c = '+' { add 1, s }" "if c = '-' { add 1, s }"
    row wasc number_of "if c < '0' || c > '9' { break }" "if c < '0' { break }"
    row wasc number_of "if c < '0' || c > '9' { break }" "if c < '/' || c > '9' { break }"
    row wasc number_of 'if v > 922337203685477580 {' 'if v > 922337203685477579 {'
    row wasc number_of 'if v > 922337203685477580 {' 'if v > 9223372036854775807 {'
    row wasc number_of 'if v > most {' 'if v = 0 {'
    row wasc number_of 'if minus != 0 { neg wide }' ''
    row wasc env_text "if c = 0 && one[k] = '=' {" 'if c = 0 {'
    row wasc env_text "if c = 0 && one[k] = '=' {" "if one[k] = '=' {"
    row wasc env_text 'lea one[k + 1], value' 'lea one[k], value'
    row wasc keep_environment 'lea argv[argc + 1], list' 'lea argv[argc + 2], list'
    row wasc start 'call keep_environment(argc, argv)' ''
    # ---- names, for step 2
    row wasc six_of 'cmp 6, k' 'cmp 5, k'
    row wasc six_of 'mov all[at], c' 'mov all[0], c'
    row wasc own_folder 'cmp TRIES, k' 'cmp 1, k'
    row wasc own_folder 'cmp TRIES, k' 'cmp 101, k'
    row wasc own_folder 'cmp TRIES, k' 'cmp 99, k'
    row wasc put_map 'cmp TRIES, k' 'cmp 101, k'
    row wasc put_map 'cmp TRIES, k' 'cmp 99, k'
    row drive start_guard 'if dir = 0 || dir[0] = 0 {' 'if dir = 0 {'
    row drive own_folder 'mov 0, bad' 'mov 1, bad'
    row drive header_work 'call tools_write_in(path)' ''
    row drive learn_work 'call tools_write_in(path)' ''
    row drive tools_write_in 'if yes = 0 {' 'if yes != 2 {'
    row drive tools_write_in 'if yes = 0 {' 'if yes != 0 {'
    row drive tools_write_in 'mov to, environment' ''
    row drive tools_write_in 'mov 0, to[j]' 'mov 0, to[1]'
    # The table of names: which of two is found, and a table with room for all
    row drive name_of_place 'if index < table.n_own {' 'if index <= table.n_own {'
    row drive name_slot 'if y = 1 { break }' ''
    row 152:drive name_slot 'and mask, s' 'and 63, s'
    row drive fill_names 'if slots[s] = 0 {' 'if slots[s] != 99999 {'
    row 152:drive fill_names 'cmp room, s' 'cmp 64, s'
    row drive fill_names 'mov n, table0.count' 'mov 0, table0.count'
    row drive name_place 'if n != table0.count { trap }' 'if n = table0.count { trap }'
    row drive name_place 'add table0.n_own, n ' '# '
    row drive name_place 'if name = 0 {' 'if table0 = 0 {'
    row drive name_place 'dec place' ''
    row drive find_const 'if index < 0 {' 'if index < -1 {'
    row drive find_const 'if index < table.n_own {' 'if index <= table.n_own {'
    row drive find_shape 'if index < 0 {' 'if index < -1 {'
    row drive find_shape 'if index < table.n_own {' 'if index <= table.n_own {'
    row drive find_var 'if index < 0 {' 'if index < -1 {'
    row drive find_var 'if index < table.n_own {' 'if index <= table.n_own {'
    row drive find_var 'lea prog.names_d, table' 'lea prog.names_b, table'
    row drive find_memo 'if index < 0 {' 'if index < -1 {'
    row drive find_memo 'if index < table.n_own {' 'if index <= table.n_own {'
    row drive find_memo 'lea prog.names_b, table' 'lea prog.names_d, table'
    row drive snapshot 'mov sizeof(DataEntry), built.names_d.wide' 'mov sizeof(BufEntry), built.names_d.wide'
    row drive snapshot 'mov sizeof(BufEntry), built.names_b.wide' 'mov sizeof(DataEntry), built.names_b.wide'
    row drive snapshot 'mov built.n_variable, built.names_d.n_own via rax' ''
    row drive snapshot 'mov built.n_memo, built.names_b.n_own via rax' ''
    row drive body_place 'lea prog.names_h, table' 'lea prog.names_f, table'
    row drive check_functions 'if body_place(prog, name) >= 0 {' 'if body_place(prog, name) >= -1 {'
    row drive check_bodies 'if j < i {' 'if j < -1 {'
    row drive check_bodies 'if j < i {' 'if j <= i {'
    row drive check_functions 'if j < i {' 'if j < -1 {'
    row drive check_functions 'if j < i {' 'if j <= i {'
    row drive check_globals 'if j < i {' 'if j < -1 {'
    row drive check_globals 'if j < i {' 'if j <= i {'
    row drive check_local_name 'mov prog.n_child, limit' 'mov 0, limit'
    row drive check_local_name 'mov prog.n_child, limit' 'mov 1, limit'
    row drive check_local_name 'if own = 0 {' 'if own != 0 {'
    row drive check_local_name 'if own = 0 {' 'if first != 0 {'
    row drive check_local_name 'if own = 0 {' 'if its_lib != 0 {'
    row drive check_local_name 'mov show_path(its_file), in_file' 'mov its_file, in_file'
    row drive saw_reach 'mov d.reached, yes' 'mov 1, yes'
    row drive saw_reach 'mov d.reached, yes' 'mov 0, yes'
    row drive mark_reach 'mov 1, d.reached' 'mov 0, d.reached'
    row drive check_pointer_op 'call note_warn(path0, line, words)' 'call eprint(path0, ":", line, ": warning: ", words)'
    row drive check_pointer_op 'call note_warn(path0, line, words)' ''
    # a field whose struct is of a library that this file does not use, or has the name of another
    row same_field type_shape 'if ent != 0 { return }' ''
    row same_field type_shape 'mov ent, ty0.shape' ''
    row same_field type_size 'mov type_shape(prog, ty0), shape' 'mov find_shape(prog, ty0.sname), shape'
    row same_field start_walk 'mov type_shape(p0, ty0), shape' 'mov find_shape(p0, ty0.sname), shape'
    row same_field step 'mov type_shape(prog, t), sh' 'mov find_shape(prog, sname), sh'
    row same_field check_fields 'mov type_shape(prog, ty), shape' 'mov find_shape(prog, sname), shape'
    row same_field_bad same_type 'if sa = sb { mov 1, ans }' 'mov 1, ans'
    row drive find_lit 'if k < 0 {' 'if k < -1 {'
    row drive find_lit 'if k < t.n_own {' 'if k <= t.n_own {'
    row drive find_decl 'if k < 0 {' 'if k < -1 {'
    row drive find_decl 'if k < t.n_own {' 'if k <= t.n_own {'
    row drive find_decl 'mov 0, hit_lib' ''
    row drive find_decl 'mov libs[k], hit_lib via rsi' ''
    row map map_clear 'if st = 0 {' 'if st = 99 {'
    row map clear_up 'mov removable.map, one' 'mov removable.file, one'
    row map clear_up 'if removable.file != 0 && (pg.output != 0' 'if removable.file != 0 && (pg.output = 7'
    row map map_clear 'if bad = 0 { call half_written(1) }' ''
    row map gas_build 'call half_written(0)' ''
    # ---- the page
    row guard:page remove_folder 'if pg.made != 1 || n < 1 ||' 'if pg.made != 1 || n < 0 ||'
    row guard:page remove_folder 'if pg.made != 1 || n < 1 || n > TRIES ||' 'if pg.made != 1 || n < 1 || n > 101 ||'
    row guard:page remove_folder 'if pg.made != 1 || n < 1 ||' 'if n < 1 ||'
    row guard:page remove_folder 'pg.keep != 0 && pg.keep != 1)' 'pg.keep = 99)'
    row guard:page remove_folder 'if removable.keeps != 0 && pg.keep = 1 { return }' ''
    row guard:page clear_up 'if pg.new_on != 1 || pg.new_at < 1 ||' 'if pg.new_on != 1 || pg.new_at < 0 ||'
    row guard:page clear_up 'pg.new_at > TRIES {' 'pg.new_at > 101 {'
    row guard:page clear_up 'if pg.new_on != 1 || pg.new_at' 'if pg.new_at'
    row guard:page clear_up 'if pg.output != 1 || wrong != 0 {' 'if pg.output = 99 || wrong != 0 {'
    row guard:page clear_up 'if pg.output != 1 || wrong != 0 {' 'if pg.output != 1 {'
    row guard:page clear_up 'if removable.runs != 0 && pg.ready != 0 && pg.ready != 1 { mov 1, wrong }' ''
    row guard:mistaken clear_up 'if removable.runs != 0 && pg.ready != 0 && pg.ready != 1 { mov 1, wrong }' ''
    row guard:page clear_up 'if removable.runs != 0 && pg.ready != 0 &&' 'if pg.ready != 0 &&'
    row guard:mistaken end_by 'mov ask prctl(DUMPABLE, 0, 0, 0, 0), _' ''
    row guard:page clear_up 'if pg.again != 1 || pg.new_at < 1 ||' 'if pg.new_at < 1 ||'
    row guard:page clear_up 'if pg.again != 1 || pg.new_at < 1 ||' 'if pg.again != 1 || pg.new_at < 0 ||'
    row guard:page clear_up 'pg.new_at > BESIDE {' 'pg.new_at > 1001 {'
    row guard:page beside_name 'dec left' ''
    row guard:refused guard_start 'mov child, r' 'mov me, r'
    row guard:refused header_again 'mov ask openat(dir, name, NEW_ONE, 0x1B6), fd' 'mov ask openat(dir, name, 0x41, 0x1B6), fd'
    row guard:refused header_again 'cmp BESIDE, k' 'cmp 2, k'
    row guard:taken remove_folder 'if says = OWNER_FINE {' 'if says != 99 {'
    row guard:taken remove_folder '            mov 1, passed_over' ''
    row guard:page owner_says 'and 0x12, mode' 'and 0x10, mode'
    row guard:page owner_says 'and 0x12, mode' 'and 0x2, mode'
    row guard:page owner_says 'if owner = above_owner { return }' ''
    row guard:page remove_folder 'openat(tmp, name, FOLDER, 0)' 'openat(tmp, name, 0x90000, 0)'
    row guard:taken empty_folder 'openat(fd0, name, FOLDER, 0)' 'openat(fd0, name, 0x90000, 0)'
    row guard:page empty_folder 'call remove_name(fd0, name, REMOVEDIR)' ''
    row guard:page empty_folder 'mov remove_name(fd0, name, 0), r' 'mov 0, r'
    row guard:page remove_folder 'call remove_name(tmp, name, REMOVEDIR)' ''
    row guard:page stop_left 'if yes = 0 { mov 0, group }' ''
    row guard:page stop_left 'if yes != 0 { mov 0, group }' ''
    row guard:lost guard_start 'PAGE, 3, SHARED, -1' 'PAGE, 3, 0x22, -1'
    # ---- a refused path
    row guard:mistaken guard_start 'if sig != 0 { call end_by(sig) }' 'if sig != 0 && (passed_over = 0 || came != 0) { call end_by(sig) }'
    row guard:mistaken guard_start 'if sig != 0 { call end_by(sig) }' 'if sig != 0 && (passed_over = 0 || came = 0) { call end_by(sig) }'
    row guard:mistaken guard_start 'if stat = 0 { mov 1, stat }' 'mov 1, stat'
    row guard:mistaken guard_start 'if stat = 0 { mov 1, stat }' ''
    row guard:mistaken guard_start '        call clear_up()' '        if came = 0 { call clear_up() }'
    row guard:mistaken not_ours 'mov 1, passed_over' ''
    # ---- the flags
    row guard:taken own_folder 'mov k, pg.at' 'mov k, pg.at ~~ mov 1, pg.made'
    row guard:taken put_map 'mov k, pg.new_at' 'mov k, pg.new_at ~~ mov 1, pg.new_on'
    row guard:two own_folder 'call hold_stops(1)' ''
    row guard:two put_map 'call hold_stops(1)' ''
    row guard:two map_clear 'if bad = 0 { call half_written(1) } @@ if bad = 0 { mov ask unlink(base0), r }' ' @@ if bad = 0 { mov ask unlink(base0), r } ~~ if bad = 0 { preserve rax { call half_written(1) } }'
    row guard:stops put_map 'mov k, pg.new_at' 'mov k, pg.new_at ~~ mov 0, pg.output'
    row guard:refused clear_up 'if r = 0 || r = -ENOENT {' 'if r != 99 {'
    row guard:refused clear_up 'if removable.again != 0 && pg.again != 0 {' 'if removable.again != 0 {'
    row guard:refused header_again 'if fd >= 0 {' 'if fd != 99 {'
    row guard:refused header_again 'call hold_stops(1)' ''
    # A process that Linux refuses: every tool that could not be started is named
    row guard:refused not_started 'call leave(1)' 'call leave(0)'
    row guard:refused check_tool 'if st < 0 { call not_started("", tool0) }' 'if st < 0 { mov 127, st }'
    row guard:refused run 'if st < 0 { call not_started("jp10 header: ", tool0) }' ''
    row guard:refused library_version 'if st < 0 {' 'if st = 99 {'
    row guard:refused find_files 'if st < 0 { call not_started("jp10 users: ", "find") }' ''
    row guard:refused check_one 'if st < 0 { call not_started("jp10 users: ", "jp10 check") }' ''
    row guard:refused check_links 'if y < 0 { call not_started("", "pkg-config") }' ''
    row guard:refused check_links 'call not_started("", "gcc")' ''
    row guard:refused check_links 'if y != 0 { call not_started("", "pkg-config") }' ''
    row guard:refused find_own_bits 'mov run("gcc"), st' 'mov run_stoppable(one.p), st'
    row guard:header clear_up 'if removable.again != 0 && pg.again != 0 {' 'if removable.again != 0 && pg.again = 7 {'
    row header keep_work 'mov 1, pg.keep' ''
    row guard:early fork_shell 'mov r, pg.tool' ''
    row guard:early fork_shell 'mov ask fork(), pid @@ mov r, pg.tool' 'mov ask fork(), pid ~~ if pid > 0 { ~~ mov page, pg ~~ mov pid, pg.tool ~~ } @@ '
    row guard:early fork_shell 'if r != me { ask exit_group(127) }' ''
    row guard:early fork_shell 'mov ask getpid(), r           # the @@ mov r, pg.tool @@ if r != me { ask exit_group(127) }' '# the @@  @@ if r != me { ask exit_group(127) } ~~ mov ask getpid(), r ~~ mov page, pg ~~ mov r, pg.tool'
    # ---- signals
    row guard:two wait_for_child 'mov came, sig' 'mov SIGKILL, sig'
    row guard:two wait_for_child 'call send_signal(who, 0, SIGKILL)' ''
    # A second Ctrl+C does not hurry this one.  Only one case catches it: "the child stands still,
    # and TERM, two" in self/jtest.sh.  Keep that case, also when it looks like a double of "one".
    # One is enough, though it goes by time: this copy always waits the whole 2 s, and the limit is
    # 1.5 s; the right one needs about 0.3 s.  A busy computer only makes this copy slower.
    row guard:two wait_for_child 'if ms <= 0 || (hurry != 0 && phase = 1) {' 'if ms <= 0 {'
    row guard:closed start 'call hold_closed()' ''
    row guard:start guard_start 'if r = 0 && act.handler != SIG_IGN {' 'if r = 0 {'
    # CHLD is set back before the first child, or nobody hears how it ended
    row guard:start start 'call default_chld()' ''
    row guard:start start 'call default_chld() @@ mov start_guard(way, base), y' '# @@ mov start_guard(way, base), y ~~ preserve rax { call default_chld() }'
    # This one makes every command wait for ever.  Keep it, also when it looks like a double:
    # it alone guards the time limit in self/jtest.sh (watch).  Without that limit it is "not
    # tested", and that fails this script.
    row guard:start default_chld 'mov 0, act.handler                 # SIG_DFL' 'mov SIG_IGN, act.handler'
    row guard:start fork_shell 'call hold_stops(0)         # the signals as they were' ''
    row guard:two guard_start 'call set_mask(SETMASK, mask)   # as at the start, but for that' ''
    row guard:two guard_start 'and 0xFFFFFFFFFFFFAFF8, mask' ''
    row guard:two end_by 'call set_mask(UNBLOCK, bit)' 'call set_mask(SETMASK, 0)'
    row guard:two take_signal 'if came = 0 {' 'if came != -1 {'
    row guard:keys guard_start 'mov CHLD_MASK, held' 'mov 0x90000, held'
    row guard:lost guard_start 'mov state, stat' 'mov 0, stat'
    row guard:start end_by 'call send_signal(me, 0, sig0)' ''
    row guard:start end_by 'ask exit_group(sig0)' 'call leave(0)'
    row guard:start guard_start 'mov ask prctl(DEATHSIG, SIGKILL, 0, 0, 0), _' ''
    # ---- waiting
    row guard:leaves guard_start '} else if ready = 0 && stat != 0 {' '} else {'
    row guard:leaves stop_left 'if whole = 0 { continue }' 'if whole != 99 { continue }'
    row guard:before stop_left 'if first.n = 0 && me != 1 { mov 1, whole }' 'if me != 1 { mov 1, whole }'
    row guard:start stop_left 'if first.n = 0 && me != 1 { mov 1, whole }' 'if first.n = 0 { mov 1, whole }'
    row guard:leaves stop_left 'if ended != 0 && others = 0 && taken = 0 {' 'if ended != 0 && taken = 0 {'
    row guard:leaves stop_left 'if ended != 0 && others = 0 && taken = 0 {' 'if others = 0 && taken = 0 {'
    row guard:leaves group_of 'if s[k] = '\'')'\'' { mov k, last }' 'if s[k] = '\'')'\'' && last = 0 { mov k, last }'
    row guard:leaves stop_left 'if group = 0 && whole = 0 { return }' 'if whole = 0 { return }'
    row guard:leaves stop_left 'mov ask wait4(who, 0, WNOHANG, 0), r   # one' 'mov 0, r   # one'
    row guard:two remove_name 'call look()' ''
    row guard:start clear_up 'call look()' ''
    row guard:leaves stop_left 'cmp SIGKILL, sig' 'cmp SIGTERM, sig'
    row guard:leaves stop_left 'cmp SIGKILL, sig' 'cmp 99, sig'
    row guard:leaves stop_left 'if now >= until || (hurry != 0 && sig = SIGTERM) {' 'if now >= until {'
    row guard:leaves guard_start 'mov ask prctl(SUBREAPER, 1, 0, 0, 0), r' 'mov 0, r'
    row guard:alone start_guard 'if got != 0 && got[0] = '\''1'\'' && got[1] = 0 {' 'if got != 0 && got[1] = 0 {'
    row guard:leaves stop_left 'if left = 0 && taken = 0 { break }' 'if left = 0 { break }'
    # ---- the program of run
    row guard:start guard_start 'mov came, sig' 'mov 0, sig'
    row guard:lost guard_start 'pg.ready = 1 {' 'pg.ready = 1 && stat = 0 {'
    row guard:mistaken guard_start 'mov 0, ready               # and' '# and'
    row guard:lost guard_start 'if stat != 0 { mov 2, role }' ''
    row guard:run put_map 'mov k, pg.new_at' 'mov k, pg.new_at ~~ mov 1, pg.ready'
    row guard:run guard_start 'mov ask prctl(SUBREAPER, 0, 0, 0, 0), _    # what' '# what'
    row guard:run fork_shell 'call set_mask(SETMASK, mask)' ''
    row guard:run fork_shell 'mov at_start, mask' 'mov 0, mask'
    row guard:run guard_start 'mov ask rt_sigprocmask(0, 0, was, 8), _' ''
    row guard:terminal fork_shell 'if tool0 != 0 && alone = 0 {' 'if alone = 0 {'
    row guard:terminal run_line 'mov SIG_IGN, act.handler' 'mov 0, act.handler'
    row guard:terminal run_line 'mov fork_shell(line0, 0), pid' 'mov fork_shell(line0, 0), pid ~~ lea act, a ~~ mov ask rt_sigaction(21, a as reads *u8, 0, 8), _'
    row guard:terminal fork_shell 'mov ask rt_sigaction(SIGINT, a as reads *u8, 0, 8), _' ''
    row guard:terminal fork_shell 'mov ask rt_sigaction(SIGQUIT, a as reads *u8, 0, 8), _' ''
    row guard:run fork_shell 'mov environment as reads *reads *u8, env' 'mov 0, env'
    row guard:run fork_shell 'lea shell_name, s' 'lea shell_file, s'
    row guard:run run_program 'if got = -1 {' 'if got = -2 {'
    row wasc own_folder 'cmp -EEXIST, r' 'cmp -13, r'
    row wasc own_folder 'mkdir(one, 0x1C0)' 'mkdir(one, 0x1FF)'
    row wasc put_map 'cmp -EEXIST, fd' 'cmp -13, fd'
    row wasc put_map 'NEW_FILE, 0x1B6' '0x42, 0x1B6'
    row wasc users_run 'if k < 1 || k > 134 || k = 41 || k = 58 {' 'if k < 1 || k > 134 || k = 58 {'
    row wasc users_run 'if k < 1 || k > 134 || k = 41 || k = 58 {' 'if k < 1 || k > 134 || k = 41 {'
    row wasc users_run 'if k < 1 || k > 134 || k = 41 || k = 58 {' 'if k < 1 || k = 41 || k = 58 {'
    row wasc users_run 'neg k                  # C has words for these' '# C has words for these'
    row loud leave 'mov print_failed(), lost' 'mov 0, lost'
    row loud leave 'mov eprint_failed(), lost' 'mov 0, lost'
    row loud leave 'if lost != 0 && output_done = 0 {' 'if lost != 0 {'
    row loud leave 'if upgraded != 0 {' 'if upgraded = 0 {'
    row loud hold_closed 'mov ask open("/dev/null", way), _' ''
    row loud hold_closed 'if fd = 0 { mov 1, way }' ''
    row loud hold_closed 'mov 0, way' 'mov 1, way'
    row loud hold_closed 'cmp 3, fd' 'cmp 1, fd'
    row loud hold_closed 'cmp 3, fd' 'cmp 2, fd'
    row loud start 'call hold_closed()' ''
    row loud upgrade_report 'mov path0, upgraded' ''
    # Of the lines that use a variable 20 are named, and then how many more
    row loud describe_variable 'cmp LINES_NAMED, i' 'cmp 19, i'
    row loud describe_variable 'cmp LINES_NAMED, i' 'cmp n, i'
    row loud describe_variable 'if n > LINES_NAMED {' 'if n >= LINES_NAMED {'
    row loud describe_variable 'if n > LINES_NAMED {' 'if i > n {'
    row loud describe_variable 'sub LINES_NAMED, k' ''
    # Every library of a circle is named, and a message is whole
    row loud cycle_text 'mov b.p, raw' 'mov b.p, raw ~~ mov 0, raw[2047]'
    row header fail_text 'cmp 0, q[i]' 'cmp 2047, i ~~ jge break ~~ cmp 0, q[i]'
    row loud header_again 'mov 1, output_done' ''
    row loud header_again 'if lost != 0 { call cannot_write(path0) }' ''
    # A header there is nothing to take from
    row header header_run 'if names_used.n = 0 { call nothing_made() }' ''
    row header header_run 'if names_used.n = 0 { call nothing_made() }' 'if left.length > 0 { call nothing_made() }'
    row header nothing_made "if place[0] != '/' {" "if place[0] = '/' {"
    row header nothing_made 'if left.length > 0 {' 'if left.length = 0 {'
    row header nothing_made 'add 1, at                  # without its #' ''
    # A loop inside others, 5,000 deep, and div with decimals
    # These three do not spin: each loop doubles the work of the ones inside it, and that
    # is the mistake.  So they must end with 152: tests/loops18.j10 takes them over 40 s
    # of the processor, a good copy 0.06 s, and self/xtest.sh allows 2 s.
    row 152:deep walk_loop 'if at > 0 { mov start_settled(w0, s0, fall, top), known }' ''
    row 152:deep walk_loop 'if at > 0 && known = 0 { call keep_settled(w0, s0, fall, top) }' ''
    row 152:deep walk_loop 'if quiet = 0 {' 'if quiet >= 0 {'
    # This one settles again what is settled, which doubles nothing: 1,000 loops take it
    # over 10 s of the processor, a good copy 0.1 s, and self/xtest.sh allows 2 s.
    row 152:deep walk_loop 'if known = 0 || quiet != 0 {' 'if known >= 0 {'
    # A value that not every path writes: the note of the path, and the message
    row deep raise_top 'if made.top != 0 && made.top <= line { return }' 'if made.top != 0 { return }'
    row deep carry_top 'if from.firm = GAP_MAYBE { mov from.before, from }' ''
    row deep carry_top 'call raise_top(made0, from.top, from.top_is)' ''
    row deep carry_top 'call raise_top(made0, from.line, word)' ''
    row deep side_gap 'if lacks != 0 { mov WAY_TRUE, made.way }' ''
    row deep side_gap 'if lacks != 0 { mov WAY_ENTERS, made.way }' ''
    row deep side_gap 'call carry_top(made, gap0)' ''
    row deep round_gap 'call carry_top(made, gap0)' ''
    row deep firm_gap 'mov wrote0, made.wrote' ''
    row deep firm_gap 'call carry_top(made, gap0)' ''
    row deep before_meeting 'call raise_top(made, meet0.top, meet0.top_is)' ''
    row deep make_meet 'if inner.line = s0.else_line { mov ELSE_GOES_ON, made.has_else }' ''
    row deep make_meet 'mov n, made.head' ''
    row deep note_chain 'if inner.line != s0.else_line { return }' ''
    row deep note_chain 'mov n, w0.chain_line' ''
    row deep one_empty 'if gap0.firm = GAP_FIRM { return }' ''
    row deep one_empty 'if kind0 = MEET_LEAVE && gap0 != 0 {' 'if kind0 = 99 && gap0 != 0 {'
    row deep both_empty 'if two0.line < one0.line { mov two0, lower }' ''
    row deep both_empty 'if firm1 = GAP_FIRM || two0 = 0 { return }' 'if firm1 = 99 || two0 = 0 { return }'
    row deep meet_gaps 'if kind1 = R_LOST || kind2 = R_LOST {' 'if kind1 = R_LOST && kind2 = R_LOST {'
    row deep meet_gaps 'if gap1 != last1 || gap2 != last2 {' 'if gap1 != last1 {'
    row deep mark_leaving 'if way0 = WAY_NOT_YET && left != 0 { continue }' ''
    row deep mark_leaving 'if way0 = WAY_BREAK && left != 0 {' 'if way0 = WAY_BREAK && left = 9 {'
    row deep mark_leaving 'call carry_top(kept, was)' ''
    row deep mark_leaving 'if was = 0 { mov made, plain }' 'mov made, plain'
    row deep outside_loop 'if cur.head = gap0.round_of { return }' ''
    row deep drop_maybes 'if old.firm != GAP_MAYBE { continue }' 'continue'
    row deep fit_gaps 'if firm = GAP_FIRM { continue }' ''
    row deep fit_gaps 'call carry_top(kept, was)' ''
    row deep fit_gaps 'if s0.jump_id = JMP_JE { mov WAY_FIT_JE, way0 }' ''
    row deep fit_gaps 'if s0.jump_id = JMP_JE { mov fall, bare }' ''
    row deep own_gaps 'if st0.gaps != 0 { call copy_bytes(made, st0.gaps as *u8, GAPS_SIZE) }' ''
    row deep tell_empty 'if yes = 0 {' 'if yes = 9 {'
    row deep tell_empty 'if gap0.top != gap0.line { call eprint(" on line ", gap0.top) }' ''
    row deep tell_empty 'if way0 = WAY_BREAK { call eprint(", or before the break") }' ''
    row deep tell_empty 'if gap0.head != 0 { lea t_else_if, word }' ''
    row deep put_back 'if held.line >= from_line { mov R_GOOD, was }' ''
    row deep put_back 'if was != R_EMPTY { call set_gap(state, regn, w0.old_words) }' ''
    row deep walk_loop 'mov same_gaps(nxt, top), y' ''
    row deep walk_loop 'if w0.explain != 0 { call drop_maybes(nxt) }' ''
    row deep walk_loop 'if s0.bottom_id >= 0 { call mark_leaving(w0, endst, WAY_NOT_YET, cur, line0) }' ''
    row deep walk_loop 'call mark_leaving(w0, taken, WAY_NO_ROUNDS, cur, line0)' ''
    row deep walk_leave 'if w0.explain != 0 { call mark_leaving(w0, taken, WAY_BREAK, ls, line0) }' ''
    row deep walk_block 'if q = 0 && w0.explain = 0 {' 'if q = 0 {'
    row deep taken_name 'if reg0 = d0.result_reg {' 'if reg0 = 99 {'
    row deep taken_name 'if reg0 = REG_NONE {' 'if reg0 = 99 {'
    row deep taken_name 'if d0.has_result != 0 && d0.result_name != 0 { mov eq(d0.result_name, name0), yes }' ''
    row deep start_settled 'lea entry0.notes, base' 'lea top0.notes, base'
    row deep start_settled 'if y = st1.saved_stamp[i] {' 'if y != st1.saved_stamp[i] {'
    row settled start_settled 'mov y, top0.saved_stamp[i]' ''
    row settled_line start_settled 'mov equal_state(was.entry, entry0), y' 'mov 1, y'
    row settled_line equal_state 'cmp SLOT_N, i' 'cmp 0, i'
    row settled start_settled 'if was.head = s0 {' 'if was.head != 0 {'
    row deep check_depth 'if depth > MAX_DEPTH {' 'if depth >= MAX_DEPTH {'
    row deep join 'if b != 0 && b.depth > depth { mov b.depth, depth }' ''
    row deep join 'add nesting, depth' ''
    row deep join 'mov depth, e.depth' ''
    row deep join 'inc depth' 'if b != 0 { inc depth }'
    row deep parse_sizeof_expr 'mov eln, ee.depth' ''
    row deep parse_base 'call deeper(ln)' ''
    row deep parse_place 'call deeper(brline)' ''
    row deep cond_term 'call deeper(ln)' 'cmp 0, ln'
    row deep cond_term 'dec nesting' ''
    row deep open_block 'call deeper(ln)' ''
    row deep open_block 'dec nesting' ''
    row deep parse_else 'call deeper(ln)' ''
    row deep parse_braces 'call deeper(eln)' ''
    row deep work_on 'if working > MAX_DEPTH {' 'if working >= MAX_DEPTH {'
    row deep eval_expr 'inc working' ''
    row deep eval_expr 'dec working' ''
    row deep eval_expr 'if k = E_NUM || k = E_NAME || k = E_LEN {' 'if k = E_NUM || k = E_LEN {'
    row deep layout_struct 'call work_on(path0, sname, line)' ''
    row deep layout_struct 'dec working' ''
    row deep const_value 'call work_on(path0, nm, line)' ''
    row deep check_div 'if y != 0 { call whole_only(path0, line, s0, cur) }' ''
    row deep only_moves 'if y != 0 { return }' 'if y != 9 { return }'
    row deep whole_only 'mov 64, bits' 'mov 32, bits'
    row deep whole_only 'mov ty.bits, bits via rax' ''
    # A system call's arguments, in an order that loses none
    # Loads that wait behind one that goes first: counted, or r11 is not seen to change
    row check:carry needs_carrier 'lea moves[pick], mq via rax' 'lea moves[n0], mq via rax'
    row args next_move 'if reads_it = circle0 {' 'if circle0 = 0 || reads_it = 1 {'
    row args next_move 'if isr = pass {' 'if pass = 0 {'
    row args swap_regs 'mov b, pl.addr_reg' 'mov a, pl.addr_reg'
    row args swap_regs 'if pl.addr_reg = b { mov a, pl.addr_reg }' ''
    row args swap_regs 'if pl.reg = b { mov a, pl.reg }' ''
    row args at_home 'inc w.nlast' ''
    row args put_move 'if m0.v.pl.kind = P_REG { mov 64, w }' ''
    row args drop_move 'mov w.wait[n], m' 'mov w.wait[0], m'
    row argslib take_move 'mov sym_name(p0, te.name, te.is_public), nm' 'mov te.name, nm'
    # The data, buffers and text sections
    row data put_item 'if a0.kind = A_STRING {' 'if a0.kind = 99 {'
    row data put_item 'if te != 0 {' 'if size0 = 99 {'
    row data start_walk 'inc lo0.strings' ''
    row data start_walk 'if te != 0 { mov 1, te.used }' ''
    row data take_move 'mov 1, te.used' ''
    row data stack_as_reg 'mov 1, te.used' ''
    row data put_texts 'if ent.used != 0 || lo0.alone != 0 || lo0.all != 0 {' 'if i >= 0 {'
    row data put_data 'call put_head(nm, whole, size)' 'call put_head(nm, size, size)'
    row argslib put_texts 'if ent.used != 0 || lo0.alone != 0 || lo0.all != 0 {' 'if ent.used != 0 {'
    row argslib put_data 'mov sym_name(p0, ent.name, ent.is_public), nm' 'mov ent.name, nm'
    row argslib put_bufs 'mov sym_name(p0, ent.name, ent.is_public), nm' 'mov ent.name, nm'
    # Starting values for structs
    row vals start_walk 'if y = 1 { break }' 'if j = i { break }'
    row vals start_walk 'if y = 1 { break }' 'if (y = 1 && what0 != START_COUNT) || (j = i && what0 = START_COUNT) { break }'
    row vals start_walk 'call start_walk(lo0, one, fty, what0)' 'if one != 0 { call start_walk(lo0, one, fty, what0) }'
    row vals start_walk 'call ginst(".zero")' 'call ginst(".zero -1 +")'
    row vals start_walk 'if te != 0 { mov 1, te.used }' ''
    row vals count_starts 'if ent.top != 0 {' 'if ent.top != 0 && ent.has_items = 1 {'
    row vals put_data 'mov type_align(p0, ent.type), size' 'mov 1, size'
    row vals check_fields 'mov eq(one.field, nm), y' 'mov 0, y'
    row vals check_fields 'if v0.n > 0 && one.field = 0 {' 'if v0.n < 0 {'
    row vals check_items 'if one.field != 0 {' 'if cnt < 0 {'
    row vals check_one_value 'if te != 0 && a0.negative = 0 && a0.npath = 0 && a0.as_type = 0 { return }' 'if te != 0 { return }'
    row vals each_data 'if ent.has_items = 1 {' 'if ent.has_items = 2 {'
    row vals path_text 'mov say5(up, ".", at0.name, 0, 0), s' 'mov say5(up, "", at0.name, 0, 0), s'
    row vals names_in_start 'if v0.braced = 0 {' 'if v0.braced = 0 && v0.field = 0 {'
    row vals walk_vars 'if cur.top != 0 { call names_in_start(cur.top) }' ''
    row vals uses_in 'if in_data = 1 && w.after' 'if in_data = 9 && w.after'
    row vals uses_in " && w.before != ':'" ''
    row vals uses_in " && w.before != '*'" ''
    row vals parse_braces 'mov eln, one.line via rax' 'mov v0.line, one.line via rax'
    row vals parse_braces 'if ap.kind = A_LEN && named = 0 { mov 1, flag }' ''
    row vals parse_braces 'if flag = 0 && k != T_EOF {' 'if k != T_EOF {'
    row vals parse_start "if ty.letter = 's' { mov 1, empty }" 'mov 1, empty'
    row vals parse_start 'if top.arg.kind = A_STRING && words = 0 {' 'if top.arg.kind = 99 {'
    row vals parse_start " && ty.letter != 'a'" ''
    row vals parse_start " && ty.letter != 's'" ''
    row vals parse_start ' && words = 0 && ty' ' && words >= 0 && ty'
    # trap
    row trap lower_block 'call gop0("ud2")' ''
    row trap lower_block 'call gop0("ud2")' 'call gop0("int3")'
    row trap lower_block 'if k = S_TRAP {' 'if k = S_TRAP && lo0.tests = 0 {'
    row trap lower_branch 'call lower_cond(lo0, atp, s0.cond, 0, to)' 'if s0.body.n != 1 { call lower_cond(lo0, atp, s0.cond, 0, to) }'
    row forms leaves 'if k = S_RETURN || k = S_TRAP {' 'if k = S_RETURN {'
    row trap walk_stmt 'mov unreachable(), out' 'mov st0, out'
    row trap var_block 'if k = S_OP { call var_op(w0, s0) }' 'if k = S_OP && b0.n != 2 { call var_op(w0, s0) }'
    row trap parse_statement 'mov is_word("trap"), y' 'mov 0, y'
    row trap parse_statement 'call expect_stmt_end("trap")' ''
    # ask
    row ask callee_of 'if s0.is_ask != 0 {' 'if s0.is_ask = 9 {'
    row ask callee_of 'mov find_decl(p0, s0.callee), cal' 'mov 0, cal'
    row askc c_has 'mov eq(nm0, "exit"), yes' 'mov 0, yes'
    row ask place_call 'if y != 0 { call ask_exit(prog, d0, s0) }' ''
    row ask place_call 'if cal = 0 { call check_asked(prog, s0, cal) }' ''
    row ask place_call 'call old_call(prog, s0, 0)' ''
    row ask place_call 'if y = 0 && s0.is_ask = 0 { call check_asked(prog, s0, cal) }' ''
    row ask place_test_call 'preserve rdi, rsi, rdx, rcx { call old_call(p, s, 1) }' ''
    row ask ask_exit 'if p0.any_c != 0 {' 'if p0.is_lib = 0 {'
    row ask reach_from 'if prog.any_c != 0 {' 'if nexit = 99 {'
    row ask reach_from 'if prog.any_c != 0 {' 'if nexit > 0 {'
    row ask verb 'if y = 0 {' 'if y < 9 {'
    row ask two_calls 'if a.is_ask != 0 { lea t_ask_sp, one }' ''
    row ask two_calls 'if b.is_ask != 0 { lea t_ask_sp, two }' ''
    row ask two_calls 'call old_call(p0, a, 1)' ''
    row ask two_calls 'call old_call(p0, b, 1)' ''
    row ask check_test 'if c0.left.kind = A_CALL && c0.right.kind = A_CALL { call two_calls(prog, c0) }' ''
    row ask names_in_call 'if dc = 0 { call name_missing(nm, line0) }' ''
    row ask names_in_call 'if s0.is_ask != 0 {' 'if s0.is_ask = 9 {'
    row users uses_in "if w.before = 'a' && w.after = '(' && i > 0 {" "if w.before = 'b' {"
    row users uses_in "if w.before = 'a' && w.after = '(' && i > 0 {" "if w.after = '(' && i > 0 {"
    row users uses_in 'if y = 1 { break }' 'mov 0, y'
    row users uses_in 'if y = 1 { break }' 'break'
    row users uses_in 'jne break' ''
    row ask at_ask 'if y = 0 { mov 1, y } else { mov 0, y }' 'mov 1, y'
    row ask parse_op 'mov 1, slot.dropped' ''
    row ask at_asks 'if y = 1 { mov 0, y } else { mov 1, y }' 'mov 1, y'
    row ask ask_list 'if flag = 1 {' 'if flag = 9 {'
    row ask check_ask_list 'if sc.never_returns != 0 && in_asm0 = 0 {' 'if sc.never_returns != 0 {'
    row ask check_ask_list 'if sc.never_returns != 0 && in_asm0 = 0 {' 'if in_asm0 = 9 {'
    row ask ask_for 'mov 1, flags[i]' ''
    row ask ask_for 'if hand != 0 {' 'if hand = w0 as *Decl {'
    row ask ask_for 'if d0.nasked = 0 {' 'if d0.nasked = 99 {'
    row ask ask_apply 'if y != 0 { return }' ''
    row ask ask_apply 'mov 0, w0.by' ''
    row ask ask_call 'if cal.never_returns = 0 { call ask_for(w0, s0.callee, s0.line) }' 'call ask_for(w0, s0.callee, s0.line)'
    row ask ask_call 'call ask_apply(w0, cal, s0.line, home)' ''
    row ask ask_call 'call ask_apply(w0, cb, s0.line, home)' ''
    row ask ask_call 'mov 0, w0.handed' ''
    row ask ask_cond 'call ask_cond(w0, kids[i])' ''
    row ask ask_cond 'if inner != 0 { call' 'if inner = w0 as *Stmt { call'
    row ask ask_block 'if sc.never_returns = 0 { call ask_for(w0, sc.name, s0.line) }' ''
    row ask ask_block 'if sc.never_returns = 0 { call ask_for(w0, sc.name, s0.line) }' 'call ask_for(w0, sc.name, s0.line)'
    row ask ask_block 'lea s0.other, bp' 'lea s0.body, bp'
    row ask check_asks 'if y != 0 { return }' ''
    row ask warn_asks 'if flags[i] = 0 {' 'if flags[i] = 9 {'
    row ask public_asks 'if y < 0 { mov nm, best }' ''
    row ask merge_reg 'mov ask_union(a0.asks, b0.asks), xs' 'mov a0.asks, xs'
    row ask merge_reg 'mov ask_union(a0.asks, b0.asks), xs' 'mov b0.asks, xs'
    row ask read_name 'call ask_seen(ri.asks)' ''
    row ask walk_asm 'call ask_seen(ri.asks)' ''
    row ask write_reg 'mov 0, ri.asks' ''
    row ask walk_call 'if s0.dropped != 0 || (' 'if ('
    row ask walk_call 's0.has_dest != 0 && dest_reg = REG_NONE' 'dest_reg = REG_NONE'
    row ask same_reg 'if a.asks != b.asks {' 'if ka = 99 {'
    row ask ask_union 'if y = 0 { mov ask_more' 'if y = 9 { mov ask_more'
    row ask check_results 'lea s0.other, bp' 'lea s0.body, bp'
    row ask warn_asks 'call add_note(p0, one.line, N_ASKS, i, one.name, d0)' ''
    row ask old_call 'if y != 0 { return }' ''
    row ask old_call 'if sc = 0 { return }' 'if sc != 0 { return }'
    row ask old_call 'lea t_if_sp, before' ''
    row ask old_call 'lea t_return_sp, before' ''
    row ask old_call 'lea t_mov_sp, before' ''
    row ask old_call 'lea t_comma_x, after' ''
    row ask ask_list 'if fn = block { lea t_this_asm, fn }' ''
    row ask check_asm_decl 'ad.nasked = 0 && fn0.never_returns = 0' 'ad.nasked = 0'
    row ask check_asm_decl 'if y = 0 { mov asm_asks(s0), y } else { mov 0, y }' 'mov asm_asks(s0), y'
    row ask asm_asks 'mov 1, inside' ''
    row ask asm_asks 'mov 0, first' ''
    row ask asm_kernel 'size = 7' 'size > 6'
    row ask asm_kernel 'if yes = 0 { return 0 }' ''
    # jp10 upgrade and jp10 asks
    row upgrade parse_contract 'mov ln, d.under via rax' ''
    row upgrade grow_asks 'mov 1, grown' ''
    row upgrade upgrade_report 'mov p0, growing' ''
    row upgrade old_call 'if p0 = growing {' 'if growing != 0 {'
    row upgrade upgrade_report 'if y32 != 0 {' 'if y32 = 1 {'
    row upgrade upgrade_report 'if p0.is_lib != 0 && d.is_public != 0 { mov 1, told }' 'if p0.is_lib != 0 { mov 1, told }'
    row upgrade upgrade_report 'mov HOLD_NONE, hold_on' ''
    row upgrade upgrade_report 'mov file_replace(path0, fresh.p, fresh.length), y' 'mov file_write_all(path0, fresh.p, fresh.length), y'
    row upgrade add_change 'if prev.at <= at0 { break }' 'break'
    row upgrade asks_lines "if y >= 2 && src0[y - 2] = '\r' { mov 1, tail }" ''
    row upgrade asks_lines 'if d0.clauses = 0 { call buf_add(bs, "    ") }' ''
    row upgrade asks_lines 'if y > 100 {' 'if y > 101 {'
    row upgrade asks_lines 'if y > 100 {' 'if y > 99 {'
    row upgrade asks_lines 'if one.line != 0 { continue }' ''
    row upgrade asks_lines 'if y >= 0 { continue }' 'if y < 0 { continue }'
    row upgrade changed_text 'inc line' ''
    row upgrade changed_text "if src0[k - 1] != ' ' && src0[k - 1] != '\t' { break }" "if src0[k - 1] != ' ' { break }"
    row upgrade word_of 'mov word_before(src0, end0, "return"), y' 'mov 0, y'
    row upgrade word_of 'mov word_before(src0, end0, row.name), y' 'mov 0, y'
    row upgrade word_of 'mov word_before(src0, end0, "call"), y' 'mov 0, y'
    row upgrade changed_text 'call said_change(out, path0, line, one.name, word, 1)' ''
    row upgrade ask_for 'if growing != 0 {' 'if i = 99 {'
    row upgrade old_call 'if p0 = growing && test0 = 0 {' 'if p0 = growing {'
    row upgrade old_call 'if p0 = growing && test0 = 0 {' 'if test0 = 99 {'
    row upgrade count_block 'if s0.kind = S_IF { call count_cond' 'if s0.kind = 99 { call count_cond'
    row upgrade count_block 'if j = 0 {' 'if j = 99 {'
    row upgrade count_block 'call count_ask(sc, file0)' ''
    row upgrade count_block 'if y != 0 {' 'if y = 9 {'
    row upgrade count_call 'if first.any_c != 0 && s0.is_ask = 0 && cal.never_returns != 0 {' 'if first.any_c = 9 {'
    row upgrade count_call 'if first.any_c != 0 && s0.is_ask = 0 && cal.never_returns != 0 {' 'if p0.is_c != 0 && s0.is_ask = 0 && cal.never_returns != 0 {'
    row upgrade asks_report 'if y = 0 { continue }' ''
    row upgrade asks_report 'mov saw_reach(d), y' 'if k != 0 { mov 0, y } else { mov 1, y }'
    row upgrade asks_report 'mov 2, one.by_check' 'mov 1, one.by_check'
    row upgrade checks_of 'return lo.checked' 'return 1'
    row upgrade ask_file_list 'if kids[0] = p0 { return }' ''
    row upgrade count_ask 'if y <= 0 { break }' 'break'
    row upgrade put_file 'if y = 0 {' 'if path0 != 0 {'
    row upgrade put_blind 'if left = 0 { call print_text(" and ") } else { call print_text(", ") }' 'call print_text(", ")'
    row upgrade put_blind 'add y, left' 'inc left'
    # jp10 notes, behind its switch
    row notes mark_called 'if d.called != 0 && to.called = 0 {' 'if to.called = 0 {'
    row notes mark_called 'mov d.is_public, d.called via rcx' 'mov 1, d.called'
    row notes list_files 'if y != 0 { return }' ''
    row notes list_files 'if p0.is_lib != 0 { return }' ''
    row notes var_address_taken 'if ro0 != 0 || w0.marks != 0 { call var_read(w0, nm, line0) }' 'if ro0 != 0 { call var_read(w0, nm, line0) }'
    row notes var_op 'if w0.marks != 0 { mov s0.flags_used, k }' ''
    row notes check_jump 'mov 1, setter.flags_used' ''
    row notes var_block 'if w0.marks != 0 { call var_read(w0, nm, line0) }' ''
    row notes mark_line 'if y != 0 { mov 1, all_read }' ''
    row notes mark_line 'if y != 0 { mov 1, dv.is_read }' ''
    row notes mark_line 'if y != 0 { mov 1, bu.is_read }' ''
    row notes mark_line 'if y != 0 { call note_edge(d0, dc) }' ''
    row notes mark_line 'if y != 0 { call note_edge(d0, dc) }' 'if y != 0 { mov 1, dc.called }'
    row notes note_data 'if dv.is_read = 0 && dv.is_public = 0 {' 'if dv.is_read = 0 {'
    row notes note_data 'if bu.is_read = 0 && bu.is_public = 0 {' 'if bu.is_read = 9 {'
    row notes note_names 'if slot.is_read = 0 {' 'if slot.is_read = 9 {'
    row notes name_marked 'if y != 0 { mov 1, slot.is_read }' ''
    row notes name_marked 'if y != 0 { mov 1, ent.is_used }' ''
    row notes note_libs 'if p0.is_lib = 0 {' 'if p0.is_lib = 9 {'
    row notes note_libs 'if p0.is_lib = 0 {' 'if p0.is_lib != 9 {'
    row notes note_libs 'if y = 0 { continue }' ''
    row notes note_after 'sub b.line, d' 'mov 0, d'
    row notes note_after 'sub b.nth, d' 'mov 0, d'
    row notes take_notes 'if y = 0 { continue }' ''
    # the notes: sorted, none compared with all before it, and two the same end jp10 with an internal error
    row notes warn_regs 'N_CHANGES, i, rnm, d0' 'N_CHANGES, 0, rnm, d0'
    row notes warn_vars 'add REG_N, y' ''
    row notes take_notes 'mov sort_records(sorted as *u8, kept, sizeof(Note), keys, 4), y' 'mov 0, y'
    row notes take_notes 'mov sort_records(sorted as *u8, kept, sizeof(Note), keys, 4), y' 'mov sort_records(sorted as *u8, kept, sizeof(Note), keys, 2), y'
    row notes take_notes 'if apart = 0 {' 'if apart != 0 {'
    row notes take_notes 'inc kept' 'mov kept, j ~~ loop { ~~ dec j ~~ jl break ~~ mov sorted, prev ~~ lea prev[j], prev ~~ mov note_after(one, prev), apart ~~ if apart = 0 { break } ~~ } ~~ inc kept'
    row notes note_warn 'if hold_on = HOLD_NONE { return }' ''
    row notes place_funcs 'if hold_on != HOLD_NONE { mov hold0, hold_on }' 'mov hold0, hold_on'
    row notes place_funcs 'if hold_on != HOLD_NONE { mov 0, hold_on }' 'mov 0, hold_on'
    row notes note_names 'mov NAMES_LOCAL, name_mode' 'mov NAMES_LIBRARY, name_mode'
    row notes names_in_call 'if skip = 1 && name_mode = NAMES_LIBRARY { call name_used("print_end", line0) }' ''
    row notes name_returned 'if ent.reg = regn { mov 1, ent.is_used }' ''
    row notes name_returned 'if ent.reg = regn { mov 1, ent.is_used }' 'mov 1, ent.is_used'
    row notes start 'if nnotes > 1 { call eprint(nnotes, " notes\n") }' 'if nnotes > 1 { call print(nnotes, " notes\n") }'
    row notes start 'if nnotes = 1 { call eprint("1 note\n") }' 'if nnotes = 1 { call eprint("1 notes\n") }'
    row notes start 'if runs = 0 { call take_notes(prog) }' ''
    # The note on asm blocks: nested ones, own libraries, those of JP10, 20 places, no error
    row notes asm_in_block 'lea s.other, inner' 'lea s.body, inner'
    row notes asm_in_block 'if nasm <= PLACES_NAMED {' 'if nasm < PLACES_NAMED {'
    row notes asm_in_file 'if y != 0 { return }' ''
    row notes from_jp10 'if dev = stat_lib[1] { mov 1, yes }' ''
    row notes from_jp10 'if dev = stat_lib[1] { mov 1, yes }' 'mov 1, yes'
    row notes asm_note 'call asm_in_file(kids[i])' ''
    row notes asm_note 'call asm_in_libs(p0, p0)' ''
    row notes asm_in_libs 'if k = top0.n_child { call asm_in_file(one) }' 'call asm_in_file(one)'
    row notes asm_note 'sub PLACES_NAMED, more' 'sub 21, more'
    row notes asm_note 'if nasm = 1 { lea t_block, word }' ''
    row notes asm_note 'mov print_failed(), y' 'mov 0, y'
    # A call in a test
    row ask at_call 'if yes = 1 { return }' ''
    row calltest add_kid 'if kidp.has_call != 0 { mov 1, cc.has_call }' ''
    row calltest test_callee 'mov stmts[last - 1], s' 'mov stmts[0], s'
    row calltest resolve 'if st.result_as != 0 { call apply_as(prog, out0, st.result_as, line0) }' ''
    row calltest place_test_call 'if cal.never_returns != 0 {' 'if cal.never_returns = 99 {'
    row calltest place_test_call 'if cal.has_result = 0 {' 'if cal.has_result = 99 {'
    row calltest check_test_clash 'call result_clash(path0, c0, pap, pbp, R11)' ''
    row calltest check_test_xclash 'call result_clash(path0, c0, pap, pbp, XMM15)' ''
    row calltest chain_test 'if c0.kind = C_AND || c0.has_call != 0 {' 'if c0.kind = C_AND {'
    row calltest names_in_cond 'if inner != 0 { call names_in_call(inner) }' ''
    row calltest var_cond 'call var_call(w0, inner)' ''
    row calltest walk_test 'if inner != 0 { call walk_test_call(w0, st0, inner) }' ''
    row calltest walk_test 'if c0.left.kind != A_CALL { call read_place(w0, st0, pap, line0) }' ''
    row calltest walk_test 'if c0.left.kind != A_CALL { call read_place(w0, st0, pap, line0) }' 'if inner = 0 { call read_place(w0, st0, pap, line0) }'
    row calltest walk_test 'if c0.right.kind != A_CALL { call read_place(w0, st0, pbp, line0) }' 'if inner = 0 { call read_place(w0, st0, pbp, line0) }'
    row calltest walk_test 'if w0.if_calls != 0 {' 'if w0.if_calls = 99 {'
    row calltest walk_test_call 'if after != st0 { call copy_state(st0, after) }' ''
    row calltest out_slots_n 'if k = S_IF { mov cond_slots_n(p0, s0.cond, d0, f0), part }' ''
    row calltest cond_slots_n 'if n > most { mov n, most }' 'mov n, most'
    row calltest lower_test 'call lower_block(lo0, bp, 0)' ''
    row calltest lower_test 'call emit_call(lo0.p, lo0.fd, inner)' ''
    # else if and the warning about a long one
    row elseif lower_branch 'call put_jump(lo0, n, "jmp", end)' ''
    row elseif lower_branch 'call put_jump(lo0, n, "jmp", end)' 'call put_jump(lo0, n, "jmp", other)'
    # The line of the jump: that of the else, or of the label before it
    row elseif lower_branch 'mov lo0.loc, n' 'mov s0.else_line, n'
    row elseif lower_branch 'mov lo0.loc, n' 'mov lo0.line, n'
    # Its line for an empty block only, and only after a jump: that of the else
    row elseif lower_branch 'mov lo0.loc, n' 'if s0.body.n > 0 { mov lo0.loc, n } else { mov s0.else_line, n }'
    row elseif lower_branch 'mov lo0.loc, n' 'if s0.kind = S_IF { mov lo0.loc, n } else { mov s0.else_line, n }'
    row elseif parse_else 'if inner.has_else != 0 { mov inner.other.close_line, ln }' ''
    row elseif parse_else 'mov ln, bb.close_line' ''
    row elseif check_chain 'if n < CHAIN_LONG { return }' 'if n < 4 { return }'
    row elseif check_chain 'if n < CHAIN_LONG { return }' 'if n < 6 { return }'
    row elseif check_chain 'mov chain_test(ch, c1), y' 'mov 1, y'
    row elseif check_chain 'mov s0.cond, c1' 'mov cur.cond, c1'
    row elseif place_stmt 'if s0.in_chain = 0 {' 'if s0.in_chain >= 0 {'
    row elseif chain_test 'if c0.kind = C_AND || c0.has_call != 0 {' 'if c0.has_call != 0 {'
    row elseif chain_test 'if reg.kind != P_REG || num.kind != P_CONST { return }' 'if num.kind != P_CONST { return }'
    row elseif chain_test "if ty.letter = '*' || ty.letter = 'f' { return }" "if ty.letter = 'f' { return }"
    row elseif chain_test 'if reg.reg != ch0.reg { return }' ''
    row elseif chain_block 'if b0.n != 1 {' 'if b0.n = 0 {'
    row elseif chain_block 'mov same_place(one, two), yes' 'mov 1, yes'
    row elseif chain_block 'mov eq(one.name, two.name), yes' 'mov 1, yes'
    row elseif same_place 'if a.base != b.base || a.disp != b.disp { return }' 'if a.base != b.base { return }'
    row elseif chain_block 'if value.kind != P_CONST {' 'if value.kind = 99 {'
    # Two places that are one
    # What borrows r11, what to do for a value in it, and when the call stays the reason
    row lists borrow_reg 'if info.kind = R_LOST && info.line = line {' 'if info.kind = R_LOST && info.line = 0 {'
    row lists borrow_reg 'if info.kind = R_LOST && info.line = line {' 'if info.kind = R_LOST {'
    row lists borrow_reg 'if reason = BY_CALL || reason = BY_ARGS || reason = BY_CARRY {' 'if reason = BY_ARGS || reason = BY_CARRY {'
    row lists borrow_reg 'if reason = BY_CALL || reason = BY_ARGS || reason = BY_CARRY {' 'if reason = BY_CALL || reason = BY_CARRY {'
    row lists borrow_reg 'if reason = BY_CALL || reason = BY_ARGS || reason = BY_CARRY {' 'if reason = BY_CALL || reason = BY_ARGS {'
    row lists borrow_reg 'call lose_reg(w, st, r, line, by, callee, 1)' 'call lose_reg(w, st, r, line, by, callee, 0)'
    row lists borrow_reg 'if r = R11 && why != 0 {' 'if r = 99 && why != 0 {'
    row lists note_borrow 'mov newest, borrow.older' 'mov 0, borrow.older'
    row lists borrow_on 'cmp line, borrow.line' 'cmp 0, borrow.line'
    row lists why_address 'if pl.base = AB_LOAD {' 'if pl.base = 99 {'
    row lists why_address 'if index.kind = P_MEM {' 'if index.kind = 99 {'
    row lists why_address 'if type.bits < 64 {' 'if type.bits < 32 {'
    row lists why_own_work 'if left.kind = P_MEM && right.kind = P_MEM {' 'if left.kind = 99 && right.kind = P_MEM {'
    row lists why_own_work 'if row != 0 && row.kind = IK_COMPARE {' 'if row = 0 {'
    row lists why_own_work 'if type_bits(right.ty) = 8 {' 'if type_bits(right.ty) = 9 {'
    row lists why_own_work 'if right.kind = P_MEM {' 'if right.kind = 99 {'
    row lists why_own_work '} else if type_letter(left.ty) = '"'"'u'"'"' {' '} else if type_letter(left.ty) = '"'"'i'"'"' {'
    row lists why_own_work '} else if same_bits(left, right) = 0 {' '} else if same_bits(left, right) = 1 {'
    row lists why_own_work 'if left.is_decimal != 0 {' 'if left.is_decimal = 0 {'
    row lists why_division 'if bits < work_bits {' 'if bits < 0 {'
    row lists why_division 'mov 32, work_bits' 'mov 64, work_bits'
    row lists why_division 'if place_uses_reg(left, RAX) != 0 || place_uses_reg(left, RDX) != 0 {' 'if place_uses_reg(left, RAX) != 0 {'
    row lists why_division 'if place_uses_reg(left, RAX) != 0 || place_uses_reg(left, RDX) != 0 {' 'if place_uses_reg(left, RDX) != 0 {'
    row lists why_division 'if left.kind = P_REG {' 'if left.kind = P_MEM {'
    row lists why_division 'if why_address(left, why0) != 0 { return }' ''
    row lists why_division 'if (i = 0 && bits != size) || (i = 1 && bits != rest_bits) {' 'if i = 1 && bits != rest_bits {'
    row lists why_division 'if (i = 0 && bits != size) || (i = 1 && bits != rest_bits) {' 'if i = 0 && bits != size {'
    row lists why_line 'if own != 0 {' 'if own = 9 {'
    row lists why_line 'if why_address(left, why0) != 0 { return }' ''
    row lists why_line 'if line0.nops = 2 { call why_address(right, why0) }' ''
    row lists why_test 'jz {' 'jnz {'
    row lists why_test 'if type_bits(value_at.ty) = 64 && fits_imm32(number_at.negative, number_at.value) = 0 {' 'if type_bits(value_at.ty) = 9 {'
    row lists why_test 'if left.kind != P_CONST {' 'if left.kind = 99 {'
    row lists why_test 'if same_bits(left, right) = 0 {' 'if same_bits(left, right) = 9 {'
    row lists why_test 'if left.kind = P_MEM && right.kind = P_MEM {' 'if left.kind = P_MEM && right.kind = 99 {'
    row lists why_test 'if place_is_decimal(left) = 0 && place_is_decimal(right) = 0 {' 'if place_is_decimal(left) != 9 {'
    row lists why_test 'if why_address(left, why0) != 0 { return }' ''
    row lists if_scratch 'jz { and 3, y }' ''
    row lists if_scratch 'jz { or 4, bits }' ''
    row lists lose_if_scratch 'jz { mov BY_IF_DECIMAL, why }' ''
    row lists lose_if_scratch 'call borrow_reg(w0, st0, XMM15, line0, BY_IF_DECIMAL, 0, 0)' 'call borrow_reg(w0, st0, XMM15, line0, BY_IF, 0, 0)'
    row lists walk_call 'if type_bits(dp.ty) != bits {' 'if type_bits(dp.ty) = bits {'
    row lists walk_call 'call borrow_reg(w0, st0, R11, line0, BY_RESULT, cal, whyp)' 'call borrow_reg(w0, st0, R11, line0, BY_SCRATCH, cal, whyp)'
    row lists walk_call 'call borrow_reg(w0, st0, R11, line0, BY_CARRY, cal, whyp)' 'call borrow_reg(w0, st0, R11, line0, BY_CARRY, cal, 0)'
    row lists walk_return 'call why_address(vp, whyp)' ''
    row lists check_test_clash 'jz { lea t_or_decimal_jump, instead }' ''
    row lists check_test_clash 'if place_uses_reg(pap, R11) = 0 && place_uses_reg(pbp, R11) = 0 { return }' 'if place_uses_reg(pap, R11) = 0 { return }'
    row lists check_test_clash 'if place_uses_reg(pap, R11) = 0 && place_uses_reg(pbp, R11) = 0 { return }' 'if place_uses_reg(pbp, R11) = 0 { return }'
    row lists check_return 'call scratch_clash(path0, line0, R11, outp, t_thisret, t_or_mov)' 'call scratch_clash(path0, line0, R11, outp, t_thisret, 0)'
    row lists read_name 'if byk = BY_IF_DECIMAL { lea t_or_ucomisd, keep }' ''
    row lists same_place 'if a.base != b.base || a.disp != b.disp { return }' 'if a.base != b.base { return }'
    row lists same_place 'mov eq(a0.sym, b0.sym), yes' 'mov 1, yes'
    row lists same_place 'if a0.addr_reg != b0.addr_reg { return }' ''
    row lists same_place 'if a0.stack_at != b0.stack_at { return }' ''
    row lists same_place 'mov same_place(a0.load, b0.load), yes' 'mov 1, yes'
    row lists same_place 'mov same_place(a0.load, b0.load), yes' 'mov 0, yes'
    row lists same_place 'if a0.index = b0.index { mov 1, yes }' 'mov 1, yes'
    row lists same_place 'if a0.scale != b0.scale { return }' ''
    row lists same_place 'mov same_place(a0.index, b0.index), yes' 'mov 1, yes'
    row lists same_place 'mov same_place(a0.index, b0.index), yes' 'mov 0, yes'
    # Functions that call each other: what their lists do not need
    row lists var_apply 'mov 0, w0.counts' ''
    row lists var_apply 'call add_member(calls, inside)' ''
    row lists var_op 'if row.kind = IK_COMPARE || (row.kind = IK_DECIMAL && row.second = S_READ) { return }' 'if row.kind = IK_COMPARE { return }'
    row lists var_op 'if row.kind = IK_COMPARE || (row.kind = IK_DECIMAL && row.second = S_READ) { return }' 'if row.kind = IK_COMPARE || row.kind = IK_DECIMAL { return }'
    row lists check_value 'write: ", sl, " as ", rn, ".  Use fit' 'write: ", sl, " as ", sn, ".  Use fit'
    row lists check_value 'write: ", sl, " as ", rn, ".  Use fit' 'use as.  Use fit'
    row lists var_write 'if w0.counts != 0 {' 'if w0.counts != 9 {'
    row lists walk_call 'if inside != 0 { mov 0, counts }' ''
    row lists walk_call 'call add_member(calls, inside)' ''
    row lists walk_call 'call lose_reg(w0, st0, preg, line0, BY_ARGS, cal, 1)' 'call lose_reg(w0, st0, preg, line0, BY_ARGS, cal, counts)'
    row lists walk_call 'call write_reg(w0, st0, regn, nm0, line0, 1)' 'call write_reg(w0, st0, regn, nm0, line0, counts)'
    row lists in_group 'if other.group != m.group { mov 0, other }' ''
    row lists find_calls 'mov find_decl(p0, ap.name), d' 'mov 0, d'
    row lists find_calls 'if c != 0 { call find_calls_cond(p0, m0, c) }' ''
    row lists find_calls_cond 'if c0.left.kind = A_CALL {' 'if c0.left.kind = 99 {'
    row lists find_calls_cond 'if c0.right.kind = A_CALL {' 'if c0.right.kind = 99 {'
    row lists find_groups 'if to.is_open != 0 && k < at.low { mov k, at.low }' 'if k < at.low { mov k, at.low }'
    row lists find_groups 'if to.is_open != 0 && k < at.low { mov k, at.low }' ''
    row lists close_group 'if one < first { mov one, first }' ''
    row lists solve_group 'mov add_regs(m, g), y' 'mov 0, y'
    row lists solve_group 'mov add_vars(m, g), y' 'mov 0, y'
    row lists lists_unneeded 'if m0.touched[r] != 0 { return }' ''
    row lists put_lists 'if n < 2 { return }' 'if n < 3 { return }'
    row lists put_lists 'if n > 4 {' 'if n > 5 {'
    row lists put_lists 'call buf_add(sb0, nm)' 'mov str_length(nm), y ~~ if y > 80 { mov 80, y } ~~ mov strbuf_add_bytes(sb0, nm, y), y'
    row lists place_funcs 'mov 0, dc.member' 'mov 0, dc'
    row lists place_funcs 'if at.next = 0 { call warn_vars(prog, m) }' 'call warn_vars(prog, m)'
    row lists warn_group 'mov g.msg, hold_buf via rax' ''
    row lists warn_group 'call solve_group(g)' ''
    # The same for asks
    row ask ask_apply 'mov 0, w0.counts' ''
    row ask ask_apply 'call add_member(calls, other)' ''
    row ask ask_apply 'mov 1, w0.counts' ''
    row ask add_asks 'mov add_marks(g.asked_at, d.asked, d.nasked, to, list, k), more' 'mov 0, more'
    row ask lists_unneeded 'mov m0.asked_at, marks' 'mov m0.read_at, marks'
    row ask warn_group 'call warn_asks(prog, g)' ''
    row ask warn_asks 'call put_lists(bs, m0, 3, 0, one.name)' ''
    row ask place_funcs 'if at.next = 0 { call warn_asks(prog, m) }' 'call warn_asks(prog, m)'
    # The arguments of start
    row entry emit_open 'mov d.nparams, n' 'mov 0, n'
    row entry emit_open 'if n > 1 {' 'if n > 2 {'
    row entry emit_open '8(%rsp), ' '16(%rsp), '
    row entry1 emit_open 'if hold > 0 || n > 0 {' 'if hold > 0 {'
    row entry1 emit_open 'if y = 1 && p0.is_c = 0 {' 'if p0.is_c = 0 {'
    # The largest frame, in the libraries too
    row big libs_limit 'call stack_limit(kids[i])' ''
    row big libs_limit 'preserve rax { call libs_limit(kids[i]) }' ''
    row small stack_limit 'if y != 0 {' 'if i >= 0 {'
    # The numbers of a call's texts
    row texts add_said 'inc lo0.strings' ''
    row texts lower_all 'mov 0, lo0.strings' ''
    row texts line_texts 'mov 0, lo0.nsaid' ''
    # preserve and restore
    row keep list_reg 'if out.at[i] = reg { return }' ''
    row keep list_saved 'if d0.has_result != 0 && d0.result_name != 0 {' 'if i < 0 {'
    row keep number_saves 'mov n0, s0.slot' 'mov 0, s0.slot'
    row keep lay_slots 'mov f0.kept, fill via rax' 'mov 0, fill'
    row keep2 lay_slots 'mov f0.kept, q via rdx' ''
    row keepbig stack_limit 'add hold, saves' 'mov hold, saves'
    row keep note_from 'mov by0, arr[reg0]' ''
    row keep lower_block 'move_saved(lo0, by, s.line, k, 1)' 'move_saved(lo0, by, s.line, -1, 1)'
    row keep lower_preserve 'if n = 0 {' 'if n >= 0 {'
    row keep lower_return 'call leave_blocks(lo0, up0, 0, s0.line)' ''
    row keep lower_leave 'call leave_blocks(lo0, from, at, s0.line)' ''
    row keep lower_leave 'call leave_blocks(lo0, from, at, s0.line)' 'call leave_blocks(lo0, from, 0, s0.line)'
    row keep lower_leave 'mov opposite(s0.jump_id), jcc' 'mov s0.jump, jcc'
    row keep lower_leave 'inc lo0.jumps' ''
    # asm blocks
    row raw lower_asm 'call op_line(lo0, lines[i])' 'call op_line(lo0, s0.line)'
    row raw lower_asm "if at[0] != ' ' && at[0] != '\\t' { break }" 'break'
    row raw line_has 'if y = 0 { return 1 }' 'if y >= 0 { return 1 }'
    row raw line_has 'if whole0 != 0 { mov name_byte(at[0]), was }' ''
    row raw asm_texts 'call asm_names(lo0, rows[j])' ''
    row raw asm_names 'mov sym_name(p, te.name, te.is_public), nm' 'mov te.name, nm'
    row raw asm_all 'call asm_all(lo0, kids[i])' ''
    row rawall asm_names 'if y != 0 { mov 1, lo0.all }' ''
    # calls of C
    row ccalls stack_args 'if bits < 32 { mov 32, bits }' 'if bits < 8 { mov 32, bits }'
    row ccalls stack_args 'mov add_said(a.bytes, a[0].len), a.label' ''
    row ccalls stack_args 'shl 3, y' 'shl 2, y'
    row ccalls stack_args 'mov R11, m.dst' 'mov RAX, m.dst'
    row ccalls emit_args 'if cal0.is_c != 0 && m.bits < 32 { mov 32, m.bits }' ''
    row ccalls emit_call 'call emit_imm(0, y as u64, RAX, 32)' ''
    row ccalls c_frame 'if size != 8 { add 8, whole }' ''
    row ccalls c_out 'mov out_slots_n(p, b, d, f), n' ''
    row cbig stack_limit 'mov c_out(p0, bp, d, f0), saves' 'mov 0, saves'
    row ccalls emit_main 'if rc = RSI && rv = RDI {' 'if rc = RSI && rv = RSI {'
    row ccalls mark_c 'mov 1, p.is_c' 'mov 0, p.is_c'
    row ccalls c_owner 'if y != 0 { return kid.unit }' ''
    row ccalls call_sym 'if cal0.is_c != 0 || cal0.is_syscall != 0 { return cal0.name }' ''
    row dots call_slots_n 'if cal.varargs != 0 { mov varargs_decl(p0, d0, f0, s0, cal), cal }' ''
    row cmany emit_args 'inc nall' ''
    # The bits of a decimal constant
    row round decimal_bits 'if c > 5 { inc top }' ''
    row round decimal_bits 'if digs[at] != 0 { mov 6, c }' ''
    row round decimal_bits 'add over, bits' ''
    row round decimal_bits 'if over != 0 || e2 <= least { break }' 'if over != 0 { break }'
    row round decimal_bits 'if over = 1 { dec dp }' ''
    row round decimal_bits 'mov -149, least' ''
    row longdec decimal_bits 'mov b.p, raw' 'mov b.p, raw ~~ if b.length > 399 { mov 0, raw[399] }'
    # and how long it may be
    row longdec add_decimal 'if n > DECIMAL_MOST {' 'if n >= DECIMAL_MOST {'
    row deep add_decimal 'if n > DECIMAL_MOST {' 'if n > 400 {'
    row deep add_decimal 'if n > DECIMAL_MOST {' 'if n < 0 {'
    # --check and the test build
    row check:checks check_index 'mov is_signed(ip.ty), sig' 'mov 1, sig'
    row check:checks check_index 'mov is_signed(ip.ty), sig' 'mov 0, sig'
    row check:checks check_index 'if k > 0 || (k < 0 && sig != 0) {' 'if k > 0 {'
    row check:checks check_index 'if k <= 0 { lea t_jmp, op }' ''
    row check:checks check_index 'add pl0.index_length, k' 'mov pl0.index_length, k'
    row check:checks prepare_mem 'call check_index(p0, ip.reg)' ''
    row check:argcheck emit_args 'call check_args(p0, d0, f0, s0, cal0)' ''
    row check:argcheck check_args 'if ip != 0 { call check_index(pl, ip.reg) }' ''
    row check:argcheck check_args 'if (v.kind = V_PLACE || v.kind = V_ADDRESS) && pl.kind = P_MEM {' 'if v.kind = V_PLACE && pl.kind = P_MEM {'
    row check:argcheck emit_args 'call check_args(p0, d0, f0, s0, cal0) @@ if cal0.is_c != 0 { call stack_args(p0, d0, f0, s0, cal0) }' 'if cal0.is_c != 0 { call stack_args(p0, d0, f0, s0, cal0) } @@ call check_args(p0, d0, f0, s0, cal0)'
    row check:checks prepare_mem 'call check_index(p0, at)' 'call check_index(p0, id)'
    row check:checks prepare_ops 'if pl.kind = P_MEM {' 'if pl.kind = P_MEM && pl.needs > 0 {'
    row check:checks div_address 'if pl.kind != P_MEM { return }' 'if pl.kind != P_MEM || pl.needs = 0 { return }'
    row check:checks check_count 'add 8, c.disp' 'add 0, c.disp'
    row check:checks check_count 'mov is_signed(c.ty), y' 'mov 1, y'
    row check:checks check_count 'if s.instr = I_ROL || s.instr = I_ROR { lea t_rotate_count, what }' ''
    row check:checks check_overflow 's.overflow_used != 0 || ' ''
    row check:checks check_overflow 'if w = 8 && s0.instr = I_IMUL { return }' ''
    row check:checks check_overflow 'if y = 0 { return }' ''
    row check:checks check_jump 'and J_OVERFLOW, bitn' ''
    row check:checks check_division 'if sig0 != 0 && konst0 != 1 {' 'if sig0 != 0 {'
    row check:checks check_division 'if bits0 = w {' 'if bits0 >= 8 {'
    row check:checks check_division 'inc lo0.divs' ''
    row check:checks emit_div 'mov 2, konst' ''
    row check:checks emit_imul 'if lo0.check != 0 && sig != 0 {' 'if lo0.check != 0 {'
    row check:checks put_fails 'mov 0, i' 'mov 1, i'
    row check:checks choose_path 'if y != 0 { mov mine, built }' ''
    row check:checks put_check_code 'if lo.checked = 0 { return }' 'return'
    row check:reach lower_all 'if gas_on = 1 || check_on != 0 { call add_libs(lo0, p0) }' 'if gas_on = 1 { call add_libs(lo0, p0) }'
    row test:checks junk 'inc lo0.junks' ''
    row test:checks junk_line 'call junk(s0.line, s0.x_scratch)' ''
    row test:checks junk_line 'call junk(s0.line, RCX)' ''
    row test:checks junk_div 'if i = 1 { mov RDX, id }' ''
    row test:checks junk_div 'mov s0.n_scratch, id' 'mov 0, id'
    row test:entry1 test_place 'mov 2, pl0.is_stack' ''
    row test:checks test_call 'if after0 != 0 { call test_same(RSP) }' ''
    row test:checks call_keeps 'if d.has_result != 0 && d.result_reg = r { return }' ''
    row test:checks junk_begin 'if taken = i { mov 0, y }' ''
    row test:checks lower_branch 'call junk(s0.line, s0.x_scratch)' ''
    row test:checks lower_branch 'if s0.kind = S_IF { call junk(s0.else_line, s0.x_scratch) }' ''
    row test:checks place_stmt 'mov XMM15, s0.x_scratch' ''
    row test:checks lower_test 'if ran != 0 || w > 0 { call junk(line, R11) }' 'if ran != 0 { call junk(line, R11) }'
    row test:checks lower_test 'if ran != 0 || w > 0 { call junk(line, R11) }' 'if w > 0 { call junk(line, R11) }'
    row test:checks dec_test 'if addrs != 0 { call junk(c0.line, R11) }' ''
    row test:checks lower_func 'if lo0.tests != 0 { add TEST_SLOTS, y }' ''
    row test:deccall junk_top 'if ty.bits >= 64 || ty.letter = '\''*'\'' { return }' 'if ty.bits >= 32 || ty.letter = '\''*'\'' { return }'
    row test:ccalls junk_top 'not mask' ''
    row test:raw lower_asm 'call junk_changes(s0.asm_decl, s0.body.close_line)' ''
    row test:checks emit_call 'if y != 0 { call junk(s0.line, R11) }' ''
    row both:checks lower_func 'mov 0, lo0.junks' ''
    row both:checks lower_func 'mov 0, lo0.nfails' ''
    row check:ccalls keep_result 'call prepare_mem(pl, R11, R11)' ''
    # Decimals
    row dec scratch_pick 'if via0 = REG_NONE || via0 >= XMM0 {' 'if via0 = REG_NONE {'
    row dec xmm_place 'if s0.via_reg != REG_NONE && s0.via_reg >= XMM0 { mov s0.via_reg, reg }' ''
    row dec dec_scratch 'if a.ty.letter != '\''i'\'' || a.ty.bits < 32 { return 1 }' ''
    row dec emit_widen 'if sig0 = 0 && from0 = 32 { return }' ''
    row dec emit_move 'if w = 32 { lea t_movd, op }' ''
    row dec emit_move 'if w = 32 { lea t_movss, op }' ''
    row deccall emit_decimal 'if y = sb.reg { return 1 }' ''
    row dec emit_decimal 'xor 96, from' ''
    row dec emit_decimal 'if y = 0 && from = size && sb.kind = P_MEM {' 'if from = size && sb.kind = P_MEM {'
    row dec emit_return 'if sa.kind = P_CONST && sa.is_decimal != 0 { call float_place(pa, bits0) }' 'if sa.kind = P_CONST && sa.is_decimal != 0 { call float_place(pa, 64) }'
    row dec fit_bound 'if sig != 0 && bits <= keep {' 'if sig != 0 {'
    row dec fit_bound 'if sig = 0 || bits <= keep { dec v }' 'dec v'
    row dec fit_bound 'if sig = 0 && upper0 = 0 { mov 0, i }' ''
    row dec move_saved 'if reg < 16 { call ginst("movq") } else { call ginst("movsd") }' 'call ginst("movq")'
    row dec put_floats 'if fl.p != lo0.p { continue }' ''
    row dec lower_all 'mov 0, lo0.nfloats' ''
    row decif dec_test 'mov x, b' 'mov y, b'
    row decif dec_test 'if k = 0 { call put_jump(lo0, c0.line, "jbe", f0) } else { call put_jump(lo0, c0.line, "jb", f0) }' 'call put_jump(lo0, c0.line, "jbe", f0)'
    row decif dec_test 'call put_jump(lo0, c0.line, "jp", t0)' ''
    row decif dec_test 'call put_jump(lo0, c0.line, "jne", f0)' ''
    row decif dec_test 'inc atp.parts' ''
    row deccall turn_circle 'if x != y {' 'if x > 100 {'
    row deccall turn_circle 'call swap_with("xorpd", b, a)' ''
    row deccall stack_args 'if bits = 64 { call ginst(t_movsd) } else { call ginst(t_movss) }' 'call ginst(t_movsd)'
    row deccall stack_args 'mov float_bits(pl, bits), v64' 'mov float_bits(pl, 64), v64'
    row deccall keep_result 'call emit_move(bits, from_at, to_at)' 'call emit_two("mov", bits, from_at, to_at)'
    # imul, fit, div and idiv
    row math emit_imul 'if b0.kind = P_MEM { mov two, id }' ''
    row math emit_imul 'if id != acc.reg { call emit_widen(a0, 8, 32, sig, id) }' 'call emit_widen(a0, 8, 32, sig, id)'
    row math emit_imul 'if a0.kind = P_REG { mov a0.reg, id }' ''
    row math emit_imul 'if w < 64 || y != 0 {' 'if w <= 64 {'
    row math emit_imul 'if w < 64 || y != 0 {' 'if y != 0 {'
    row math emit_imul 'if from != w || b0.kind = P_MEM {' 'if from != w {'
    row math emit_imul 'if from != w || b0.kind = P_MEM {' 'if b0.kind = P_MEM {'
    row math emit_fit 'if sa = sb {' 'if sa >= 0 {'
    row math emit_fit 'if w < 32 { mov 32, w }' ''
    row math emit_fit 'if sb != 0 { dec w }' ''
    row math emit_fit 'if sb = 0 && w >= abits {' 'if w > 64 {'
    row math emit_fit 'if bbits > abits {' 'if bbits > 64 {'
    row math emit_fit 'if a0.kind = P_MEM && b0.kind = P_MEM {' 'if a0.kind > P_MEM {'
    row math emit_fit 'inc lo0.fits' ''
    row math lower_func 'mov 0, lo0.fits' ''
    row math check_div 'mov nown, s0.own' ''
    row math check_div 'mov sk1, s0.scratch[1]' ''
    row math check_div 'mov tr, s0.answer_type[1]' 'mov tq, s0.answer_type[1]'
    row math div_address 'mov upto, next' 'mov 0, next'
    row math emit_div 'if pl.kind != P_REG || pl.reg != from[0] || k != w {' 'if k >= 0 {'
    row math emit_div 'if pl.kind != P_REG || pl.reg != from[0] || k != w {' 'if k != w {'
    row math emit_div 'if i = 1 || s0.own != 0 {' 'if i >= 0 {'
    row math emit_div 'if pl.kind = P_MEM && s0.has_answer[i] != 0 {' 'if pl.kind > P_MEM {'
    row math emit_div 'if four[2].kind = P_REG && four[2].reg = RDX {' 'if four[2].kind > P_MEM {'
    row math emit_div 'if four[3].kind = P_REG && four[3].reg = RAX {' 'if four[3].kind > P_MEM {'
    row math emit_div 'if w = 64 { call gop0("cqto") } else { call gop0("cltd") }' 'call gop0("cqto")'
    row math put_answer 'if from = into && d0.reg = id { return }' ''
    row math put_answer 'if from != into { mov 1, n }' ''
    # The build driver and the command line
    row drive run_stoppable 'add 128, w' ''
    row drive run_stoppable 'sar 8, w' ''
    row drive program_name 'if n > 4 {' 'if n >= 4 {'
    row drive program_name 'if end[0] != '\''/'\'' { call eprint("/") }' 'call eprint("/")'
    row drive is_folder 'if got = -EISDIR { mov 1, bad }' ''
    row drive made_by_jp10 'if e.magic != 0x464C457F || e.class != 2 {' 'if e.magic != 0x464C457F {'
    row drive made_by_jp10 'if sy.kind != SYMTAB { continue }' ''
    row drive made_by_jp10 'if c != STT_FILE { continue }' ''
    row drive made_by_jp10 'if at >= n { continue }' ''
    row drive made_by_jp10 'if names.offset > room { break }' ''
    row drive check_output 'if fd = -ENOENT { return }' ''
    row drive check_output 'if base0[0] != '\''/'\'' { mov '\''.'\'', folder[0] }' ''
    row drive check_output 'mov ask access(folder, 3), r   # W_OK, X_OK' 'mov 0, r'
    row drive check_tool 'sub 128, st' ''
    row drive check_tool 'if st > 128 {' 'if st > 999 {'
    row drive note_at 'cmp NOTES, k' 'cmp 11, k'
    row drive note_at 'mov k, lp[0]' ''
    row drive library_version 'cmp '\'' '\'', whole[i - 1]' 'cmp 0, whole[i - 1]'
    row drive check_version 'if n < 2 || n > 3 { return }' 'if n < 2 { return }'
    row drive check_version 'if n = 3 { mov 0, at[0] }' ''
    row drive check_version 'if order = 0 { return }' ''
    row drive run_program 'mov strbuf_add(b, "./"), st' 'mov strbuf_add(b, ""), st'
    row drive run_program 'if s[0] = '\''\'\'''\'' {' 'if s[0] = 1 {'
    row drive run_program 'add 128, w' ''
    # This mistake spins without end, so it must end with 152: it compares the first
    # letter again and again.
    row 152:drive is_stdin 'inc k' 'mov 0, k'
    row drive source_bytes 'shl 1, room' ''
    row drive show_path 'if y != 0 && s0[n0] = '\''/'\'' { lea s0[n0 + 1], s0 }' 'if y != 0 { lea s0[n0 + 1], s0 }'
    row drive declarations 'if p[0] != 0 {' 'if p != 0 {'
    row drive note_line 'shl 32, at' ''
    row drive lower_asm 'mov 0, lo0.raw_at' ''
    row drive lower_asm 'if y = 0 { mov 1, lo0.raws }' ''
    row drive gas_build 'call note_line(lop, 0)' ''
    row drive gas_build 'if got != 0 { call eprint(got) }           # its warnings' ''
    row drive gas_build 'call check_tool("as", st)' ''
    row drive check_links 'call check_version(p.path)' ''
    row drive is_hidden 'if yes0 = 0 { mov begins(q, "\t.loc\t"), yes0 }' ''
    row drive is_hidden 'if yes0 = 0 { mov begins(q, ".Ljp10_map"), yes0 }' ''
    row drive is_hidden 'if at0 >= lo0.table_at && at0 < lo0.table_end {' 'if at0 >= lo0.table_at && at0 < 0 {'
    row drive is_hidden 'if at0 >= lo0.table_at && at0 < lo0.table_end {' 'if at0 >= lo0.table_at {'
    row drive add_s_line 'cmp 12, one.length' 'cmp 11, one.length'
    row drive add_s_line 'call add_cut(b0, s, 120)' 'call add_cut(b0, s, 121)'
    row drive add_s_line 'if m != 0 { mov -1, tab }            # as it was written' ''
    row drive add_around 'if i = n0 {' 'if i = from {'
    row drive fail_text 'if q[i - 1] = '\''\n'\'' && q[i] != 0 { call buf_add(one, "    ") }' ''
    row drive bug_words 'if check_on != 0 { call buf_add(b0, "--check ") }' ''
    row drive bug_words 'if lo0.raws != 0 { call buf_add(b0, ", unless an asm block led to it") }' ''
    row drive as_refused 'if why = 0 || (raw > 0 && best_raw = 0) {' 'if why = 0 {'
    row drive as_refused 'call add_cut(b, first, 900)' 'call add_cut(b, first, 901)'
    row drive as_refused 'if q[0] != '\'' '\'' && q[0] != '\''\t'\'' { break }' 'break'
    row drive regs_run 'if at = 3 { mov path0, stdin_path }' ''
    row users letter_kind 'if c = '\''_'\'' { mov 1, kind }' ''
    row users words_of 'if e != 0 && e != '\''\n'\'' { inc i }' 'inc i'
    row users words_of 'if c = q { inc i }' 'inc i'
    row users words_of 'if c = '\''.'\'' { continue }' ''
    row users words_of 'if c != '\'' '\'' && c != '\''\t'\'' { break }' 'if c != '\'' '\'' { break }'
    row users words_of 'mov '\''0'\'', last' ''
    row users words_of 'mov q, last' ''
    row users words_of 'shl 1, have' ''
    row users is_name 'if name[k] = 0 { mov 1, yes }' 'mov 1, yes'
    row users read_names 'if i = 0 { mov is_name(f0, w, "library"), y }' 'mov is_name(f0, w, "library"), y'
    row users read_names 'if k = w.line {' 'if k != 0 {'
    row users read_names 'if w.before = '\''\n'\'' {' 'if w.before != 0 {'
    row users find_files 'mov sort_text(list, left), st' 'mov 0, st'
    row users put_quoted 'call put(to, "'\''\\'\'''\''")' 'call put(to, "'\''")'
    row users uses_library 'if n != 0 || mine[0] = '\''/'\'' { inc n }' ''
    row users uses_library 'mov same(got, other.bytes), yes' 'mov 1, yes'
    row users declares 'if y != 0 && left > 2 && x.after != '\''('\'' { lea w[2], x }     # public c NAME(...)' 'if y != 0 && left > 2 { lea w[2], x }'
    row users declares 'if at = w.line {' 'if at != 0 {'
    row users uses_in 'mov 2, field' 'mov 0, field'
    row users uses_in 'if field = 0 && w.before = '\'','\'' { continue }' 'if field = 0 { continue }'
    row users uses_in 'if w.before = '\''.'\'' || w.after = '\'':'\'' { continue }' 'if w.before = '\''.'\'' { continue }'
    row users uses_in 'if n > 0 && list[n - 1] = k { continue }' ''
    row users show_line 'if c != '\'' '\'' && c != '\''\t'\'' { break }' 'if c != '\'' '\'' { break }'
    row users a_word 'dec most' 'sub 0, most'
    row users change_notes 'if row[0] != '\''#'\'' { break }             # the banners are at the top' ''
    row users change_notes 'if inb = 0 { continue }' ''
    row users change_notes 'if y != 0 { mov 0, inb }' ''
    row users change_notes 'if y = end { continue }' ''
    row users change_notes 'if y != 0 && row[4] >= '\''0'\'' && row[4] <= '\''9'\'' {' 'if y != 0 && row[4] != '\'' '\'' {'
    row users check_one 'if v = named[i] { mov 1, hit }' 'mov 1, hit'
    row users check_one 'mov 0, err[i + 1]' ''
    row users one_library 'mov same(p, "_check.j10"), y' 'mov 0, y'
    row users one_library 'if nlines = 1 { lea no_text, many }' ''
    row users known 'if one.bytes != 0 { mov same(one.bytes, f0.bytes), yes }' ''
    row users users_run 'inc bad' ''
    row users users_run 'mov fs.nsaid, bad' 'mov 0, bad'
    row users line_start_of 'if i >= size { return }' ''
    row users probe 'if raw[at - 1] != '\''\n'\'' {' 'if raw[at - 1] = 0 {'
    row users probe 'mov 0, ask_on              # the file asked about, not a library of it' ''
    row users probe 'if ended != 0 && ended != 256 {' 'if ended = 1 {'
    row users probe 'if ended != 0 && ended != 256 {' 'if ended != 0 {'
    row users probe 'if ended != 0 && ended != 256 {' 'if ended = 256 {'
    row users probes_run 'cmp 4095, room' 'cmp 4096, room'
    row users probes_run 'if c = '\''\n'\'' { inc at }' 'inc at'
    row header drop_words 'if gap != 0 && to > 0 {' 'if gap != 0 {'
    row header drop_words 'inc stars_seen' ''
    row header belongs 'if k = n { continue dirs }     # gcc searches it on its own' ''
    row header belongs 'if y < 0 { mov 0, hit }' ''
    row header find_own_bits 'mov eq(path, place), i' 'mov 0, i'
    row header find_own_bits 'if keep[depth - 1] != 0 {' 'if depth > 0 {'
    row header kept_name 'if c = '\''_'\'' || (c >= '\''A'\'' && c <= '\''Z'\'') { mov 1, yes }' 'mov 1, yes'
    row header run_probes 'if dropped[i] = 0 {' 'if i >= 0 {'
    row header run_probes 'mov 1, dropped[line]' 'mov 1, dropped[0]'
    row header ask_probes 'if what = '\''c'\'' { mov K_CHAR, pr.cls }' ''
    row header ask_probes 'if n != 0 { mov 1, pr.sgn }' ''
    row header own_struct 'mov 1, yes' 'mov 0, yes'
    row header struct_type 'dec n0' ''
    row header jp_type 'if stars = 1 { mov constant, reading }' 'mov constant, reading'
    row header jp_type 'if found != 0 { mov found, name }' ''
    row header jp_type 'if pr.cls = K_BOOL || (pr.cls = K_CHAR && stars > 0) { or 4, i }' ''
    row header jp_type 'if pr.pointee = K_FUNCTION && stars = 0 {' 'if pr.pointee = K_FUNCTION {'
    row header split_commas 'if c = 0 || (c = '\'','\'' && depth = 0) {' 'if c = 0 || c = '\'','\'' {'
    row header read_aux_line 'if c = '\''F'\'' { mov 1, defined }' ''
    row header read_aux_line 'if y != 0 { add 7, decl }' ''
    row header read_aux_line 'if f.nparams > MAX_ARGS { lea why_many, f.why via rcx }' ''
    row header read_aux_line 'if y != 0 { return }           # declared again: the first counts' ''
    row header last_word 'if y >= 0 { mov y, end }' ''
    row header last_word 'inc words' 'mov 2, words'
    row header whole_number 'if minus != 0 && value > most {' 'if minus > 1 {'
    row header whole_number 'mov 8, base' ''
    row header read_directive 'call forget_macro(name)' 'mov name, t'
    row header read_directive 'if q < n && p[q] = '\''('\'' {' 'if q > n {'
    row header find_typedefs 'if c = '\''{'\'' || k = e {' 'if k = e {'
    row header find_union 'if p != 0 { mov p, tag }' ''
    row header find_enum 'mov 0, expect' ''
    row header find_structs 'if p != 0 { mov p, tag }' ''
    row header new_field 'if h.fields.n = 256 {' 'if h.fields.n = 257 {'
    row header read_members 'if c = '\''*'\'' { inc stars }' ''
    row header read_members 'if c != '\'' '\'' && c != '\''*'\'' { break }' 'if c != '\'' '\'' { break }'
    row header read_members 'if d[0] = '\''['\'' { mov 1, f.item }' ''
    row header probe_structs 'if h.is_union != 0 && h.align > 8 { lea why_lined_up, h.why via rax }' ''
    row header probe_structs 'if n != 0 { lea why_packed, h.why via rax }' ''
    row header add_const 'if c.value = 0 { mov value0, c.value }' 'mov value0, c.value'
    row header jp10_string 'if v < 32 || v = 127 {' 'if v < 32 {'
    row header ask_macros 'mov MAC_MOVES, c.kind' ''
    row header ask_macros 'mov MAC_PLACE, c.kind' ''
    row header ask_about 'if what = '\''f'\'' && c.quoted != 0 { mov 1, y }' ''
    row header list_macro 'if n > 70 { mov 0, t[70] }' ''
    row header list_macro 'if t[0] = 0 { lea why_empty, w }' ''
    row header probe_values 'if h.body != 0 && (h.has_layout = 0 || h.holds_union != 0) {' 'if h.body != 0 && h.has_layout = 0 {'
    row header bad_name 'lea bad_start, w' 'lea bad_print, w'
    row header lay_out 'if inner.is_union != 0 || inner.holds_union != 0 { mov 1, h.holds_union }' 'if inner.is_union != 0 { mov 1, h.holds_union }'
    row header write_consts 'if w = 0 { mov taken(name), w }' ''
    row header write_structs 'if j < h.fields.n || at < h.size { call put_made(",") }' 'if j < h.fields.n { call print_text(",") }'
    row header field_type 'if y != 0 { add 6, t0 }' ''
    row header write_opaque 'if known != 0 && h.size > 0 {' 'if known != 0 {'
    row header write_funcs 'mov 0, params_named.n' ''
    row header write_funcs 'if y >= 0 { lea bad_used, w }' ''
    row header param_name 'if y > 63 { mov 63, y }' ''
    row header param_name 'if y >= 0 { mov 0, given0 }' ''
    row header find_header 'if y != 0 { continue }' ''
    row header header_run 'if version = 0 { lea no_version, version }' ''
    row header header_run 'if y = 0 || (name0[0] >= '\''0'\'' && name0[0] <= '\''9'\'') {' 'if y = 0 {'
    row header header_again 'if n < 2 || n > 3 {' 'if n < 2 {'
    row header header_again 'if n = 3 { mov words[2], c }' ''
    # What the register walk and its report give back
    row mem kept_state 'call pool_back(n)' ''
    row mem kept_state 'if dst0 != src0 { call copy_state(dst0, src0) }' ''
    row mem walk_leave 'call copy_state(ls.breaks, edge)' ''
    row mem walk_leave 'call copy_state(ls.cont_at, edge)' ''
    row mem note_keep 'mov heap_resize(noted as *u8, nbytes), raw' 'mov heap_alloc(nbytes), raw'
    row mem pool_back 'mov n, pool_used' ''
    # regs of a program it refuses for its stack: the use lines come first
    row regs:big regs_run 'call emit_uses(prog, prog, sp)' ''
    row regs:big regs_run 'call libs_limit(prog)' ''
    # The line map
    row map map_write 'if p[1].line = 0 { mov stop, d }' ''
    row map map_write 'add 2, stop' 'inc stop'
    row map map_write 'if l.own != 0 {' 'if i < 0 {'
    row map map_write 'sub d as u64, top' ''
    row map map_write 'if l.lost = 0 { add 2, k }' 'add 2, k'
    row map map_write 'if head.size as i64 != k {' 'if k < 0 {'
    row map map_write 'call put_num(b0, entries)' 'call put_num(b0, i)'
    row map map_begin 'mov at[i + ID_AT], v' 'mov at[i], v'
    row map map_begin 'call put_hex(b0, v, 2)' 'call put_hex(b0, v, 1)'
    row map map_begin 'call buf_add(b0, "plain")' 'call buf_add(b0, "check")'
    row map map_begin 'if at = 0 {' 'if check0 = 99 {'
    row map map_file 'mov begins(at, rest), y' 'mov 0, y'
    row map map_file "if c = '/' { mov rest, at }" ''
    row map map_file 'call buf_add(b0, "\\\\")' 'call buf_add(b0, "\\")'
    row map put_range 'if from = to { return }' ''
    row map map_table 'call buf_add(b0, "_end-")' 'call buf_add(b0, "-")'
    row map map_table 'if l.lost = 0 {' 'if i >= 0 {'
    row map map_check 'if st = 7 {' 'if st = 99 {'
    row map map_check 'if ours = 0 {' 'if ours = 99 {'
    row map is_whole 'if sh.size > n { return }' ''
    row map is_whole 'if n < left { return }' ''
    row map map_home 'if nfuncs = 0 { mov 1, was_away }' ''
    row map map_check 'if st = 0 && info.kind = KIND_FILE {' 'if st = 0 {'
    row map map_clear 'mov ask unlink(path0), r' 'mov 0, r'
    row map map_clear 'mov ask unlink(base0), r' 'mov 0, r'
    row map put_map 'NEW_FILE, 0x1B6' 'NEW_FILE, 0x180'
    row map source_sum 'mov hash_bytes(src, src_n), sum' 'mov hash_bytes(src, 9), sum'
    # The labels, and where there are none
    row map map_block 'mov begins(s, ".cfi_"), y' 'mov 0, y'
    row map map_block "if n = 0 || p[0] != ':' { break }" 'if n >= 0 { break }'
    row map map_block "if c = 0 || c = ';' || c = '\\n' || comment != 0 { break }" "if c = 0 || c = '\\n' || comment != 0 { break }"
    row map map_block "if c = '/' && p[1] = '*' {" "if c = '/' && p[1] = '/' {"
    row map map_block "if p[0] = '*' && p[1] = '/' { break }" ''
    row map map_block "if c = '\\'' && p[1] != 0 && p[1] != '\\n' {" 'if n < 0 {'
    row map map_block "if c = '\\\\' && p[1] != 0 { add 1, p }" ''
    row map map_block "if p[0] = '\\n' { mov 0, yes0 }" ''
    row map word_is 'mov eq(s, w), yes' 'mov 0, yes'
    row map follow 'inc repeats' ''
    row map follow 'if repeats > 0 { return }' ''
    row map follow 'inc skips' ''
    row map follow 'if skips > 0 { dec skips }' ''
    row map follow 'shl 1, pushed' 'mov 0, pushed'
    row map follow 'mov v as i64, was_away' ''
    row map follow 'mov was_away, away via rax' 'xor 1, away'
    row map follow 'mov away, was_away via rax' ''
    row map follow "if at[0] = '\"' { add 1, at }" ''
    row map follow "if arg[0] != 0 && (arg[0] != '0' || arg[1] != 0) { mov 1, to }" 'if arg[0] != 0 { mov 1, to }'
    row map follow 'xor 1, y' ''
    row map map_text 'if skips > 0 || repeats > 0 || comment != 0 { return }' ''
    row map map_home 'mov 0, away' 'mov 1, away'
    row map lower_asm 'mov whole, lo0.map_off via rax' ''
    row map lower_asm 'mov y, whole' ''
    row map lower_asm 'call line_texts(lo0)' ''
    row map line_texts 'call map_text()' ''
    row map line_texts 'mov i, lo0.map_off' ''
    row map lower_loop 'call map_loop_lost(n)' ''
    row map lower_loop 'call map_around(lo0, s0, n)' ''
    row map lower_op 'call map_back(labels)' ''
    row map drop_jump 'call map_back(lo0.drop_map)' ''
    row map lower_return 'mov labels, lo0.drop_map via rax' 'mov 0, lo0.drop_map'
    row map lower_all 'call map_reset()' ''
    row map lower_func 'call map_func_end(y)' ''
    row map map_open 'if y != 0 { mov f0.name, as_said }' ''
    row map gas_build 'call map_func(".Ljp10_check_fail", "jp10.check_fail", 0, 0, 0)' 'call map_func(".Ljp10_check_fail", "jp10.check_fail", 1, 0, 0)'
    row map gas_build 'gcc -no-pie -Wl,--build-id=sha1 -o' 'gcc -no-pie -Wl,--build-id=none -o'
    row map gas_build 'ld --build-id=sha1 -e' 'ld -e'
    # js and jns, and the end of a --check listing
    row nojs parse_statement 'if str_compare(w, "js") = 0 { call error_name(ln, "", w, t_js) }' ''
    row nojns parse_statement 'if str_compare(w, "jns") = 0 { call error_name(ln, "", w, t_jns) }' ''
    # the instructions for bits, each with its function of lib/bitops
    row nobt no_bit_word 'if str_compare(ww, "bt") = 0 { call error_name(ln, "", ww, t_bt) }' ''
    row nobts no_bit_word 'if str_compare(ww, "bts") = 0 { call error_name(ln, "", ww, t_bts) }' ''
    row nobtr no_bit_word 'if str_compare(ww, "btr") = 0 { call error_name(ln, "", ww, t_btr) }' ''
    row nobtc no_bit_word 'if str_compare(ww, "btc") = 0 { call error_name(ln, "", ww, t_btc) }' ''
    row nopopcnt no_bit_word 'if str_compare(ww, "popcnt") = 0 { call error_name(ln, "", ww, t_popcnt) }' ''
    row nolzcnt no_bit_word 'if str_compare(ww, "lzcnt") = 0 { call error_name(ln, "", ww, t_lzcnt) }' ''
    row notzcnt no_bit_word 'if str_compare(ww, "tzcnt") = 0 { call error_name(ln, "", ww, t_tzcnt) }' ''
    row bitcall parse_statement "mov punct_at(1, '('), y" 'mov 0, y'
    row check:checks put_check_code 'mov begins(op, ".L"), y' 'mov 0, y'
    row check:checks put_check_code 'if rest[0] = 0 {' 'if rest[0] = 1 {'
    row wasc users_run 'k > 134 ||' 'k > 133 ||'
    # fit from a whole number into a decimal
    row grid check_decimal_op 'if y != 0 { call fit_into_decimal(path0, line, a0, buse) }' ''
    row grid fit_into_decimal 'if ty.bits != 64 { mov instrs[I_CVTSI2SS].name, way }' ''
    row grid fit_into_decimal "if ty.letter = 'u' && ty.bits = 64 {" "if ty.letter = 'u' {"
    row grid fit_into_decimal "if ty.letter = 'u' && ty.bits = 64 {" 'if ty.bits = 64 {'
    row upgrade fit_into_decimal 'if path0 = up.path {' 'if path0 = 0 {'
    row upgrade fit_into_decimal 'if path0 = up.path {' 'if path0 != 0 {'
    row upgrade fit_into_decimal 'inc fits_to_judge' ''
    row upgrade upgrade_report 'if fits_to_judge = 1 { lea t_line_is, b3 }' ''
    # A test that is never reached
    row test:deadif place_stmt 'if y != 0 { mov XMM15, s0.x_scratch }' ''
    # The instruction table
    row grid find_instr 'mov i, id' 'mov i, id ~~ add 1, id'
    row grid find_jump 'mov i, id' 'mov i, id ~~ xor 1, id'
    row grid row_of 'lea instrs[s_at], row' 'lea instrs[s_at], row ~~ add sizeof(Instr), row'
    row keep opposite 'mov p.opposite, k' 'mov p.other, k'
    row grid other_kind 'mov p.other, k' 'mov p.opposite, k'
    row grid flags_after_op 'if sig != 0 { mov row.if_signed, y }' ''
    row grid flags_after_op 'if ta.bits = 8 { mov 0, y }' ''
    row grid flags_after_op 'if y = 0 { mov is_signed(a.ty), sig }' ''
    row grid check_jump 'test J_OVERFLOW, row.if_signed' 'test J_PARITY, row.if_signed'
    row grid is_ucomi 'if row != 0 && row.kind = IK_DECIMAL && row.second = S_READ { return 1 }' ''
    row grid writes_only 'if row.second = S_WRITE && (row.kind = IK_DECIMAL || row.kind = IK_CONVERT) { return 1 }' ''
    row grid check_op_types 'if row.sign = ONLY_UNSIGNED {' 'if row.sign = ONLY_SIGNED {'
    row grid check_pointer_op 'if row.pointers = 0 {' 'if row.pointers = 9 {'
    row grid var_op 'if row.kind = IK_COMPARE { mov 1, k }' 'mov 1, k'
    # Which lib/ is JP10's own
    row find look_beside 'mov whole, places[0] @@ mov whole, places[1]' 'mov whole, places[1] @@ mov whole, places[0]'
    row find look_beside 'mov whole, places[0]' ''
    row find look_beside 'mov whole, places[1]' ''
    row find find_lib 'mov whole, places[2]' ''
    row find look_beside 'this_program, text_at, PATH_ROOM' 'this_program, text_at, PATH_ROOM / 64'
    row find look_beside 'if size <= 0 || size >= PATH_ROOM { return }' 'if size <= 0 || size >= PATH_ROOM || answer[size - 1] = 41 { return }'
    row find look_beside 'readlink(this_program,' 'readlink("/proc/self/cwd",'
    row find path_of 'mov strbuf_add(path, declared), status' 'mov strbuf_add(path, "print.j10"), status'
    row find find_lib 'if status != -ENOENT && status != -ENOTDIR && status != -ENAMETOOLONG {' 'if status = 99 {'
    row find find_lib 'if same != 0 {' 'if same = 99 {'
    row find after 'if line[0] != letter { return 0 }' ''
    row find stamp_of 'if rest != 0 {' 'if rest = 0 {'
    row find stamp_of 'mov rest, name' 'mov 0, rest[version.len] ~~ mov rest, name'
    row find stamp_of 'lea no_stamp, name' 'lea version, name'
    row find stamp_of "cmp '#', line[0]" "cmp line, line"
    row find other_version 'mov 0, kept[size - 1]' ''
    row find no_lib 'if place != 0 {' 'if place != 0 && i != 1 {'
    row find declarations 'call find_lib()' ''
    # The script for a new computer
    row first:0 write_s '[ -f self/where.j10 ] ||' ':'
    row first:0 write_s '*.s) cp "$a" "$KEPT" ;;' '*.s) head -n 9 "$a" > "$KEPT" ;;'
    row first:0 write_s 'cp "$d/check.s" self/check.s' 'cp "$d/check.s" check.s'
    row first:0 own_environment 'unset "$v"' ':'
    row first:4 own_environment 'unset "$v"' ':'
    row first:4 own_environment 'JP10_TEST_BUILD JP10_SYSCALLS' 'JP10_SYSCALLS'
    row first:4 own_environment 'LDEMULATION GNUTARGET' 'GNUTARGET'
    row first:0 own_environment '[ -z "$cleared" ] ||' ':'
    row first:0 own_environment '+set}' ':-}'
    row first:3 look_first '= 1 ] ||' '-ge 0 ] ||'
    row first:3 look_first '= 1 ] ||' '-ge 1 ] ||'
    row first:3 look_first 'case $root in' 'case x in'
    row first:3 look_first '[ -f self/check.s ] ||' '[ -d self ] ||'
    row first:1 make_room 'cd "$FIRST_ROOT" && ' ''
    row first:2 make_room "trap 'rm -rf \"\$new\"' EXIT" ''
    row first:1 first_one 's/[&|]/\\&/g' 's/[&]/\\&/g'
    row first:1 first_one '"$to/lib/' '"/lib/'
    row first:1 first_one 'ld -e start' 'ld -e 0'
    row first:2 first_one 'as -o "$new/first.o" "$new/first.s" &&' 'rm -f self/check; as -o "$new/first.o" "$new/first.s" &&'
    row first:1 write_where 'built_dir =' 'built_dir  ='
    row first:2 write_where '> "$new/self/where.j10"' '> self/where.j10'
    row first:3 build_twice '|| differ' '|| :'
    row first:3 build_twice '|| differ' '|| { in_place; exit 1; }'
    row first:2 build_twice 'by second ||' 'by second || rm -f self/check ||'
    row first:3 differ '"$new/second.map" self/check.1.jplmap' '"$new/second.map" self/check.1.map'
    row first:3 differ '[ ! -f self/check ] ||' ':'
    row first:1 in_place 'mv -f "$new/self/check.jplmap" self/check.jplmap' ':'
}

# The .s that TRANSLATOR builds, or nothing.
assembly() {
    mkdir -p "$3"
    cp self/asm/*.j10 "$3/"
    AS_SAVE=$4 PATH="$PWD/$top/bin:$PATH" timeout 20 "$1" build $flag "$3/$2.j10" > /dev/null 2>&1
    rm -rf "$3"
}

# Do ./jp10-seed and TRANSLATOR agree on TEST?  Every timeout is the one in $top/limit,
# which writes in the file STOPPED what it had to stop.  The tests write in SPENT what
# used up its processor time.  What the test says is in $3/test.said.
agree() {
    STOPPED=$PWD/$3/stopped
    SPENT=$PWD/$3/spent
    # (and in UNBUILT what they made of the files of the translator, and does not build)
    UNBUILT=$PWD/$3/unbuilt
    export STOPPED SPENT UNBUILT
    rm -f "$STOPPED" "$SPENT" "$UNBUILT" "$3/test.said"
    if [ "$2" = drive ] || [ "$2" = users ] || [ "$2" = header ] || [ "$2" = mem ] || [ "$2" = map ] || [ "$2" = vals ] || [ "$2" = trap ] || [ "$2" = elseif ] || [ "$2" = calltest ] || [ "$2" = notes ] || [ "$2" = ask ] || [ "$2" = upgrade ] || [ "$2" = deep ] || [ "$2" = lists ] || [ "$2" = loud ] || [ "$2" = wasc ] || [ "$2" = grid ] || [ "$2" = samples ] || [ "$2" = readmap ] || [ "$2" = report ] || [ "$2" = time ] || [ "$2" = find ]; then
        t=self/dtest.sh
        [ "$2" = drive ] || t=self/utest.sh
        [ "$2" != header ] || t=self/htest.sh
        [ "$2" != mem ] || t=self/mtest.sh
        [ "$2" != map ] || t=self/ltest.sh
        [ "$2" != vals ] || t=self/vtest.sh
        [ "$2" != trap ] || t=self/ttest.sh
        [ "$2" != elseif ] || t=self/etest.sh
        [ "$2" != calltest ] || t=self/qtest.sh
        [ "$2" != notes ] || t=self/ntest.sh
        [ "$2" != ask ] || t=self/ktest.sh
        [ "$2" != upgrade ] || t=self/gtest.sh
        [ "$2" != deep ] || t=self/xtest.sh
        [ "$2" != lists ] || t=self/stest.sh
        [ "$2" != loud ] || t=self/wtest.sh
        [ "$2" != wasc ] || t=self/otest.sh
        [ "$2" != samples ] || t=self/ztest.sh
        [ "$2" != readmap ] || t=self/maptest.sh
        [ "$2" != report ] || t=self/reptest.sh
        [ "$2" != time ] || t=self/timetest.sh
        [ "$2" != find ] || t=self/findtest.sh
        part="0 24"
        # (part 0 of the grid tests the table too, and that is not what is broken here)
        [ "$2" != grid ] || t=self/grid.sh part="1 9"
        # Only self/ttest.sh, self/gtest.sh and self/grid.sh read JP10_PART here.
        DTEST_FIRST=1 JP10_PART="$part" timeout 90 sh $t "$1" > "$3/test.said" 2>&1
        same=$?
        # A broken one may be deaf to the signal that ends it.
        pkill -KILL -f "^$PWD/$1 "
        return "$same"
    fi
    if [ "$2" = learn ]; then
        JP10_LEARN_SHORT=1 JP10_LEARN_SEEDS=12 JP10_BUILT=1 DTEST_FIRST=1 JP10_PART= \
            timeout 90 sh self/learntest.sh work "$1" > "$3/test.said" 2>&1
        return $?
    fi
    if [ "$2" = learncmd ]; then
        JP10_LEARN_SHORT=1 JP10_LEARN_SEEDS=1 JP10_BUILT=1 DTEST_FIRST=1 JP10_PART= \
            timeout 90 sh self/cmdtest.sh "$1" > "$3/test.said" 2>&1
        return $?
    fi
    if [ "$2" = learnread ]; then
        JP10_LEARN_SHORT=1 JP10_LEARN_SEEDS=12 JP10_BUILT=1 DTEST_FIRST=1 JP10_PART= \
            timeout 90 sh self/learntest.sh "$1" > "$3/test.said" 2>&1
        return $?
    fi
    case $2 in first:*)
        # The script is what is broken here, and the translator whole
        script=$3/first.sh
        [ -f "$script" ] || script=self/first.sh
        DTEST_FIRST=1 JP10_PART="${2#first:} 5" timeout 90 sh self/ytest.sh "$1" "$script" > "$3/test.said" 2>&1
        return $?
        ;;
    esac
    case $2 in guard:*)
        JP10_BUILT=1 timeout 90 sh self/jtest.sh "$1" "${2#guard:}" > "$3/test.said" 2>&1
        return $?
        ;;
    esac
    name=${2#*:}
    flag=
    case $2 in check:* | both:*) flag=--check ;; esac
    JP10_TEST_BUILD=0
    case $2 in test:* | both:*) JP10_TEST_BUILD=1 ;; esac
    export JP10_TEST_BUILD
    verb=asm
    case $2 in regs:*) verb=regs ;; esac
    ./jp10-seed $verb $flag "self/asm/$name.j10" > "$3/c.out" 2> "$3/c.err"
    cs=$?
    timeout 20 "$1" $verb $flag "self/asm/$name.j10" > "$3/j.out" 2> "$3/j.err"
    js=$?
    [ "$js" -eq "$cs" ] || { echo "FAIL $2: status $js, and ./jp10-seed's is $cs" > "$3/test.said"; return 1; }
    alike "$2, standard output" "$3/c.out" "$3/j.out" > "$3/test.said" || return 1
    alike "$2, standard error" "$3/c.err" "$3/j.err" > "$3/test.said" || return 1
    [ $verb = asm ] || return 0
    # Some tests are for what ./jp10-seed refuses.
    [ "$cs" -eq 0 ] || return 0
    grep -q '^program ' "self/asm/$name.j10" || return 0
    # The same folder for both: its name is in the .s.
    rm -f "$3/c.s" "$3/j.s"
    assembly ./jp10-seed "$name" "$3/b" "$3/c.s"
    assembly "$1" "$name" "$3/b" "$3/j.s"
    [ -f "$3/c.s" ] || { echo "no .s of $2"; exit 2; }
    alike "$2, the .s" "$3/c.s" "$3/j.s" > "$3/test.said"
}

# alike WHAT SEED OTHER: are the two files the same?  If not, it says where the other differs.
alike() {
    ! cmp -s "$2" "$3" || return 0
    [ -s "$3" ] || { echo "FAIL $1: there is none"; return 1; }
    at=$(cmp "$2" "$3" 2>&1 | sed -n 's/.* line \([0-9]*\)$/\1/p')
    echo "FAIL $1, line ${at:-1}: $(sed -n "${at:-1}{p;q}" "$3")"
    return 1
}

# The check that failed: the first line with FAIL of what the test said, or its last line.
check_that_failed() {
    line=$(grep -a -m 1 '^FAIL' "$1/test.said") || line="no line with FAIL, and at the end: $(tail -n 1 "$1/test.said")"
    printf '    %s\n' "$line" | cut -c 1-200
}

# The program that a copy is built of, for TEST
program_of() { case $1 in learnread) echo learnshow ;; learn) echo learnwork ;; *) echo check ;; esac; }

# (self/ftest.sh gives a file that is not in the translator)
files="${BROKEN_FILES:-self/check.j10 self/guard.j10 self/drive.j10 self/scan.j10 self/users.j10 self/header.j10 self/linemap.j10 self/ptree.j10 self/samples.j10 self/readmap.j10 self/report.j10 self/time.j10 self/findlib.j10 self/learnread.j10 self/learn.j10 self/first.sh}"

if [ "${1:-}" = fit ]; then
    if [ -n "${2:-}" ]; then
        cat "$2"
    else
        row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"; }
        rows
    fi | awk -F '\t' '
        # The rows are first, from standard input.
        FILENAME == PARTS { if (/^PARTS="/) { gsub(/^PARTS="|"$/, ""); m = split($0, w, " "); for (i = 1; i <= m; i++) part[w[i]] = 1 }; next }
        FILENAME == "-" { n++; test[n] = $1; func_of[n] = $2; old[n] = $3; new[n] = $4; next }
        /^function .* \{$/ { f = substr($0, 10, length($0) - 11); there[f]++ }
        FILENAME ~ /\.sh$/ && /^[a-z_]+\(\) \{$/ { f = substr($0, 1, length($0) - 4); there[f]++; in_sh[f] = 1 }
        f != "" { for (i = 1; i <= n; i++) if (func_of[i] == f) {
            many = split(old[i], o, " @@ ")
            for (k = 1; k <= many; k++) if (index($0, o[k])) hits[i, k]++
        } }
        $0 == "}" { f = "" }
        END {
            for (i = 1; i <= n; i++) {
                name = test[i]
                sub(/^152:/, "", name)
                sub(/^[a-z]*:/, "", name)
                t = "self/asm/" name ".j10"
                why = ""
                if (func_of[i] == "send_signal") why = "no copy may have that one broken"
                else if (test[i] ~ /^first:/) { if (name !~ /^[0-4]$/) why = "self/ytest.sh has no part " name }
                else if (test[i] ~ /^(152:)?guard:/) { if (!(name in part)) why = "self/jtest.sh has no part " name }
                else if (name !~ /^(drive|users|header|mem|map|vals|trap|elseif|calltest|notes|ask|upgrade|deep|lists|loud|wasc|grid|samples|readmap|report|time|find|learnread|learn|learncmd)$/ && (getline line < t) < 0) why = "there is no test " t
                if (why != "") ;
                else if (there[func_of[i]] != 1) why = "there is not one function " func_of[i]
                else if ((test[i] ~ /^first:/) != (func_of[i] in in_sh)) why = "a test first:PART is for self/first.sh, and no other is"
                else if (old[i] == new[i]) why = "it changes nothing"
                else for (k = split(old[i], o, " @@ "); k >= 1; k--) {
                    if (hits[i, k] == 0) why = "its text is not in the function"
                    else if (hits[i, k] > 1) why = "its text is in " hits[i, k] " lines"
                }
                close(t)
                if (why != "") { print test[i] ", " func_of[i] ": " old[i] ": " why; bad = 1 }
            }
            if (n == 0) { print "there are no rows"; bad = 1 }
            if (!bad) print n
            exit bad
        }
    ' PARTS=self/jtest.sh self/jtest.sh - $files
    exit
fi

# whole TOP TEST FOLDER: TEST on a copy of the translator with nothing broken, in TOP/FOLDER.
# What was wrong goes in its file verdict.  When nothing was, the copy goes, and there is
# TOP/FOLDER.fine: a copy that dies on the way leaves none, and does not count as good.
if [ "${1:-}" = whole ]; then
    top=$2 test=$3 here=$2/$4
    cp -a "$top/whole" "$here" || exit 1
    PATH=$PWD/$top/limit:$PATH
    agree "$here/$(program_of "$test")" "$test" "$here"
    same=$?
    if [ -s "$here/stopped" ]; then
        echo "a time limit stopped it with nothing broken: timeout $(head -n 1 "$here/stopped")"
    elif [ -s "$here/spent" ]; then
        echo "it used up its processor time with nothing broken: $(head -n 1 "$here/spent")"
    elif [ "$same" -ne 0 ]; then
        echo "./jp10-seed and self/check differ with nothing broken"
    else
        echo fine
    fi > "$here/verdict"
    [ "$(cat "$here/verdict")" != fine ] || { mv "$here/verdict" "$here.fine"; rm -rf "$here"; }
    exit 0
fi

if [ "${1:-}" = one ]; then
    top=$2
    here=$top/$3
    PATH=$PWD/$top/limit:$PATH
    IFS='	' read -r test func old new < "$here/row"
    ends=
    case $test in 152:*) ends=152 test=${test#152:} ;; esac
    cp self/*.j10 "$here/"
    src=$(grep -l -e "^function $func {" -e "^$func() {" $files)
    F=$func O=$old N=$new awk '
        BEGIN {
            f = ENVIRON["F"]
            many = split(ENVIRON["O"], o, " @@ ")
            split(ENVIRON["N"], n, " @@ ")
            for (i = 1; i <= many; i++) gsub(/ ~~ /, "\n", n[i])
        }
        $0 == "function " f " {" || $0 == f "() {" { in_it = 1 }
        in_it {
            for (i = 1; i <= many; i++)
                if (at = index($0, o[i])) { $0 = substr($0, 1, at - 1) n[i] substr($0, at + length(o[i])); hits[i]++; break }
        }
        $0 == "}" { in_it = 0 }
        { print }
        END { for (i = 1; i <= many; i++) if (hits[i] != 1) exit 1 }
    ' "$src" > "$here/${src#self/}" || { printf '%s\n' "BAD ROW  $test, $func: $old"; exit; }
    prog=$(program_of "$test")
    tr=$here/$prog
    case $test in first:*) tr=$top/whole/check ;; esac
    if [ "${test#first:}" = "$test" ] && ! sh self/part.sh build ./jp10-seed build "$here/$prog.j10" > "$here/built" 2>&1; then
        # In one piece: other jobs write to the same file.
        printf '%s\n' "NOT TESTED  $test, $func: $old: the copy does not build
$(sed 's/^/    /' "$here/built" | head -n 4)"
    elif [ "${test#first:}" != "$test" ] && ! sh -n "$here/first.sh" 2> "$here/built"; then
        printf '%s\n' "NOT TESTED  $test, $func: $old: the copy is no shell script
$(sed 's/^/    /' "$here/built" | head -n 4)"
    elif [ "${test#first:}" = "$test" ] && ! grep -q "^file [0-9]* [0-9]* [0-9a-f]* ${src#self/}\$" "$here/$prog.jplmap"; then
        # What is not in the program was not built, so nobody knows whether it can be.
        printf '%s\n' "NOT TESTED  $test, $func: $old: $prog.j10 does not use $src"
    else
        agree "$tr" "$test" "$here"
        same=$?
        if [ -s "$here/unbuilt" ]; then
            printf '%s\n' "NOT TESTED  $test, $func: $old: a program of its test does not build
$(sed 's/^/    /' "$here/unbuilt" | head -n 5)"
        elif [ -s "$here/stopped" ]; then
            printf '%s\n' "NOT TESTED  $test, $func: $old: a time limit stopped it
$(sed 's/^/    timeout /' "$here/stopped" | head -n 4)"
        elif [ -n "$ends" ] && [ ! -s "$here/spent" ]; then
            printf '%s\n' "MISSED   $test, $func: $old: it did not end with 152$([ "$same" -eq 0 ] || { echo; check_that_failed "$here"; })"
        elif [ -z "$ends" ] && [ -s "$here/spent" ]; then
            printf '%s\n' "NOT TESTED  $test, $func: $old: it used up its processor time (152), and its row does not say so
$(sed 's/^/    /' "$here/spent" | head -n 4)"
        elif [ "$same" -eq 0 ]; then
            printf '%s\n' "MISSED   $test, $func: $old"
        else
            printf '%s\n' "caught   $test, $func: $old${ends:+ (ended with 152)}
$(check_that_failed "$here")"
        fi
    fi
    rm -rf "$here"
    exit
fi

top=$(mktemp -d)
trap 'rm -rf "$top"' EXIT
mkdir "$top/bin" "$top/limit" "$top/whole"
cat > "$top/limit/timeout" << 'END'
#!/bin/sh
/usr/bin/timeout "$@"
status=$?
[ "$status" -ne 124 ] || echo "$*" >> "$STOPPED"
exit "$status"
END
chmod +x "$top/limit/timeout"
cat > "$top/bin/as" << 'END'
#!/bin/sh
for a in "$@"; do
    case $a in
        *.s) cp "$a" "$AS_SAVE" ;;
    esac
done
exec /usr/bin/as "$@"
END
chmod +x "$top/bin/as"

n=0
row() {
    n=$((n + 1))
    mkdir "$top/$n"
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" > "$top/$n/row"
    echo "${1#152:}" >> "$top/tests"
}
if [ "${1:-}" = run ]; then
    ! cut -f2 "$2" | grep -qx send_signal || { echo "no copy may have send_signal broken"; exit 2; }
    while IFS='	' read -r a b c d; do row "$a" "$b" "$c" "$d"; done < "$2"
else
    rows
fi

jobs=$(sh self/jobs.sh) || exit 2
sh self/part.sh build make -s jp10-seed self/where.j10 tests/tools/noreap tests/tools/stopat tests/tools/ptyrun tests/tools/nochld tests/tools/hashagree || exit 2
cp self/*.j10 "$top/whole/"
sh self/part.sh build ./jp10-seed build "$top/whole/check.j10" || exit 2
if grep -qxE 'learnread|learn' "$top/tests"; then
    sh self/part.sh build sh self/learntest.sh build \
        && sh self/part.sh build ./jp10-seed build "$top/whole/learnshow.j10" \
        && sh self/part.sh build ./jp10-seed build "$top/whole/learnwork.j10" || exit 2
fi
# with_nothing_broken WHY FOLDER: says so, with what the test said from its first FAIL, and keeps all of it
with_nothing_broken() {
    echo "FAIL $test: $1"
    # (what is there from an earlier run says nothing of this one)
    rm -f self/scratch/broken.said
    [ -f "$2/test.said" ] || { echo "    (it did not get as far as its test)"; exit 1; }
    cp "$2/test.said" self/scratch/broken.said
    if grep -aq '^FAIL' self/scratch/broken.said; then
        sed -n '/^FAIL/,$p' self/scratch/broken.said | head -n 12
    else
        tail -n 12 self/scratch/broken.said
    fi | cut -c 1-200 | sed 's/^/    /'
    echo "    (all that it said is in self/scratch/broken.said)"
    exit 1
}
# Every test agrees with nothing broken, or a difference would say nothing.  $jobs at once, each
# on a copy of its own, as agree ends every program that is left of the copy it was given.  Those
# with a limit on time come after that, alone.  All of them run; the first in the list that was not
# fine is shown.
sort -u "$top/tests" | awk '{ print $0, "whole." NR }' > "$top/tried"
grep '^guard:\|^time ' "$top/tried" > "$top/alone"
grep -v '^guard:\|^time ' "$top/tried" > "$top/beside"
xargs -r -P "$jobs" -L 1 sh self/broken.sh whole "$top" < "$top/beside"
xargs -r -L 1 sh self/broken.sh whole "$top" < "$top/alone"
while read -r test at; do
    [ ! -f "$top/$at.fine" ] || continue
    with_nothing_broken "$(cat "$top/$at/verdict" 2> /dev/null || echo "it gave no result with nothing broken")" "$top/$at"
done < "$top/tried"
seq 1 "$n" | xargs -P "$jobs" -I{} sh self/broken.sh one "$top" {} > "$top/said"
cat "$top/said"
caught=$(grep -c '^caught' "$top/said")
echo "broken $n"
echo "caught $caught"
echo "not tested $(grep -c '^NOT TESTED' "$top/said")"
[ "$caught" -eq "$n" ]
