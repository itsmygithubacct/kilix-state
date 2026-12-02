PROJECT := kilix-state
BUILD_DIR ?= build
PREFIX ?= /usr/local
DESTDIR ?=

CC ?= cc
AR ?= ar
INSTALL ?= install
PYTHON ?= python3

# _XOPEN_SOURCE=700 is POSIX.1-2008 plus XSI (S_ISVTX and friends): glibc and
# the BSDs agree on it, where a bare _POSIX_C_SOURCE hides XSI names on FreeBSD.
CPPFLAGS += -D_XOPEN_SOURCE=700 -D_DEFAULT_SOURCE -Iinclude
WARNINGS := \
	-Wall -Wextra -Wpedantic -Wconversion -Wshadow \
	-Wstrict-prototypes -Wmissing-prototypes -Wformat=2
CFLAGS ?= -O2 -g
override CFLAGS += -std=c11 -fPIC $(WARNINGS)

OBJECTS := $(BUILD_DIR)/kilix_state.o $(BUILD_DIR)/kilix_state_codec.o
STATIC_LIB := $(BUILD_DIR)/lib$(PROJECT).a
SHARED_LIB := $(BUILD_DIR)/lib$(PROJECT).so
TEST_BIN := $(BUILD_DIR)/test-state
SYNC_TEST_BIN := $(BUILD_DIR)/test-directory-sync
BENCH_BIN := $(BUILD_DIR)/bench-state

.PHONY: all benchmark clean install python-benchmark python-check \
	python-wheel sanitize test

all: $(STATIC_LIB) $(SHARED_LIB)

$(BUILD_DIR):
	mkdir -p $@

$(BUILD_DIR)/kilix_state.o: src/kilix_state.c include/kilix_state.h | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/kilix_state_codec.o: src/kilix_state_codec.c \
		include/kilix_state_codec.h | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

$(STATIC_LIB): $(OBJECTS)
	$(AR) rcs $@ $^

$(SHARED_LIB): $(OBJECTS)
	$(CC) -shared $(LDFLAGS) $^ -o $@

$(TEST_BIN): tests/test_state.c $(STATIC_LIB) | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) $< $(STATIC_LIB) $(LDFLAGS) -o $@

$(BENCH_BIN): benchmarks/bench_state.c $(STATIC_LIB) | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) $< $(STATIC_LIB) $(LDFLAGS) -o $@

$(SYNC_TEST_BIN): tests/test_directory_sync.c $(STATIC_LIB) | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) $(CFLAGS) $< $(STATIC_LIB) $(LDFLAGS) -Wl,--wrap=fsync -o $@

test: $(TEST_BIN) $(SYNC_TEST_BIN)
	$(TEST_BIN)
	$(SYNC_TEST_BIN)

benchmark: $(BENCH_BIN)
	$(BENCH_BIN)

python-benchmark: all
	PYTHONPATH=python/src KILIX_STATE_LIBRARY=$(abspath $(SHARED_LIB)) \
		$(PYTHON) benchmarks/bench_python.py

sanitize: | $(BUILD_DIR)
	$(CC) $(CPPFLAGS) -std=c11 -O1 -g3 $(WARNINGS) \
		-fno-omit-frame-pointer -fsanitize=address,undefined \
		-fno-sanitize-recover=undefined \
		src/kilix_state.c src/kilix_state_codec.c tests/test_state.c \
		-o $(BUILD_DIR)/test-state-sanitize
	ASAN_OPTIONS=detect_leaks=1 $(BUILD_DIR)/test-state-sanitize

python-check:
	$(MAKE) -C python check KILIX_STATE_DIR=..

python-wheel:
	$(MAKE) -C python wheel KILIX_STATE_DIR=..

install: all
	$(INSTALL) -d $(DESTDIR)$(PREFIX)/include $(DESTDIR)$(PREFIX)/lib
	$(INSTALL) -m 0644 include/kilix_state.h include/kilix_state_codec.h \
		$(DESTDIR)$(PREFIX)/include/
	$(INSTALL) -m 0644 $(STATIC_LIB) $(SHARED_LIB) $(DESTDIR)$(PREFIX)/lib/

clean:
	rm -rf $(BUILD_DIR)
