# Makefile for jp10.
#
#   make                    build the jp10 command, and self/check, the same
#                           translator written in JP10
#   make test               build it and run every test
#   make bench              what translating costs, against bench/translate/BASELINE
#   make install DIR=FOLDER put jp10, its libraries, the editor plugin and
#                           self/check in FOLDER (FOLDER/jp10, FOLDER/lib,
#                           FOLDER/editor, FOLDER/self)
#   make public-list        accept lib/'s public declarations as they are now
#   make clean              remove what make built

CC      = gcc
CFLAGS  = -std=c99 -Wall -Wextra -pedantic -O1 -g

# Where jp10 finds the system call declarations.
SYSCALLS = $(CURDIR)/lib/syscalls.j10

SOURCES = src/main.c src/common.c src/read.c src/parse.c src/check.c src/regcheck.c \
          src/lower.c src/write.c src/map.c src/header.c src/users.c src/notes.c src/asks.c src/instr.c src/learn.c src/learn_read.c

all: jp10 self/check

# The folder jp10 is built for, kept in .jp10-folder: jp10 reads that
# folder's lib/, so a copy of the project (cp -a keeps the times, and
# with them an old jp10) must build it again.  The file is written only
# when the folder is not the one it holds, so jp10 is built again only
# then.
.jp10-folder: FORCE
	@[ "$$(cat $@ 2> /dev/null)" = "$(CURDIR)" ] || echo "$(CURDIR)" > $@

jp10: $(SOURCES) src/jp10.h src/learn.h .jp10-folder
	$(CC) $(CFLAGS) -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

# The same folder for the translator written in JP10 (self/): a library
# with the whole path of lib/ in it, written again when the folder changes.
# Its .s files have the same .file lines as jp10's that way.  make install
# writes one with the folder it installs in.
WHERE = printf '%s\n' '\# Written by make: where lib/ is.  jp10 has the same path built in.' \
	    'library where' '' \
	    'text    public lib_dir  = "$(1)/lib/"' \
	    '        public sys_file = "$(1)/lib/syscalls.j10"'
self/where.j10: .jp10-folder Makefile
	@$(call WHERE,$(CURDIR)) > $@

SELF = self/check.j10 self/guard.j10 self/drive.j10 self/instr.j10 self/ptree.j10 self/scan.j10 self/users.j10 \
       self/header.j10 self/linemap.j10 self/samples.j10 self/readmap.j10 self/report.j10 self/time.j10
self/check: jp10 self/where.j10 $(SELF) $(wildcard lib/*.j10)
	./jp10 build self/check.j10

# Programs the tests use: the forms checker and the agreement generator.
TOOLS = tests/tools/formcheck tests/tools/agree tests/tools/pathcheck \
        tests/tools/contract tests/tools/argorder tests/tools/mutate \
        tests/tools/bytes tests/tools/layout tests/tools/memagree \
        tests/tools/ptragree tests/tools/divagree tests/tools/printagree \
        tests/tools/stragree tests/tools/doccheck tests/tools/regsagree \
        tests/tools/ptyrun tests/tools/heapagree tests/tools/decagree \
        tests/tools/statsc tests/tools/cagree tests/tools/xwdpng \
        tests/tools/hdrcheck tests/tools/words tests/tools/jumpagree tests/tools/globagree tests/tools/sortagree \
        tests/tools/strbufagree tests/tools/hashagree tests/tools/wideagree tests/tools/bitopsagree tests/tools/proctell tests/tools/noreap tests/tools/bothwait tests/tools/argmix \
        tests/tools/dupesfolder tests/tools/learnagree tests/tools/cgen \
        tests/tools/wallcheck tests/tools/wallsee tests/tools/timelimit \
        tests/tools/mdagree tests/tools/mdref tests/tools/mdplaces \
        tests/tools/stopat tests/tools/errwords tests/tools/mdpress tests/tools/mdedits tests/tools/mdacts tests/tools/mdsteps tests/tools/utf8agree \
        tests/tools/mdlooks tests/tools/fontpaint tests/tools/xfake tests/tools/screenagree tests/tools/selagree tests/tools/ringagree tests/tools/wrapagree tests/tools/termscene

# glibc stops a tool that writes past a buffer, on every system: Ubuntu's gcc
# has this on by itself, Debian's has not (-U first, as one that has it warns)
FORTIFY = -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2
tests/tools/%: tests/tools/%.c
	$(CC) -std=c99 -Wall -Wextra -O1 $(FORTIFY) -o $@ $<

# learnagree holds the lessons' C
tests/tools/learnagree: tests/tools/learnagree.c learn/*.c tests/learn/*.c
	$(CC) -std=c99 -Wall -Wextra -O1 $(FORTIFY) -o $@ $< -lm

test: jp10 $(TOOLS)
	sh tests/run_tests.sh

# Memory, time and size of both translators.  Not part of make test: it wants a
# computer with nothing else to do.
bench:
	sh bench/translate/run.sh

# The quick run, for everyday work: small counts, and only the broken
# copies of what changed (tests/run_tests.sh, JP10_QUICK).  make test is
# the test before a push.
check: jp10 $(TOOLS)
	JP10_QUICK=1 sh tests/run_tests.sh

# Do the tests notice when one of their own tools fails or does nothing?
# For when tests/run_tests.sh changes; make test does not run it.
sabotage: jp10 $(TOOLS)
	sh tests/sabotage.sh

# The list of every public declaration in lib/, as it is now (stage 9):
# make test fails when one changes without a note in its library's
# Changes banner.
public-list: jp10
	sh tests/public-list.sh write

clean:
	rm -f jp10 jp10-sanitize .jp10-folder self/where.j10 self/check $(TOOLS)
	rm -f tests/hello tests/text tests/escapes tests/sum tests/flow tests/names tests/steps \
	      tests/calls tests/system tests/preserve tests/tac tests/menu tests/heapdrive \
	      tests/arrays tests/shiftindex tests/printbytes tests/readslists tests/stats tests/csort tests/cexit tests/cprint \
	      tests/fitedge tests/stackkeep tests/ifmem tests/indexplus tests/loops18 tests/returncall tests/divvia
	rm -f tests/files/walkprint tests/files/infoprint tests/files/fileops tests/files/globcheck \
	      tests/files/paths tests/sort/sortcheck tests/sort/sortbad tests/strbuf/strbufdrive \
	      tests/process/processdrive tests/process/withc \
	      tests/hash/hashcheck tests/wide/widecheck tests/bitops/bitopscheck tests/dupes games/lightwall/walltext games/lightwall/lightwall tests/sdl/sdlshow \
	      apps/mdedit/mdshow tests/gtk/gtkshow tests/mdedit/toolrun \
	      tests/mdedit/undorun tests/mdedit/filerun tests/mdedit/lookrun apps/mdedit/mdedit \
	      apps/jpterm/xdemo apps/jpterm/font/bdffont tests/jpterm/keydrive tests/jpterm/jpshow tests/jpterm/jptext tests/jpterm/capcheck apps/jpterm/jpterm
	rm -f tests/*.jplmap tests/*/*.jplmap tests/libs7/*/*.jplmap docs/examples/*.jplmap docs/examples/wrong/*.jplmap \
	      self/*.jplmap bench/*/*.jplmap games/*/*.jplmap apps/*/*.jplmap apps/jpterm/font/*.jplmap
	rm -rf tests/out

# make install DIR=FOLDER: jp10 is built again, to find its libraries in
# FOLDER/lib, and copied there with them and the editor plugin.  That jp10
# then builds self/check there, for the same folder.
install: $(SOURCES) src/jp10.h src/learn.h $(SELF)
	@if [ -z "$(DIR)" ]; then \
	    echo "make install DIR=FOLDER: say which folder, such as: make install DIR=$$HOME/jp10"; \
	    exit 2; \
	fi
	mkdir -p "$(DIR)/lib" "$(DIR)/editor/lite-xl/jp10" "$(DIR)/self"
	$(CC) $(CFLAGS) -DJP10_SYSCALLS='"$(abspath $(DIR))/lib/syscalls.j10"' \
	    -o "$(DIR)/jp10" $(SOURCES)
	cp lib/*.j10 "$(DIR)/lib/"
	cp editor/lite-xl/jp10.lua "$(DIR)/editor/lite-xl/"
	cp editor/lite-xl/jp10/*.lua editor/lite-xl/jp10/notty.j10 "$(DIR)/editor/lite-xl/jp10/"
	cp $(SELF) "$(DIR)/self/"
	@$(call WHERE,$(abspath $(DIR))) > "$(DIR)/self/where.j10"
	"$(DIR)/jp10" build "$(DIR)/self/check.j10"
	@echo "Installed in $(abspath $(DIR)).  Add it to PATH, such as: export PATH=\"$(abspath $(DIR)):\$$PATH\""

.PHONY: all test check bench sabotage clean sanitize install FORCE

# A copy of jp10 built with the address and undefined-behaviour
# sanitizers, and every test run with it.  Leak reports are turned off:
# jp10 runs once and exits, so it never frees its memory on purpose.
jp10-sanitize: $(SOURCES) src/jp10.h .jp10-folder
	$(CC) $(CFLAGS) -O0 -fsanitize=address,undefined -fno-sanitize-recover=all \
	    -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

sanitize: jp10-sanitize $(TOOLS)
	ASAN_OPTIONS=detect_leaks=0 JP10=./jp10-sanitize sh tests/run_tests.sh
