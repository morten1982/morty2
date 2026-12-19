#include <lua.h>
#include <lauxlib.h>

#include <termios.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>

static struct termios original;
static int is_raw = 0;

static int l_raw(lua_State *L)
{
    int enable = lua_toboolean(L, 1);

    if (enable) {
        if (is_raw)
            return 0;

        if (tcgetattr(STDIN_FILENO, &original) == -1)
            return luaL_error(L, "tcgetattr: %s",
                              strerror(errno));

        struct termios raw = original;

        raw.c_iflag &= ~(BRKINT | ICRNL | INPCK |
                         ISTRIP | IXON);
        raw.c_oflag &= ~OPOST;
        raw.c_cflag |= CS8;
        raw.c_lflag &= ~(ECHO | ICANON | IEXTEN | ISIG);

        raw.c_cc[VMIN] = 1;
        raw.c_cc[VTIME] = 0;

        if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == -1)
            return luaL_error(L, "tcsetattr: %s",
                              strerror(errno));

        is_raw = 1;
    } else {
        if (!is_raw)
            return 0;

        if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &original) == -1)
            return luaL_error(L, "tcsetattr restore: %s",
                              strerror(errno));

        is_raw = 0;
    }

    return 0;
}

static const luaL_Reg terminal_functions[] = {
    {"raw", l_raw},
    {NULL, NULL}
};

int luaopen_raw_mode(lua_State *L)
{
    luaL_newlib(L, terminal_functions);
    return 1;
}
