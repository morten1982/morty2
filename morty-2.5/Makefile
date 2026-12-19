# Build the native terminal and Unicode modules for the local Lua 5.4.
CC ?= cc
PKG_CONFIG ?= pkg-config
LUA ?= lua5.4
LUA_CFLAGS ?= $(shell $(PKG_CONFIG) --cflags lua5.4)
UNISTRING_LIBS ?= -lunistring
CFLAGS ?= -O2 -Wall -Wextra

.PHONY: all native test
all: native
native: libs/raw_mode.so libs/resize.so libs/unicode_native.so

libs:
	mkdir -p $@

libs/raw_mode.so: c_src/raw_mode.c | libs
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LUA_CFLAGS) -fPIC -shared $< -o $@ $(LDFLAGS)

libs/resize.so: c_src/resize.c | libs
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LUA_CFLAGS) -fPIC -shared $< -o $@ $(LDFLAGS)

libs/unicode_native.so: c_src/unicode_native.c | libs
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LUA_CFLAGS) -fPIC -shared $< -o $@ $(LDFLAGS) $(UNISTRING_LIBS)

test: native
	LUA="$(LUA)" python3 tests/terminal.py
	"$(LUA)" tests/unicode.lua
