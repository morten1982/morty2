![morty](images/morty_256x256.png)


# Morty 2.5 – Morten's Terminal Text Editor written in Lua

This version of Morty ![Morty](https://www.github.com/morten1982/morty) has been completely refactored using 
the AI model Astra 6.3 and equipped with Unicode support. 

Enjoy the beauty of this code !

## Running Morty 2.5 (Linux)

The terminal editor uses Lua 5.4, LuaFileSystem, GNU coreutils and GNU
libunistring (used for Unicode grapheme boundaries and terminal cell widths).
Use a UTF-8 capable terminal and font.

The Linux x86-64 release archive includes Lua and the prebuilt Lua modules.
It needs glibc 2.38 or newer and the system library `libunistring.so.5`.
Unpack the release and run `./start-morty` or `./start-morty ./example.lua`.

For a source checkout, install the development dependencies and compile
the native modules. For Debian 13 / Ubuntu systems:

```sh
sudo apt install lua5.4 lua-filesystem liblua5.4-dev libunistring-dev build-essential pkg-config
make
lua5.4 morty.lua
```

The optional GTK2 frontend is a separate build. See `docs/` for the C modules.

### Regression tests

`make test` runs the pseudoterminal integration tests (Python 3.11 or later)
and the Unicode / syntax highlighting checks. The F5/F8 integration tests
also use `lua` and `gcc` when available. Test data lives inside temporary
directories. Use `make test LUA=/path/to/lua5.4` for another interpreter.


## Find and replace

- **Ctrl+F**: enter a search term and press Enter. Empty Enter clears it.
- **F3 / Shift+F3**: next / previous match, wrapping at the document ends.
- Visible matches are highlighted yellow, the match at the cursor cyan.
  The status line shows the current match and total number, or “No matches”.
- **Ctrl+R**: enter a search term, then replacement text; an empty
  replacement deletes the match. Review the highlighted occurrence.
  Enter replaces one and advances; F3 skips forward, Shift+F3 goes back.
  Ctrl+A replaces all original non-overlapping occurrences in one undoable
  edit. Ctrl+C exits review or cancels an input prompt. Ctrl+U clears input.
- Search state is per tab. Matches update when the document is edited or
  undone. Ctrl+Z / Ctrl+Y undo / redo replacements. Saving remains explicit.

Search matches literal text in original file bytes, is case-sensitive,
and is limited to one line at a time (no regular expressions).
UTF-8 matches respect grapheme boundaries; a combining sequence or joined
emoji cannot be partly replaced. No Unicode normalization is applied.

This release adds 16 terminal regression tests for search, replace, navigation,
undo/redo, and resizing. All 78 terminal tests passed on Debian 13 x86-64.
All 445 existing Unicode and rendering checks also passed.

# What is Morty ?

![pic1](images/quickshot_01.png)

Morty is a terminal code / text editor written in Lua using Ansi Escape Sequences.

It started to become something like kilo (the c editor written in 1000 lines of code).
But as times go by: I thought it would be great to do something like nano. 
If you load a file -> the file extension make it ready for syntax highlighting.
These Languages are supported:
C, CPP, Rust, Pascal,
Lua, Ruby, Python 

you can add some more languages: they are hold in:
highlighter.lua in /modules
The Highlighter is as simple as possible: so multiline comments or strings are
not supported.

![pic2](images/quickshot_02.png)

in commands.lua in /modules: you can change the commands to start with F5.
For example: you can change gcc to another compiler of your choice.
Make sure %s is present either once (script) or twice (compiled language).

## Unicode and file handling

Morty 2.5 accepts UTF-8 input in the editor and filename dialogs.
Document byte offsets, grapheme boundaries and screen cells are tracked
separately. Accents, wide CJK characters, emoji with modifiers,
regional-indicator flags and joined emoji are handled as edit units.
Left/right, backspace, delete, scrolling, selection and undo/redo use these
boundaries. Syntax highlighting never inserts an escape inside a UTF-8 byte
sequence. Bracketed paste inserts multiline text as one undoable edit.

Terminal rendering uses conventional single-width ambiguous characters and
double-width emoji. Actual emoji display depends on the terminal, font and
Unicode version. Morty lays out text left to right and does not implement a
bidirectional text/shaping engine. Terminal control characters, isolated
zero-width characters and invalid UTF-8 bytes display as a replacement
character for safety. Original bytes remain unchanged unless edited.
Tabs are displayed as spaces (editing within a tab expands it); existing
LF/CRLF and a missing final newline are retained.

Saving uses a temporary file in the same directory and renames it after
writing and closing it successfully. The directory must be writable.
Existing symlinks are resolved before saving. Files with multiple hard links
are protected from replacement to avoid splitting the links. When saving a
new buffer over an existing file, press Enter to confirm or Ctrl+C to cancel.
Only execute trusted programs and command templates with F5 or F8.

The Filebrowser requires luafilesystem (lfs) to do some file operation stuff:

![pic3](images/quickshot_03.png)


It uses some shared libs that can be found in /libs 
raw_mode.so and resize.so 
the c files can be found in /c_src
and the how to compile this files can be found in /docs.

raw_mode.so enables to set the editor in raw_mode;
lua has no ability to do this so I have to "glue" it in a c file.

resize.so captures SIGWINCH: the terminal resize event.
Morty should be responsive if you change the terminal size
This is another "Linux only" option.

morty-gui is just a simple GTK2 program that holds an VTE Terminal widget to
make morty.lua as a "window" in GUI mode:

![pic7](images/quickshot_07.png)


Feel free to use this as a blueprint for your stuff or just for learning Lua.
I worked 7 weeks for it. Some parts are AI assisted. E.g:
- the great UNDO / REDO stack :) 
- and the Tabs.lua file.
- m-lua.c has also some AI assisted things in it.
  => it is a snapshot and static linked Lua 5.4 interpreter.
- m-luarocks can install lua-modules via luarocks in the /lib section.
- and of course the nice green monster symbol ;)
 
I'm not a professional developer, just doing this at my freetime for fun.
I used it to learn Lua (string manipulation, I/O stuff; Ansi Sequences)

Feel free to fork it and make it better.

Greetings

Morten.


# Using morty:

Shortcuts 

[Editor]:
---------

- ARROW-Keys         - Move cursor
- Shift Left / Right - unset / set mark at line
- Shift Up / Down    - the same if your terminal can do this
- ALT + Left / Right - set cursor at begin / end of line
- PAGE Up / Down     - Move Cursor one page up / down
- CTRL Left / Right  - select next / previous tab
- CTRL + N           - make new tab
- CTRL + U           - unset all marks, clear Clipboard
- CTRL + C           - copy marked lines -> in Clipboard
- CTRL + X           - cut marked lines -> in Clipboard
- CTRL + V           - paste Clipboard at postion
- CTRL + Z           - Undo
- CTRL + Y           - Redo
- CTRL + S           - Save file
- CTRL + O           - Open Filebrowser
- TAB                - do tab or insert Autocomplete
- CTRL + H           - open Help
- CTRL + Q           - close tab; if last tab -> close Morty
- F5                 - execute script or compile file
- F7                 - select Language for syntax highlighting
- F8                 - show compiler string -> you can add this if you want


[Filebrowser]:
--------------

- CTRL + C           - Close Filebrowser
- CTRL + N           - Make new file or folder
- ENTER              - Select file or folder; if folder, open it
- UP / DOWN
- PAGE Up / Down     - move selection
- DEL                - Delete selection, if folder: delete folder recursiv (!)
                     -> so be careful 
          


Some more pictures.... :



![pic5](images/quickshot_05.png)


![pic4](images/quickshot_04.png)


:) :

![pic8](images/quickshot_08.png)



