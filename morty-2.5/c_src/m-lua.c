#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>

#define LUA_PATHS "libs/?.lua;libs/?/init.lua;libs/share/lua/5.4/?.lua;libs/share/lua/5.4/?/init.lua;"

#define LUA_CPATHS "libs/?.so;libs/lib/lua/5.4/?.so;libs/lib/lua/5.4/?/?.so;"

static void setup_package_paths(lua_State *L)
{
  const char *old_path;
  const char *old_cpath;
  
  lua_getglobal(L, "package");
  
  // package.path
  lua_getfield(L, -1, "path");
  old_path = lua_tostring(L, -1);
  
  if(old_path) 
  {
    size_t size = strlen(LUA_PATHS) + strlen(old_path) + 1;
    char *new_path = malloc(size);
    if(new_path) 
    {
      snprintf(new_path, size, "%s%s", LUA_PATHS, old_path);
      lua_pushstring(L, new_path);
      lua_setfield(L, -3, "path");
      free(new_path);
    }
  }
  
  lua_pop(L, 1);
  
  // package.cpath
  lua_getfield(L, -1, "cpath");
  old_cpath = lua_tostring(L, -1);
  
  if(old_cpath) 
  {
    size_t size = strlen(LUA_CPATHS) + strlen(old_cpath) + 1;
    char *new_cpath = malloc(size);
    
    if(new_cpath)
    {
      snprintf(new_cpath, size, "%s%s", LUA_CPATHS, old_cpath);
      lua_pushstring(L, new_cpath);
      lua_setfield(L, -3, "cpath");
      free(new_cpath);
    }
  }
  
  lua_pop(L, 2);
}

// build lua table arg

static void setup_arg_table(lua_State *L, int argc, char *argv[])
{
  lua_createtable(L, argc, 0);
  
  for(int i = 1; i < argc; i++)
  {
    lua_pushstring(L, argv[i]);
    lua_rawseti(L, -2, i - 1);
  }
  
  lua_setglobal(L, "arg");
}

int main(int argc, char *argv[])
{
  lua_State *L;
  
  if(argc < 2)
  {
    fprintf(stderr, "<< m-lua - Lua 5.4 Interpreter >>\n\n"
                    "usage: %s <lua-script> [args ...]\n\n",
                    argv[0]);
    return 1;
  }
  
  // create Lua
  L = luaL_newstate();
  
  if(L == NULL)
  {
    fprintf(stderr, "cannot init Lua.\n");
    return 1;
  }
  
  // open lua libs
  
  luaL_openlibs(L);
  
  // setup luarocks paths
  
  setup_package_paths(L);
  
  // command line arguments
  
  setup_arg_table(L, argc, argv);
  
  // dofile from Lua
  
  lua_getglobal(L, "dofile");
  lua_pushstring(L, argv[1]);
  
  if(lua_pcall(L, 1, LUA_MULTRET, 0) != LUA_OK)
  {
    const char *error = lua_tostring(L, -1);
    fprintf(stderr, "m-lua: %s\n", error ? error : "unknown error");
    lua_close(L);
    return 1;
  }
  
  lua_close(L);
  return 0;
}

