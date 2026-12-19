/*
 * Unicode support for Morty. GNU libunistring provides Unicode grapheme
 * boundaries, character widths and properties. These public ABI declarations
 * also allow the module to be compiled with only the runtime library installed.
 * With development headers the same functions are in unigbrk.h, uniwidth.h,
 * and unictype.h.
 */
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <lua.h>
#include <lauxlib.h>

extern void u8_grapheme_breaks(const uint8_t *, size_t, char *);
extern int uc_width(uint32_t, const char *);
extern bool uc_is_property_xid_continue(uint32_t);
extern bool uc_is_property_emoji(uint32_t);
extern bool uc_is_property_emoji_presentation(uint32_t);
extern bool uc_is_property_extended_pictographic(uint32_t);
extern bool uc_is_property_bidi_control(uint32_t);

static int breaks(lua_State *L)
{
    size_t n;
    const uint8_t *s = (const uint8_t *)luaL_checklstring(L, 1, &n);
    char *boundaries = lua_newuserdatauv(L, n ? n : 1, 0);
    if (n) u8_grapheme_breaks(s, n, boundaries);
    lua_newtable(L);
    lua_Integer j = 1;
    for (size_t i = 0; i < n; ++i) {
        if (boundaries[i] || i == 0) {
            lua_pushinteger(L, (lua_Integer)i + 1);
            lua_rawseti(L, -2, j++);
        }
    }
    lua_pushinteger(L, (lua_Integer)n + 1);
    lua_rawseti(L, -2, j);
    return 1;
}

static uint32_t codepoint(lua_State *L)
{
    lua_Integer cp = luaL_checkinteger(L, 1);
    luaL_argcheck(L, cp >= 0 && cp <= 0x10ffff, 1, "invalid codepoint");
    return (uint32_t)cp;
}

static int width(lua_State *L)
{
    lua_pushinteger(L, uc_width(codepoint(L), "UTF-8"));
    return 1;
}

static int props(lua_State *L)
{
    const uint32_t cp = codepoint(L);
    unsigned flags = (uc_is_property_xid_continue(cp) ? 1u : 0u)
                   | (uc_is_property_emoji(cp) ? 2u : 0u)
                   | (uc_is_property_emoji_presentation(cp) ? 4u : 0u)
                   | (uc_is_property_extended_pictographic(cp) ? 8u : 0u)
                   | (uc_is_property_bidi_control(cp) ? 16u : 0u);
    lua_pushinteger(L, flags);
    return 1;
}

int luaopen_unicode_native(lua_State *L)
{
    const luaL_Reg functions[] = {
        {"breaks", breaks}, {"width", width}, {"props", props}, {NULL, NULL}
    };
    luaL_newlib(L, functions);
    return 1;
}
