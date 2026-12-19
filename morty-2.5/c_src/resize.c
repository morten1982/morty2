#include <lua.h>
#include <lauxlib.h>

#include <signal.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>

static volatile sig_atomic_t resize_pending = 0;
static struct sigaction old_action;

static void on_sigwinch(int signo)
{
    (void)signo;
    resize_pending = 1;
}

static int l_install(lua_State *L)
{
    struct sigaction action = {0};

    action.sa_handler = on_sigwinch;
    sigemptyset(&action.sa_mask);
    action.sa_flags = 0;

    if (sigaction(SIGWINCH, &action, &old_action) == -1)
        return luaL_error(L, "sigaction failed");

    resize_pending = 0;
    lua_pushboolean(L, 1);
    return 1;
}

static int l_changed(lua_State *L)
{
    sigset_t set, oldset;

    sigemptyset(&set);
    sigaddset(&set, SIGWINCH);

    /* Prevent a race while reading and clearing the flag. */
    sigprocmask(SIG_BLOCK, &set, &oldset);

    int changed = resize_pending;
    resize_pending = 0;

    sigprocmask(SIG_SETMASK, &oldset, NULL);

    lua_pushboolean(L, changed);
    return 1;
}

static int l_size(lua_State *L)
{
    struct winsize ws;
    int fd = STDOUT_FILENO;
    int close_fd = 0;

    if (ioctl(fd, TIOCGWINSZ, &ws) == -1) {
        fd = open("/dev/tty", O_RDONLY | O_CLOEXEC);
        if (fd == -1)
            return luaL_error(L, "cannot open terminal");

        close_fd = 1;

        if (ioctl(fd, TIOCGWINSZ, &ws) == -1) {
            int err = errno;
            close(fd);
            return luaL_error(L, "TIOCGWINSZ failed: %s",
                              strerror(err));
        }
    }

    if (close_fd)
        close(fd);

    lua_pushinteger(L, ws.ws_row);
    lua_pushinteger(L, ws.ws_col);
 
    return 2;
}

static int l_uninstall(lua_State *L)
{
    if (sigaction(SIGWINCH, &old_action, NULL) == -1)
        return luaL_error(L, "sigaction restore failed");

    resize_pending = 0;
    return 0;
}

static const luaL_Reg resize_funcs[] = {
    {"install",   l_install},
    {"changed",   l_changed},
    {"size",      l_size},
    {"uninstall", l_uninstall},
    {NULL, NULL}
};

int luaopen_resize(lua_State *L)
{
    luaL_newlib(L, resize_funcs);
    return 1;
}

//
// resize.install() – registriert den SIGWINCH-Handler.
//
// resize.changed() – prüft, ob ein Resize stattgefunden hat, und setzt das Flag zurück.
//
// resize.size() – liefert die aktuelle Terminalbreite und -höhe.
//
// resize.uninstall() - stellt den vorherigen Signal-Handler wieder her. 
//    Rufe es nur auf, wenn resize.install() erfolgreich war und 
//    du den Handler nicht anderweitig ersetzt hast.
//
