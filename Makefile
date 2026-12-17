# Makefile for jp10.
#
#   make        build the jp10 command
#   make test   build it and run every test
#   make clean  remove what make built

CC      = gcc
CFLAGS  = -std=c99 -Wall -Wextra -pedantic -O1 -g

# Where jp10 finds the system call declarations.
SYSCALLS = $(CURDIR)/lib/syscalls.j10

SOURCES = src/main.c src/common.c src/read.c src/parse.c src/check.c \
          src/lower.c src/write.c

jp10: $(SOURCES) src/jp10.h
	$(CC) $(CFLAGS) -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

test: jp10
	sh tests/run_tests.sh

clean:
	rm -f jp10 jp10-sanitize tests/hello tests/text tests/escapes
	rm -rf tests/out

.PHONY: test clean sanitize

# A copy of jp10 built with the address and undefined-behaviour
# sanitizers, and every test run with it.  Leak reports are turned off:
# jp10 runs once and exits, so it never frees its memory on purpose.
jp10-sanitize: $(SOURCES) src/jp10.h
	$(CC) $(CFLAGS) -O0 -fsanitize=address,undefined -fno-sanitize-recover=all \
	    -DJP10_SYSCALLS='"$(SYSCALLS)"' -o $@ $(SOURCES)

sanitize: jp10-sanitize
	ASAN_OPTIONS=detect_leaks=0 JP10=./jp10-sanitize sh tests/run_tests.sh
