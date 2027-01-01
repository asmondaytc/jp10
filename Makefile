# Makefile for jp10.
#
#   make                    build jp10-seed, the translator in C, and with it
#                           jp10, the one written in JP10 (self/check.j10)
#   make test               build it and run every test
#   make bench              what translating costs, against bench/translate/BASELINE
#   make install            put jp10 and jp10-seed in /usr/local/bin, and the
#                           libraries, the editor plugin and the source of
#                           jp10 in /usr/local/share/jp10
#   make install DIR=FOLDER put all of it in FOLDER (FOLDER/jp10, FOLDER/lib,
#                           FOLDER/editor, FOLDER/self)
#   make apps               build the programs in apps/: jpterm, a terminal window, and
#                           mdedit, a markdown editor (GTK 3); it copies nothing
#   make public-list        accept lib/'s public declarations as they are now
#   make clean              remove what make built

CC      = gcc
CFLAGS  = -std=c99 -Wall -Wextra -pedantic -O1 -g

# Where jp10 finds the system call declarations.
SYSCALLS = $(CURDIR)/lib/syscalls.j10

SOURCES = src/main.c src/common.c src/read.c src/parse.c src/check.c src/regcheck.c \
          src/lower.c src/write.c src/map.c src/header.c src/users.c src/notes.c src/asks.c src/instr.c src/learn.c src/learn_read.c

all: jp10

# The folder jp10 is built for, kept in .jp10-folder: jp10 reads that
# folder's lib/, so a copy of the project (cp -a keeps the times, and
# with them an old jp10) must build it again.  The file is written only
# when the folder is not the one it holds, so jp10 is built again only
# then.
.jp10-folder: FORCE
	@[ "$$(cat $@ 2> /dev/null)" = "$(CURDIR)" ] || echo "$(CURDIR)" > $@

# jp10 is self/check by another name, so it is always the one built last.
jp10: self/check
	@[ "$$(readlink $@)" = self/check ] || ln -sf self/check $@

jp10-seed: $(SOURCES) src/jp10.h src/learn.h .jp10-folder
	$(CC) $(CFLAGS) -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

# The same folder for the translator written in JP10 (self/): a library
# with the whole path of lib/ in it, written again when the folder changes.
# Its .s files have the same .file lines as jp10-seed's that way.  make install
# writes one with the folder it installs in.
WHERE = printf '%s\n' '\# Written by make: where lib/ is, when it is not beside jp10.' \
	    'library where' '' \
	    'text    public built_dir = "$(1)/lib/"'
self/where.j10: .jp10-folder Makefile
	@$(call WHERE,$(CURDIR)) > $@

SELF = self/check.j10 self/guard.j10 self/drive.j10 self/findlib.j10 self/instr.j10 self/ptree.j10 self/scan.j10 self/users.j10 \
       self/header.j10 self/linemap.j10 self/samples.j10 self/readmap.j10 self/report.j10 self/time.j10 self/learn.j10 self/learnread.j10
self/check: jp10-seed self/where.j10 $(SELF) $(wildcard lib/*.j10)
	./jp10-seed build self/check.j10

# Programs the tests use: the forms checker and the agreement generator.
TOOLS = tests/tools/formcheck tests/tools/agree tests/tools/pathcheck \
        tests/tools/contract tests/tools/argorder tests/tools/mutate \
        tests/tools/bytes tests/tools/layout tests/tools/memagree \
        tests/tools/ptragree tests/tools/divagree tests/tools/printagree \
        tests/tools/stragree tests/tools/doccheck tests/tools/regsagree \
        tests/tools/ptyrun tests/tools/heapagree tests/tools/decagree \
        tests/tools/statsc tests/tools/cagree tests/tools/xwdpng \
        tests/tools/hdrcheck tests/tools/words tests/tools/jumpagree tests/tools/globagree tests/tools/sortagree \
        tests/tools/strbufagree tests/tools/hashagree tests/tools/wideagree tests/tools/bitopsagree tests/tools/proctell tests/tools/noreap tests/tools/nochld tests/tools/bothwait tests/tools/argmix \
        tests/tools/dupesfolder tests/tools/learnagree tests/tools/cgen \
        tests/tools/wallcheck tests/tools/wallsee tests/tools/timelimit \
        tests/tools/mdagree tests/tools/mdref tests/tools/mdplaces \
        tests/tools/stopat tests/tools/errwords tests/tools/mdpress tests/tools/mdedits tests/tools/mdacts tests/tools/mdsteps tests/tools/utf8agree \
        tests/tools/mdlooks tests/tools/fontpaint tests/tools/xfake tests/tools/screenagree tests/tools/selagree tests/tools/ringagree tests/tools/wrapagree tests/tools/termscene tests/tools/wholepictures

# glibc stops a tool that writes past a buffer, on every system: Ubuntu's gcc
# has this on by itself, Debian's has not (-U first, as one that has it warns)
FORTIFY = -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2
tests/tools/%: tests/tools/%.c
	$(CC) -std=c99 -Wall -Wextra -O1 $(FORTIFY) -o $@ $<

# learnagree holds the lessons' C
tests/tools/learnagree: tests/tools/learnagree.c learn/*.c tests/learn/*.c
	$(CC) -std=c99 -Wall -Wextra -O1 $(FORTIFY) -o $@ $< -lm

tests/tools/nochld: tests/tools/nochld.j10 jp10-seed
	./jp10-seed build $<

test: jp10 jp10-seed $(TOOLS)
	sh tests/run_tests.sh

# Memory, time and size of both translators.  Not part of make test: it wants a
# computer with nothing else to do.
bench:
	sh bench/translate/run.sh

# The quick run, for everyday work: small counts, and only the broken
# copies of what changed (tests/run_tests.sh, JP10_QUICK).  make test is
# the test before a push.
check: jp10 jp10-seed $(TOOLS)
	JP10_QUICK=1 sh tests/run_tests.sh

# Do the tests notice when one of their own tools fails or does nothing?
# For when tests/run_tests.sh changes; make test does not run it.
sabotage: jp10 jp10-seed $(TOOLS)
	sh tests/sabotage.sh

# The two programs in apps/, each where its source is.  jpterm needs no C library;
# mdedit needs GTK 3, and without it jpterm is still built.
apps: jp10
	./jp10 build apps/jpterm/jpterm.j10
	./jp10 build apps/mdedit/mdedit.j10

# The list of every public declaration in lib/, as it is now (stage 9):
# make test fails when one changes without a note in its library's
# Changes banner.
public-list: jp10
	sh tests/public-list.sh write

clean:
	rm -f jp10 jp10-seed jp10-sanitize .jp10-folder self/where.j10 self/check $(TOOLS)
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

# make install: jp10 and jp10-seed go in /usr/local/bin, and lib/, the editor
# plugin and the source of jp10 in /usr/local/share/jp10.  With DIR=FOLDER
# everything goes in FOLDER.  jp10 looks for its lib/ beside itself, then in
# ../share/jp10/lib, and then in the path built into it (docs/papers/lib-beside.md);
# jp10-seed has only that path.  So both are built again here, for the folder it
# goes in.  A DIR that make and the shell do not read as the same folder is
# refused, as jp10-seed would look for its lib/ in another one; and so is an old
# lib/ beside where jp10 goes, which jp10 would take before the new one.  (jp10 is built in that folder, as
# self/first.sh does it, so the two are the same to the byte.)
SHARE = $(if $(DIR),$(DIR),/usr/local/share/jp10)
BIN = $(if $(DIR),$(DIR),/usr/local/bin)
BUILT_IN = $(abspath $(SHARE))/lib
install: $(SOURCES) src/jp10.h src/learn.h $(SELF)
	@case '$(DIR)' in "~"*) goes='a folder named ~ here: the shell left the ~ as it is' ;; \
	    *) goes=$$(realpath -ms -- '$(SHARE)')/lib ;; esac; \
	if [ "$$goes" != '$(BUILT_IN)' ]; then \
	    echo 'make install: jp10-seed would not find its libraries, so nothing is installed'; \
	    echo "    They would go in:   $$goes"; \
	    echo '    It would look in:   $(BUILT_IN)'; \
	    echo '    That path is built into it.  Give the whole path of a folder, with no spaces in it.'; \
	    exit 2; \
	fi
	@if [ -z '$(DIR)' ] && [ -e "$(BIN)/lib/syscalls.j10" ]; then \
	    echo 'make install: jp10 would take the old libraries in $(BIN)/lib, so nothing is installed'; \
	    echo '    An installation with DIR=$(BIN) put them there.  Look at them, and move that folder away.'; \
	    exit 2; \
	fi
	mkdir -p "$(BIN)" "$(SHARE)/lib" "$(SHARE)/editor/lite-xl/jp10" "$(SHARE)/self"
	$(CC) $(CFLAGS) -DJP10_SYSCALLS='"$(BUILT_IN)/syscalls.j10"' -o "$(BIN)/jp10-seed" $(SOURCES)
	cp lib/*.j10 "$(SHARE)/lib/"
	cp editor/lite-xl/jp10.lua "$(SHARE)/editor/lite-xl/"
	cp editor/lite-xl/jp10/*.lua editor/lite-xl/jp10/notty.j10 "$(SHARE)/editor/lite-xl/jp10/"
	cp $(SELF) "$(SHARE)/self/"
	@$(call WHERE,$(abspath $(SHARE))) > "$(SHARE)/self/where.j10"
	@case $$TMPDIR in ""|/*) ;; *) export TMPDIR="$(CURDIR)/$$TMPDIR" ;; esac; \
	cd "$(SHARE)" && "$(abspath $(BIN))/jp10-seed" build self/check.j10
	cp "$(SHARE)/self/check" "$(BIN)/jp10.new"
	mv -f "$(BIN)/jp10.new" "$(BIN)/jp10"
	@for f in jp10 jp10-seed; do \
	    "$(BIN)/$$f" check "$(SHARE)/self/check.j10" > /dev/null || { \
	        echo "make install: $(BIN)/$$f does not work with the libraries in $(BUILT_IN)"; exit 2; }; \
	done
	@echo "Installed: $(abspath $(BIN))/jp10, with its libraries in $(BUILT_IN)."
	@case ":$$PATH:" in *":$(abspath $(BIN)):"*) ;; \
	    *) echo "Add it to PATH, such as: export PATH=\"$(abspath $(BIN)):\$$PATH\"" ;; esac

.PHONY: all apps test check bench sabotage clean sanitize install FORCE

# A copy of jp10-seed built with the address and undefined-behaviour
# sanitizers, and every test run with it.  Leak reports are turned off:
# jp10 runs once and exits, so it never frees its memory on purpose.  Every section
# runs, also after failures and after programs that were stopped (JP10_GO_ON=1).
# (-static-libubsan: gcc's shared one writes to standard error whatever log_path says, and
# run_tests.sh wants each report in a file.  What is checked is the same.)
jp10-sanitize: $(SOURCES) src/jp10.h .jp10-folder
	$(CC) $(CFLAGS) -O0 -fsanitize=address,undefined -fno-sanitize-recover=all -static-libubsan \
	    -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

# (jp10-seed: what the broken copies of section 12 may cost is measured against it;
# and self/where.j10: section 19 reads self/ there)
sanitize: jp10-sanitize jp10-seed self/where.j10 $(TOOLS)
	ASAN_OPTIONS=detect_leaks=0 JP10_GO_ON=1 JP10=./jp10-sanitize JP10_SEED=./jp10-sanitize sh tests/run_tests.sh
