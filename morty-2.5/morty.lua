local source = debug.getinfo(1, "S").source 
APP_DIR = source:sub(2):match("^(.*[/\\])")
APP_DIR = APP_DIR or "./"

package.cpath = APP_DIR .. "libs/?.so;" .. package.cpath
package.path = APP_DIR .. "?.lua;" .. 
               APP_DIR .. "modules/?.lua"

local ansi = require("ansi")				    -- > ansi escape seq
local raw_mode = require("raw_mode")	  -- > enable raw mode
local resize = require("resize")        -- > get SIGWINCH -> Terminalsize
local highlighter = require("highlighter")  -- > highlight Syntax
local lfs = require("lfs")              -- > needed for Filebrowser
local Tabs = require("tabs")            -- > to make Tabs
local command = require("commands")     -- > Execute or Compile file

local document = require("document")
local search = require("search")
local unicode = require("unicode")
local browser = require("browser")
local closeAfterSave = false
local errorReturn = 1

Content, View, Clipboard = {}, {}, {}
Extensions = highlighter.get_extensions()
Filename, Modified = "noname", false
CursorX, CursorY = 1, 2
DocumentX, DocumentY = 1, 1
StringOffset, ScrollOffset = 1, 1
Language, TabWidth = "none", 2
Screen = 1
UndoStack, RedoStack = {}, {}
MAX_UNDO = 100
CWD = lfs.currentdir():gsub("/$", "") .. "/"
Path = CWD
Input, AC_List, AC_Word = "", {}, ""

local function terminal_size()
  TerminalY, TerminalX = resize.size()
  if TerminalY == 0 then TerminalY = 24 end
  if TerminalX == 0 then TerminalX = 80 end
  EditorWidth = math.max(1, TerminalX - 2)
  EditorHeight = math.max(2, TerminalY - 2)
end

-- Document coordinates are authoritative. Recompute the screen position on
-- every scroll, resize, edit, undo and tab switch, including the EOF column.
local function sync_cursor()
  DocumentY = math.max(1, math.min(DocumentY, #Content))
  local row = Content[DocumentY]
  DocumentX = document.snap(row, DocumentX)
  local height = EditorHeight - 1
  local last = math.max(1, #Content - height + 1)
  ScrollOffset = math.max(1, DocumentY - height + 1, math.min(ScrollOffset, DocumentY, last))
  StringOffset = 1 + ((DocumentX - 1) // EditorWidth) * EditorWidth
  if DocumentX == document.cells(row) + 1 and StringOffset == DocumentX and DocumentX > 1 then
    StringOffset = StringOffset - EditorWidth
  end
  StringOffset = document.snap(row, StringOffset)
  while DocumentX - StringOffset > EditorWidth do
    StringOffset = document.next(row, StringOffset)
  end
  if DocumentX < document.cells(row) + 1 and document.next(row, DocumentX) - StringOffset > EditorWidth then
    StringOffset = DocumentX
  end
  CursorY = DocumentY - ScrollOffset + 2
  CursorX = DocumentX - StringOffset + 1
end

local function display_name(s)
  return unicode.safe(s)
end

function center_string(fg_color, bg_color, str)
	local cells = unicode.cells(str)
	local left = math.max(0, math.floor((TerminalX - cells) / 2))
	local right = math.max(0, TerminalX - cells - left)
	
	return bg_color .. fg_color .. string.rep(" ", left) .. str ..
					string.rep(" ", right) .. ansi.reset
end

function draw_header(txt)
	txt = txt or ""
  ansi.cursor.move(1, 1)    -- row / col     y  /  x
	
  local header_str
  if Modified then
    header_str = "Morty -» " .. "[ " .. Filename .. " ]*"
  else  
    header_str = "Morty -> " .. "[ " .. Filename .. " ]"
  end
  
  if txt ~= "" then
    header_str = txt
  end
  
  header_str = unicode.clip(display_name(header_str), EditorWidth)
  
  local str = center_string(ansi.bg.blue, ansi.fg.bright_white, header_str)
	io.write(str)
  ansi.cursor.move(CursorY, CursorX)
end

function draw_footer(text)
	text = text or "[^H] - Help   [^O] - Open   [^Q] - Close   [^F] - Find   [^R] - Replace "
  ansi.cursor.move(TerminalY, 1)
  
  text = unicode.clip(display_name(text), EditorWidth)
  
  local str = center_string(ansi.bg.blue, ansi.fg.bright_white, text)
	io.write(str)
  ansi.cursor.move(CursorY, CursorX)
end

-- draw all
function draw()
	ansi.cursor.hide()
  ansi.screen.clear_screen()
	draw_header()
  show_tab_bar()
	draw_footer()
	ansi.cursor.move(2,1)
	ansi.cursor.show()
end

local function refresh_search()
  local tab = Tabs:getActive()
  local state = tab and tab.search
  if not state then return nil, false end
  if state.revision ~= tab.revision then
    state.result = search.scan(Content, state.query)
    state.revision = tab.revision
    state.notice = nil
    return state, true
  end
  return state, false
end

function show_document_position()
  ansi.cursor.move(TerminalY - 1, 1)
	ansi.cursor.clear_line()
  local position = "[" .. DocumentY .. " / " .. DocumentX .. "]"
  local state = refresh_search()
  if state and state.query ~= "" then
    local count = #state.result.matches
    local current = search.current(state.result, DocumentY, DocumentX)
    position = position .. " " .. (count > 0 and
      ("Find " .. (current and current.index or "-") .. "/" .. count) or "No matches")
  end
  if state and state.notice then position = position .. " " .. state.notice end
  if #Clipboard > 0 then position = position .. " - [" .. #Clipboard .. "]" end
  position = position .. " - [ " .. Language:upper() .. " ] - [ " .. AC_Word .. " ]"
  io.write(center_string(ansi.bg.std, ansi.fg.bright_white, unicode.clip(position, EditorWidth)))
end

function show_tab_bar()
  ansi.cursor.move(1, 1)
  local str = (" Morty 2.5 |"):sub(1, TerminalX)
  local tabList = Tabs:list()
  local tabCount = #tabList
  local availableWidth = math.max(0, TerminalX - #str)
  ansi.cursor.clear_line()
  
  io.write(ansi.bg.blue .. ansi.fg.bright_white .. str)
  
  if tabCount == 0 then
    io.write(string.rep(" ", availableWidth))
    io.write(ansi.reset)
    return
  end
  
  local tabWidth = math.floor(availableWidth / tabCount)
  local remaining = availableWidth
  
  for i = #tabList, 1, -1 do        -- backwards !
    local tab = tabList[i]
    local width = tabWidth
    
    if i == 1 then
      width = remaining
    end
    
    remaining = remaining - width
    
    local title = display_name(tab.title or "noname")
    
    if tab.modified then
      title = "[ " .. title .. " ]*"
    else
      title = "[ " .. title .. " ]"
    end
    
    local innerWidth = math.max(0, width - 2)
    
    if unicode.cells(title) > innerWidth then
      title = tab.modified and innerWidth > 0 and (unicode.clip(title, innerWidth - 1) .. "*")
              or unicode.clip(title, innerWidth)
    end
    
    -- center
    local space = innerWidth - unicode.cells(title)
    local left = math.floor(space / 2)
    local right = space - left
    
    local text = unicode.clip(" " .. string.rep(" ", left) .. title .. string.rep(" ", right) .. " ", width)
    
    
    if i == Tabs.active then
      io.write(ansi.bg.yellow .. ansi.fg.bright_white)
    else
      io.write(ansi.bg.blue .. ansi.fg.bright_white)
    end
    
    --local title = tab.filename
    
    io.write(text)
    io.write(ansi.reset)
  end
  ansi.cursor.move(CursorY, CursorX)
  --io.write(ansi.cursor.clear_cursor_eol())
end

local function switch_tab(index)
  if Tabs:switch(index) then update_view() end
end

function close_active_tab()
  if Modified then
    make_modified_dialog("Save File ?","Modified")
    return
  end
  if Tabs:count() == 1 then     -- last tab
    quit()
  else
    Tabs:close(Tabs.active)
    update_view()
  end
end

 -- Helper to clear the Editor
function clear_editor()
  ansi.cursor.hide()
  for i = 1, EditorHeight - 1 do
    ansi.cursor.move(i + 1, 1)
    ansi.cursor.clear_line()
  end
  ansi.cursor.show()
end

-- Quit Morty and reset the raw_mode
function quit()
  ansi.screen.clear_screen()	
  Running = false
end

local function language_for(filename)
  local ext = filename:match("%.([^./]+)$") or ""
  return Extensions[ext] or Extensions[ext:lower()] or "none"
end

-- Do not create a tab or touch the current buffer until the whole file is read.
local function open_file(filename)
  local lang = language_for(filename)
  local width = highlighter.get_tabwidth(lang)
  local rows, eol = document.read(filename, width)
  if not rows then return nil, eol end
  local tab = Tabs:new(filename)
  tab.eol = eol
  Content, Language, TabWidth = rows, lang, width
  build_AC_List(Content)
  Screen = 1
  Tabs:saveState(tab)
  return true
end

local function open_tab(filename)
  for i, tab in ipairs(Tabs:list()) do
    if tab.filename == filename then
      Screen = 1
      switch_tab(i)
      draw_footer()
      return
    end
  end
  local ok, err = open_file(filename)
  if not ok then return make_dialog(err, "Error") end
  draw_footer()
  update_view()
end

function load_help()
  open_tab(APP_DIR .. "docs/morty-help.txt")
end

local function saved()
  local tab = Tabs:getActive()
  tab.savedRevision = tab.revision
  Modified, tab.modified = false, false
end

function save_file(filename)
  if not filename or filename == "noname" then
    make_save_as_dialog()
    return false
  end
  if not Modified and filename == Filename then return true end
  local tab = Tabs:getActive()
  local ok, err = document.save(filename, Content, tab.eol)
  if not ok then
    closeAfterSave = false
    make_dialog(err or "Write failed", "Save failed")
    return false
  end
  saved()
  show_tab_bar()
  ansi.cursor.move(CursorY, CursorX)
  return true
end

local function show_row(i)
  local row = Content[ScrollOffset + i - 1]
  View[i] = row or {text = "", marked = false}
  ansi.cursor.move(i + 1, 1)
  ansi.cursor.clear_line()
  if not row then return end
  local start = i + 1 == CursorY and StringOffset or 1
  local slice = document.slice(row, start, EditorWidth)
  local text = highlighter.highlight(slice, Language)
  if row.marked then
    text = ansi.bg.blue .. text:gsub("\27%[0m", ansi.bg.blue) .. ansi.reset
  end
  io.write(text)
  local state = Tabs:getActive().search
  if state and state.result then
    local y = ScrollOffset + i - 1
    for _, match in ipairs(state.result.rows[y] or {}) do
      local first = math.max(start, match.x)
      local after = math.min(start + EditorWidth, match.finish)
      if first < after then
        local part = document.slice(row, first, after - first)
        if part ~= "" then
          ansi.cursor.move(i + 1, first - start + 1)
          local active = y == DocumentY and match.x == DocumentX
          io.write(active and ansi.bg.cyan or ansi.bg.yellow, ansi.fg.black, part, ansi.reset)
        end
      end
    end
  end
  if document.cells(row) > EditorWidth then
    ansi.cursor.move(i + 1, TerminalX)
    io.write(ansi.bg.blue .. ansi.fg.white .. ">" .. ansi.reset)
  end
end

-- A normal keystroke only redraws the current row. A scroll or structural
-- change invalidates every visible row.
function update_view(single_row)
  local top, y = ScrollOffset, CursorY
  sync_cursor()
  local _, changed = refresh_search()
  if changed then single_row = false end
  ansi.cursor.hide()
  if single_row and top == ScrollOffset and y == CursorY then
    show_row(CursorY - 1)
  else
    View = {}
    for i = 1, EditorHeight - 1 do show_row(i) end
  end
  show_tab_bar()
  show_document_position()
  ansi.cursor.move(CursorY, CursorX)
  ansi.cursor.show()
end

local function move_to(x, y)
  Input, AC_Word = "", ""
  local old_top, old_left = ScrollOffset, StringOffset
  DocumentX, DocumentY = x, y
  sync_cursor()
  if Tabs:getActive().search or old_top ~= ScrollOffset or old_left ~= StringOffset or StringOffset > 1 then
    update_view()
  else
    show_document_position()
    ansi.cursor.move(CursorY, CursorX)
  end
end

function move_cursor(direction)
  local x, y = DocumentX, DocumentY
  if direction == "UP" then
    y = y - 1
  elseif direction == "DOWN" then
    y = y + 1
  elseif direction == "LEFT" then
    if x == 1 and y > 1 then
      x, y = document.cells(Content[y - 1]) + 1, y - 1
    else
      x = document.prev(Content[y], x)
    end
  elseif direction == "RIGHT" then
    if x > document.cells(Content[y]) and y < #Content then
      x, y = 1, y + 1
    else
      x = document.next(Content[y], x)
    end
  end
  move_to(x, y)
end

function page_down()
  move_to(1, DocumentY + EditorHeight - 1)
end

function page_up()
  move_to(1, DocumentY - EditorHeight + 1)
end

function set_home()
  move_to(1, 1)
end

function set_end()
  move_to(document.cells(Content[#Content]) + 1, #Content)
end

function set_eol()
  move_to(document.cells(Content[DocumentY]) + 1, DocumentY)
end

function set_bol()
  move_to(1, DocumentY)
end

-- Rows are replaced, never edited in place. History can share unchanged
-- rows, with an independent revision and save point for each tab.
local function snapshot()
  return {
    rows = table.move(Content, 1, #Content, 1, {}),
    x = DocumentX, y = DocumentY, top = ScrollOffset,
    revision = Tabs:getActive().revision
  }
end

local function push_snapshot(stack)
  stack[#stack + 1] = snapshot()
  if #stack > MAX_UNDO then table.remove(stack, 1) end
end

local function before_edit()
  push_snapshot(UndoStack)
  RedoStack = {}
  local tab = Tabs:getActive()
  tab.revision = tab.nextRevision
  tab.nextRevision = tab.nextRevision + 1
  Modified, tab.modified = true, true
  Input, AC_Word = "", ""
end

-- Search prompts use the status line so the document remains visible.
local find_input, find_query, find_replacement, find_mode

local function set_search(query)
  local tab = Tabs:getActive()
  tab.search = query ~= "" and {query = query} or nil
  return refresh_search()
end

local function jump_to_match(match)
  if match then
    DocumentY, DocumentX = match.y, match.x
    Input, AC_Word = "", ""
  end
  update_view()
end

local function find_next(direction, inclusive)
  local state = refresh_search()
  if not state then return end
  state.notice = nil
  jump_to_match(search.navigate(state.result, DocumentY, DocumentX, direction, inclusive))
end

local function close_search_prompt()
  Screen = 1
  find_input, find_query, find_replacement, find_mode = nil, nil, nil, nil
  draw_footer()
  update_view()
end

local function show_search_prompt()
  local label = find_query and "Replace: " or "Find: "
  draw_footer("[ENTER] - OK   [^U] - Clear   [^C] - Back")
  ansi.cursor.move(TerminalY - 1, 1)
  ansi.cursor.clear_line()
  local width = math.max(1, EditorWidth - #label)
  io.write(label, unicode.tail(display_name(find_input), width))
  ansi.cursor.show()
end

local function start_search(mode)
  Screen = 11
  find_mode, find_query, find_input = mode, nil, ""
  show_search_prompt()
end

local function replacement_view()
  draw_footer("[ENTER] - One   [^A] - All   [F3] - Skip   [^C] - Exit")
  update_view()
end

local function finish_replacement(count)
  local state = refresh_search()
  if state then state.notice = "Replaced " .. count end
  close_search_prompt()
end

local function replace_matches(all)
  local state = refresh_search()
  if not state or #state.result.matches == 0 then return finish_replacement(0) end
  local match = search.current(state.result, DocumentY, DocumentX)
  if not match then return end
  -- Same-string replacements must not create artificial undo entries.
  if state.query == find_replacement then return finish_replacement(0) end
  local count = all and #state.result.matches or 1
  local replacements = all and state.result.rows or {[match.y] = {match}}
  before_edit()
  for y, matches in pairs(replacements) do
    local row = Content[y]
    local raw = search.replace(row.raw or row.text, matches, find_replacement)
    local newrow = document.line(raw, row.eol, row.width or TabWidth)
    newrow.marked = row.marked
    Content[y] = newrow
    if y == match.y then
      local byte = match.first + #find_replacement
      for _, earlier in ipairs(matches) do
        if earlier.first >= match.first then break end
        byte = byte + #find_replacement - (earlier.after - earlier.first)
      end
      DocumentX = document.column_at_byte(newrow, byte)
    end
  end
  build_AC_List(Content)
  refresh_search()
  if all or #state.result.matches == 0 then
    finish_replacement(count)
  else
    -- Advance past inserted text, wrapping at EOF. Never recursively
    -- replace newly inserted text during the "all" operation.
    jump_to_match(search.navigate(state.result, DocumentY, DocumentX, 1, true))
    replacement_view()
  end
end

local function handle_search_key(key, value)
  if Screen == 12 then
    if key == "CTRL_C" then close_search_prompt()
    elseif key == "ENTER" then replace_matches(false)
    elseif key == "CTRL_A" then replace_matches(true)
    elseif key == "F3" then find_next(1)
    elseif key == "SHIFT_F3" then find_next(-1) end
    return
  end
  if key == "CTRL_C" then
    close_search_prompt()
  elseif key == "CTRL_U" then
    find_input = ""
    show_search_prompt()
  elseif key == "BACKSPACE" then
    find_input = unicode.drop_last(find_input)
    show_search_prompt()
  elseif (key == "TEXT" or key == "PASTE") and value and not value:find("[%z\1-\31\127]") and utf8.len(value) then
    find_input = find_input .. value
    show_search_prompt()
  elseif key == "ENTER" then
    if find_mode == "replace" and not find_query and find_input ~= "" then
      find_query, find_input = find_input, ""
      show_search_prompt()
    elseif find_mode == "replace" and not find_query then
      close_search_prompt()
    elseif find_query then
      find_replacement = find_input
      local state = set_search(find_query)
      if not state or #state.result.matches == 0 then return close_search_prompt() end
      Screen = 12
      jump_to_match(search.navigate(state.result, DocumentY, DocumentX, 1, true))
      replacement_view()
    else
      local state = set_search(find_input)
      close_search_prompt()
      if state then find_next(1, true) end
    end
  end
end

local function history(from, to)
  if #from == 0 then return end
  push_snapshot(to)
  local state = table.remove(from)
  Content = state.rows
  DocumentX, DocumentY, ScrollOffset = state.x, state.y, state.top
  local tab = Tabs:getActive()
  tab.revision = state.revision
  Modified = tab.revision ~= tab.savedRevision
  tab.modified = Modified
  Input, AC_Word = "", ""
  build_AC_List(Content)
  update_view()
end

function Undo()
  history(UndoStack, RedoStack)
end

function Redo()
  history(RedoStack, UndoStack)
end

-- Consecutive input may form one grapheme, for example two regional
-- indicators making a flag. Keep the byte insertion point during typing
-- even when an interim grapheme merges with text on its right. Cursor
-- display snaps to a true grapheme boundary. Navigation ends the sequence.
local typing_row, typing_byte

local function insert_text(text, typing)
  local line = Content[DocumentY]
  local left, right
  if typing and typing_row == line then
    local raw = line.raw or line.text
    left, right = raw:sub(1, typing_byte - 1), raw:sub(typing_byte)
  else
    left, right = document.split(line, DocumentX)
  end
  before_edit()
  local row = document.line(left .. text .. right, line.eol, line.width or TabWidth)
  Content[DocumentY] = row
  local after = #left + #text + 1
  DocumentX = document.column_at_byte(row, after)
  if typing then
    typing_row, typing_byte = row, after
  end
  return left .. text
end

function write_down(c)
  local prefix = insert_text(c, true)
  Input = unicode.last_word(prefix)
  FindAutoComplete()
  update_view(true)
end

-- Terminals enclose a clipboard paste in ESC[200~ ... ESC[201~.
-- Paste as one edit, without running shortcuts or adding auto-indent.
local function paste_text(text)
  text = text:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\0", "")
  if text == "" then return end
  local line = Content[DocumentY]
  local left, right = document.split(line, DocumentX)
  local newline = Tabs:getActive().eol
  before_edit()
  local lines, first = {}, 1
  while true do
    local pos = text:find("\n", first, true)
    if not pos then
      lines[#lines + 1] = text:sub(first)
      break
    end
    lines[#lines + 1] = text:sub(first, pos - 1)
    first = pos + 1
  end
  lines[1] = left .. lines[1]
  local inserted_bytes = #lines[#lines]
  lines[#lines] = lines[#lines] .. right
  table.move(Content, DocumentY + 1, #Content, DocumentY + #lines, Content)
  for i, raw in ipairs(lines) do
    Content[DocumentY + i - 1] = document.line(raw, i == #lines and line.eol or newline,
                                               line.width or TabWidth)
  end
  DocumentY = DocumentY + #lines - 1
  DocumentX = document.column_at_byte(Content[DocumentY], inserted_bytes + 1)
  build_AC_List(Content)
  update_view()
end

function do_tab()
  local suffix = AC_Word:sub(#Input + 1)
  insert_text(suffix ~= "" and suffix or string.rep(" ", TabWidth))
  update_view(true)
end

function do_enter()
  local line = Content[DocumentY]
  local left, right = document.split(line, DocumentX)
  local indent = left:match("^[ \t]*")
  before_edit()
  Content[DocumentY] = document.line(left, Tabs:getActive().eol, line.width)
  table.insert(Content, DocumentY + 1, document.line(indent .. right, line.eol, line.width))
  DocumentY = DocumentY + 1
  DocumentX = document.column_at_byte(Content[DocumentY], #indent + 1)
  build_AC_List(Content)
  update_view()
end

local function erase(first, after)
  local line = Content[DocumentY]
  local left = document.split(line, first)
  local _, right = document.split(line, after)
  before_edit()
  Content[DocumentY] = document.line(left .. right, line.eol, line.width)
  DocumentX = document.column_at_byte(Content[DocumentY], #left + 1)
  update_view(true)
end

local function join_lines(y)
  local first, second = Content[y], Content[y + 1]
  if not second then return end
  before_edit()
  DocumentY = y
  local left = first.raw or first.text
  Content[y] = document.line((first.raw or first.text) .. (second.raw or second.text),
                             second.eol, first.width or second.width)
  DocumentX = document.column_at_byte(Content[y], #left + 1)
  table.remove(Content, y + 1)
  update_view()
end

function do_delete()
  local line = Content[DocumentY]
  if line.marked then
    erase(1, document.cells(line) + 1)
  elseif DocumentX <= document.cells(line) then
    erase(DocumentX, document.next(line, DocumentX))
  else
    join_lines(DocumentY)
  end
end

function do_backspace()
  if DocumentX == 1 then
    if DocumentY > 1 then join_lines(DocumentY - 1) end
    return
  end
  local line = Content[DocumentY]
  local first = document.prev(line, DocumentX)
  if DocumentX == document.cells(line) + 1 and document.cells(line) >= TabWidth and line.text:match("^ +$") then
    first = document.snap(line, DocumentX - TabWidth)
  end
  erase(first, DocumentX)
end

local function with_mark(row, marked)
  local copy = {}
  for k, v in pairs(row) do copy[k] = v end
  copy.marked = marked
  return copy
end

local function mark_current(marked)
  Input, AC_Word = "", ""
  Content[DocumentY] = with_mark(Content[DocumentY], marked)
  update_view(true)
end

local function clear_marks()
  for i, row in ipairs(Content) do
    if row.marked then Content[i] = with_mark(row, false) end
  end
end

function unset_all()
  Input, AC_Word, Clipboard = "", "", {}
  clear_marks()
  update_view()
end

function do_copy()
  Clipboard = {}
  for _, row in ipairs(Content) do
    if row.marked then Clipboard[#Clipboard + 1] = with_mark(row, false) end
  end
end

function do_cut()
  do_copy()
  if #Clipboard == 0 then return end
  before_edit()
  local kept, y = {}, DocumentY
  for i, row in ipairs(Content) do
    if not row.marked then
      kept[#kept + 1] = row
    elseif i < DocumentY then
      y = y - 1
    end
  end
  if #kept == 0 then kept[1] = document.line("", "") end
  Content, DocumentY = kept, y
  update_view()
end

function do_paste()
  if #Clipboard == 0 then return end
  before_edit()
  clear_marks()
  if #Content == 1 and Content[1].text == "" then Content = {} end
  for i, row in ipairs(Clipboard) do
    table.insert(Content, DocumentY + i - 1, row)
  end
  DocumentX = 1
  update_view()
end

function draw_dialog(ratio, title)
  ratio = ratio or 2
  title = title or ""
  
  local width = math.max(3, math.floor(EditorWidth / ratio))
  local height = math.max(3, EditorHeight - 2)
  
  local x = 2
  local y = 2
  
  ansi.cursor.move(y, x)
  -- upper
  title = unicode.clip(title, math.max(0, width - 3))
  io.write(" " .. string.rep("_", math.max(0, width - 3 - unicode.cells(title))) .. title .. "_ ")
  -- inner
  for row = 1, height - 2 do
    ansi.cursor.move(y + row, x)
    io.write("|" .. string.rep(" ", width - 2) .. "|")
  end
  -- down
  ansi.cursor.move(y + height - 1, x)
  io.write("|" .. string.rep("_", width - 2) .. "|")
  io.flush()
  
  return {
    x = x + 1,
    y = y + 1,
    width = width - 2,
    height = height - 2,
    chars = (width - 2) * (height - 2),
    line_length = width - 2
  }
  
end

-- ----------------------------------------

--
-- Autocomplete
--


-- 1. Get Content
function build_AC_List(Content)
    
    local Words = {}
    
    if Language then
      for word in pairs(highlighter.get_keywords(Language)) do
        Words[word] = true
      end
      
      for word in pairs(highlighter.get_globals(Language)) do
        Words[word] = true
      end
    end
    
    for _, Line in ipairs(Content) do

        for _, Word in ipairs(unicode.words(Line.text or "")) do
            if (utf8.len(Word) or 0) > 3 then Words[Word] = true end
        end
    end

    AC_List = {}

    for Word in pairs(Words) do
        table.insert(AC_List, Word)
    end

    table.sort(AC_List)

    return AC_List
end


-- 3. Autocomplete
function FindAutoComplete()
    AC_Word = ""

    if (utf8.len(Input) or 0) < 3 then
        return
    end

    for _, Word in ipairs(AC_List) do

        if #Word > #Input and Word:sub(1, #Input):lower() == Input:lower() then
            AC_Word = Word
            return AC_Word
        end

    end

    return AC_Word
end



-- ----------------------------------------
--
-- Open file dialog
--

function make_openfile_dialog(path)
  local entries, err = browser.list(path or CWD)
  if not entries then return make_dialog(err, "Error") end
  Path, Dir = path or CWD, entries
  update_view()
  ansi.cursor.hide()
  Screen = 2
  local dialog = draw_dialog(3, "Open File")
  Selected_item, DirOffset = 1, 1
  dialog_x, dialog_y = dialog.x, dialog.y
  limit_width, limit_height = dialog.width, dialog.height
  set_dir_mark(Selected_item, Dir)
  draw_header(Path)
  draw_footer("[^C] - Exit   [UP] / [DOWN] - Move   [ENTER] - Select   [^N] - New")
  show_directory(Dir, dialog_x, dialog_y, limit_width, limit_height, DirOffset)
end

function clear()
  draw_dialog(3, "Open File")
end

function show_directory(dir, x, y, limit_width, limit_height, offset)
  x = x or 1
  y = y or 1
  limit_width = limit_width or 80
  limit_height = limit_height or 24
  offset = offset or 1
  
  local start_index = offset
  local end_index = math.min(#dir, offset + limit_height - 1)
  
  for i = start_index, end_index do
    local item = dir[i]
    ansi.cursor.move(y, x)
  
    local label = unicode.clip(display_name(item.text), limit_width)
    local fg = item.attr == "directory" and ansi.fg.yellow or ansi.fg.bright_white
    io.write((item.marked and ansi.bg.green or "") .. fg .. label .. ansi.reset)
    y = y + 1
  end
  
end

function set_dir_mark(pos, dir)
  if #dir == 0 then return dir end
  if pos >= #dir then
    pos = #dir
  elseif pos <= 1 then
    pos = 1
  end
  
  dir[pos].marked = true
  
  return dir
end

function unset_dir_mark(dir)
  for _, item in ipairs(dir) do
    item.marked = false
  end
  
  return dir
end

function select_file(selected_item)
  local item = Dir[selected_item]
  if not item then return end
  if item.attr == "directory" then
    local next_path = item.text == ".." and Path:gsub("[^/]+/$", "") or Path .. item.text .. "/"
    make_openfile_dialog(next_path)
  else
    open_tab(Path .. item.text)
  end
end

function reset_openfile_dialog()
  Screen = 1
  update_view()
  --Path = CWD
  Dir = {}
  Selected_item = 1
  DirOffset = 1
  limit_width = TerminalX
  limit_height = TerminalY

  draw_header()
  show_tab_bar()
  draw_footer()
  ansi.cursor.show()
end

--
function do_file_delete()
  local item = Dir[Selected_item]
  if not item or item.text == ".." then return reset_delete_dialog() end
  local name = Path .. item.text
  local prefix = name .. "/"
  local closing = {}
  for i, tab in ipairs(Tabs:list()) do
    if tab.filename == name or tab.filename:sub(1, #prefix) == prefix then
      if tab.modified then return make_dialog("Save or close modified tab first", "Error") end
      closing[#closing + 1] = i
    end
  end
  local ok, err = browser.remove(name)
  if not ok then return make_dialog(err, "Error") end
  local folder = Path
  for i = #closing, 1, -1 do Tabs:close(closing[i]) end
  update_view()
  make_openfile_dialog(folder)
end

-- select_lang Dialog (F7)
--

function make_select_lang_dialog()
  ansi.cursor.hide()
  Screen = 9
  local dialog = draw_dialog(3, "Select Language")

  Selected_item = 1
  LangOffset = 1
  dialog_x = dialog.x
  dialog_y = dialog.y
  limit_width = dialog.width
  limit_height = dialog.height
  
  L = {
    { text = "None", marked = true},
    { text = "C", marked = false},
    { text = "CPP", marked = false},
    { text = "Lua", marked = false},
    { text = "Python", marked = false},
    { text = "Ruby", marked = false},
    { text = "Rust", marked = false},
    { text = "Pascal", marked = false}
  }
  
  L = set_dir_mark(Selected_item, L)
  
  draw_footer("[^C] - Exit   [UP] / [DOWN] - Move   [ENTER] - Select")
  
  show_languages(L, dialog_x, dialog_y, limit_width, limit_height, LangOffset)
              -- dir, x, y, limit_width, limit_height, offset
  
end

function show_languages(L, x, y, limit_width, limit_height, offset)
  x = x or 1
  y = y or 1
  limit_width = limit_width or 80
  limit_height = limit_height or 24
  offset = offset or 1
  
  local start_index = offset
  local end_index = math.min(#L, offset + limit_height - 1)
  
  for i = start_index, end_index do
    local item = L[i]
    ansi.cursor.move(y, x)
  
    local label = item.text:sub(1, limit_width)
    io.write((item.marked and ansi.bg.green or "") .. ansi.fg.yellow .. label .. ansi.reset)
    y = y + 1
  end
end

function dialog2_key(key)
  if key == "UP" then
    Selected_item = math.max(1, Selected_item - 1)
  elseif key == "DOWN" then
    Selected_item = math.min(#L, Selected_item + 1)
  elseif key == "PAGE_UP" then
    Selected_item = math.max(1, Selected_item - limit_height)
  elseif key == "PAGE_DOWN" then
    Selected_item = math.min(#L, Selected_item + limit_height)
  end
  
  local max_offset = math.max(1, #L - limit_height + 1)
  if Selected_item < LangOffset then 
    LangOffset = Selected_item
  elseif Selected_item >= LangOffset + limit_height then
    LangOffset = Selected_item - limit_height +1
  end
  
  LangOffset = math.max(1, math.min(LangOffset, max_offset))
  
  L = unset_lang_mark(L)
  L = set_dir_mark(Selected_item, L)
  clear_lang()
  show_languages(L, dialog_x, dialog_y, limit_width, limit_height, LangOffset)
end


function unset_lang_mark(lang)
  for _, item in ipairs(lang) do
    item.marked = false
  end
  
  return lang
end

function clear_lang()
  draw_dialog(3, "Select Language")
end

function select_lang()
  local pos = Selected_item
  local lang = L[pos].text:lower()
  Language = lang
  Input, AC_Word = "", ""
  TabWidth = highlighter.get_tabwidth(Language)
  build_AC_List(Content)
  reset_select_lang_dialog()
end 

function reset_select_lang_dialog()
  clear_editor()
  Screen = 1
  L = nil
  Selected_item = 1
  LangOffset = 1
  limit_width = TerminalX
  limit_height = TerminalY

  draw_header()
  show_tab_bar()
  draw_footer()
  update_view()
  ansi.cursor.show()
end

-- ----------------------------------------------
-- Input
-- 

local function show_input()
  ansi.cursor.move(TerminalY - 1, 1)
  ansi.cursor.clear_line()
  io.write("> " .. unicode.tail(i_put, math.max(1, TerminalX - 3)))
  ansi.cursor.show()
end

function make_input_folder_dialog()
  i_put = ""
  Screen = 4
  draw_footer("[^C] - Exit   [/..] - Folder   [...] - File   [ENTER] - Create")
  show_input()
end

function insert_c(c)
  i_put = i_put .. c
  show_input()
end

local function paste_input(text)
  if text:find("[%z\1-\31\127]") or not utf8.len(text) then return end
  insert_c(text)
end

function del_c()
  i_put = unicode.drop_last(i_put)
  show_input()
end

function make_input_folder()
  if i_put == "" then return reset_input() end
  if i_put:sub(1, 1) == "/" then
    local path = Path .. i_put:sub(2)
    local ok = os.execute("mkdir -p -- " .. document.quote(path))
    if not ok then return make_dialog("Cannot create folder", "Error") end
  else
    local f, err = io.open(Path .. i_put, "a")
    if not f then return make_dialog(err, "Error") end
    f:close()
  end
  reset_input()
end

function reset_input()
  i_put = nil
  show_document_position()
  make_openfile_dialog(Path)
end

-- Compiler String Dialog (F8)
--

-- uses function del_c(c) and function inser_c(c) from Input

function make_compiler_string_dialog()
  if not command[Language] or Filename == "noname" then return end
  i_put = command[Language] .. " "
  Screen = 8
  draw_header(Filename)
  draw_footer("[%s] - 1 = Filename / 2 = Executable   [^C] - Abort   [ENTER] - Do")
  show_input()
end

function reset_compiler_string()
  i_put = nil
  Screen = 1
  draw_footer()
  update_view()
end

function do_compiler_string()
  local template = i_put
  reset_compiler_string()
  execute_file(template)
end

-- Save As Dialog (Ctrl+S)
--

-- uses function del_c(c) and function inser_c(c) from Input

local function normalize_path(path, base)
  if not path or path == "" then return nil end
  local home = os.getenv("HOME")
  if home and (path == "~" or path:sub(1, 2) == "~/") then
    path = home .. path:sub(2)
  end
  if path:sub(1, 1) == "/" then return path end
  return (base or CWD) .. path:gsub("^%./", "")
end

function make_save_as_dialog()
  i_put = ""
  Screen = 6
  draw_dialog(2, "Save As")
  draw_header(Path)
  draw_footer("[^C] - Abort   [^S] / [ENTER] - Save")
  show_input()
end

function reset_save_as_dialog()
  i_put = nil
  closeAfterSave = false
  Screen = 1
  draw_footer()
  update_view()
end

function save_as_file(overwrite)
  local filename = normalize_path(i_put, Path)
  if not filename then return reset_save_as_dialog() end
  for _, tab in ipairs(Tabs:list()) do
    if tab.filename == filename and tab ~= Tabs:getActive() then
      closeAfterSave = false
      return make_dialog("File open in another tab", "Save failed")
    end
  end
  if not overwrite and lfs.attributes(filename, "mode") == "file" then
    Screen = 10
    local d = draw_dialog(2, "Overwrite?")
    show_dialog(filename, d.x, d.y, d.width, d.height)
    draw_footer("[^C] - Abort   [ENTER] - Replace file")
    return
  end
  local closing = closeAfterSave
  if not save_file(filename) then return end
  Filename = filename
  Language = language_for(filename)
  TabWidth = highlighter.get_tabwidth(Language)
  Input, AC_Word = "", ""
  build_AC_List(Content)
  local tab = Tabs:getActive()
  Tabs:saveState(tab)
  Path = tab.path
  reset_save_as_dialog()
  if closing then close_active_tab() end
end

-- Delete Dialog
-- 

function make_delete_dialog()
  local item = Dir[Selected_item]
  if not item or item.text == ".." then return end
  Screen = 7
  draw_footer("[^C] - Abort   [ENTER] / [DEL] - Delete")
  ansi.cursor.hide()
  local d = draw_dialog(2, "Delete?")
  show_dialog(item.text, d.x, d.y, d.width, d.height)
end

function reset_delete_dialog()
  make_openfile_dialog(Path)
end

function make_modified_dialog(str, title)
  Screen = 5
  ansi.cursor.hide()
  local d = draw_dialog(2, title)
  draw_footer("[^C] - Abort   [^Q] - Close Tab   [^S] - Save")
  show_dialog(str, d.x, d.y, d.width)
end

function reset_modified_dialog()
  Screen = 1
  draw_footer()
  update_view()
end

local function save_and_close()
  reset_modified_dialog()
  if Filename == "noname" then
    closeAfterSave = true
    make_save_as_dialog()
  elseif save_file(Filename) then
    close_active_tab()
  end
end

function make_dialog(str, title)
  errorReturn = (Screen == 2 or Screen == 4 or Screen == 7) and 2 or 1
  Screen = 3
  local d = draw_dialog(2, title)
  draw_footer("[^C] / [ENTER] - Exit")
  show_dialog(str, d.x, d.y, d.width, d.height)
end

function show_dialog(str, x, y, width, height)
  local layout = unicode.layout(str or "")
  local lines, current, cells = {}, {}, 0
  for _, c in ipairs(layout.clusters) do
    if cells + c.width > width then
      lines[#lines + 1] = table.concat(current)
      current, cells = {}, 0
    end
    if c.width <= width then
      current[#current + 1] = c.text
      cells = cells + c.width
    end
  end
  lines[#lines + 1] = table.concat(current)
  for i = 1, math.min(#lines, height or 1) do
    ansi.cursor.move(y + i - 1, x)
    io.write(lines[i])
  end
end

function reset_dialog()
  Screen = 1
  update_view()
  draw_footer()
  if errorReturn == 2 then make_openfile_dialog(Path) end
end

function do_new_tab()
  Tabs:new("noname")
  Screen = 1
  build_AC_List(Content)
  draw_footer()
  update_view()
end

function handle_key(key, value)
  if key ~= "TEXT" and key ~= "INTERRUPTED" then typing_row, typing_byte = nil, nil end
  local action
  
  if Screen == 11 or Screen == 12 then
    return handle_search_key(key, value)
  elseif Screen == 1 then                   -- Editor
    action = keymap_main[key]
  elseif Screen == 2 then               -- Filebrowser
    action = keymap_dialog[key]
  elseif Screen == 3 then               -- Errormessage
    action = keymap_error[key]
  elseif Screen == 4 then               -- Input to New File/Folder
    action = keymap_input_folder[key]
  elseif Screen == 5 then               -- Modified Dialog
    action = keymap_modified[key]
  elseif Screen == 6 then               -- Save As
    action = keymap_saveas[key]
  elseif Screen == 7 then               -- Delete_dialog
    action = keymap_delete_dialog[key]
  elseif Screen == 8 then               -- F5 in native compiled lang...
    action = keymap_compiler_string[key]
  elseif Screen == 9 then
    action = keymap_select_lang_dialog[key]
  elseif Screen == 10 then
    action = keymap_overwrite[key]
  end
  
  if action then
    action(value)
  end
end

local controls = {
  [1] = "CTRL_A", [6] = "CTRL_F", [18] = "CTRL_R",
  [3] = "CTRL_C", [8] = "CTRL_H", [9] = "TAB", [13] = "ENTER",
  [14] = "CTRL_N", [15] = "CTRL_O", [17] = "CTRL_Q", [19] = "CTRL_S",
  [21] = "CTRL_U", [22] = "CTRL_V", [24] = "CTRL_X", [25] = "CTRL_Y",
  [26] = "CTRL_Z", [127] = "BACKSPACE"
}

local escapes = {
  R = "F3", ["13~"] = "F3", ["[C"] = "F3",
  ["1;2R"] = "SHIFT_F3", ["13;2~"] = "SHIFT_F3", ["28~"] = "SHIFT_F3",
  A = "UP", B = "DOWN", C = "RIGHT", D = "LEFT", H = "HOME", F = "END",
  ["15~"] = "F5", ["18~"] = "F7", ["19~"] = "F8",
  ["1~"] = "HOME", ["4~"] = "END", ["3~"] = "DEL", ["5~"] = "PAGE_UP",
  ["6~"] = "PAGE_DOWN", ["1;5D"] = "CTRL_LEFT", ["1;5C"] = "CTRL_RIGHT",
  ["1;3D"] = "ALT_LEFT", ["1;3C"] = "ALT_RIGHT", ["1;2C"] = "SHIFT_RIGHT",
  ["1;2D"] = "SHIFT_LEFT", ["1;2A"] = "SHIFT_UP", ["1;2B"] = "SHIFT_DOWN"
}

local pending_byte
local function read_byte()
  if pending_byte then
    local b = pending_byte
    pending_byte = nil
    return b
  end
  return io.read(1)
end

local function read_paste()
  local marker, matched, chunks, chunk = "\27[201~", "", {}, {}
  local function append(bytes)
    chunk[#chunk + 1] = bytes
    if #chunk >= 4096 then
      chunks[#chunks + 1] = table.concat(chunk)
      chunk = {}
    end
  end
  while true do
    local c, _, errno = read_byte()
    if not c and errno ~= 4 then return "EOF" end
    if c then
      if c == marker:sub(#matched + 1, #matched + 1) then
        matched = matched .. c
        if matched == marker then
          chunks[#chunks + 1] = table.concat(chunk)
          return "PASTE", table.concat(chunks)
        end
      else
        if matched ~= "" then append(matched) end
        matched = ""
        if c == "\27" then matched = c else append(c) end
      end
    end
  end
end

local function read_continuation()
  while true do
    local c, _, errno = read_byte()
    if c or errno ~= 4 then return c end
  end
end

function read_key()
  local c, _, errno = read_byte()
  if not c then return errno == 4 and "INTERRUPTED" or "EOF" end
  local b = c:byte()
  if controls[b] then return controls[b] end
  if b == 27 then
    local second = read_continuation()
    if second ~= "[" and second ~= "O" then
      pending_byte = second
      return "NOT"
    end
    local seq = ""
    for _ = 1, 32 do
      local ch = read_continuation()
      if not ch then return "NOT" end
      if controls[ch:byte()] then return controls[ch:byte()] end
      seq = seq .. ch
      if ch:match("[@-~]") and seq ~= "[" then
        if seq == "200~" then return read_paste() end
        return escapes[seq] or "NOT"
      end
    end
  elseif b >= 32 and b <= 126 then
    return "TEXT", c
  elseif b >= 0xc2 and b <= 0xf4 then
    local n = b <= 0xdf and 2 or b <= 0xef and 3 or 4
    local bytes = c
    for _ = 2, n do
      local next_byte = read_continuation()
      if not next_byte then return "NOT" end
      local nb = next_byte:byte()
      if nb < 0x80 or nb > 0xbf then
        pending_byte = next_byte
        return "NOT"
      end
      bytes = bytes .. next_byte
    end
    if utf8.len(bytes) then return "TEXT", bytes end
  end
  return "NOT"
end

function dialog_key(key)
  if key == "UP" then
    Selected_item = math.max(1, Selected_item - 1)
  elseif key == "DOWN" then
    Selected_item = math.min(#Dir, Selected_item + 1)
  elseif key == "PAGE_UP" then
    Selected_item = math.max(1, Selected_item - limit_height)
  elseif key == "PAGE_DOWN" then
    Selected_item = math.min(#Dir, Selected_item + limit_height)
  end
  
  local max_offset = math.max(1, #Dir - limit_height + 1)
  if Selected_item < DirOffset then 
    DirOffset = Selected_item
  elseif Selected_item >= DirOffset + limit_height then
    DirOffset = Selected_item - limit_height +1
  end
  
  DirOffset = math.max(1, math.min(DirOffset, max_offset))
  
  Dir = unset_dir_mark(Dir)
  Dir = set_dir_mark(Selected_item, Dir)
  clear()
  show_directory(Dir, dialog_x, dialog_y, limit_width, limit_height, DirOffset)
end

local function terminal_execute(cmd, executable)
  clear_editor()
  draw_footer("in progress: " .. Filename)
  draw_header()
  ansi.cursor.move(2, 1)
  ansi.cursor.show()
  io.write("\27[?2004l")
  io.flush()
  raw_mode.raw(false)
  local ok, why, code = os.execute(cmd)
  raw_mode.raw(true)
  io.write("\27[?2004h")
  if not ok then
    draw_footer("Failed (" .. tostring(why) .. " " .. tostring(code) .. ") - [ENTER] Return")
    read_key()
  elseif executable then
    draw_footer("Compiler success   ->   [ENTER] - Execute   [^C] / [F5] - Return")
    if read_key() == "ENTER" then
      terminal_execute(document.quote(executable))
    end
  else
    draw_footer("Press [ENTER]")
    read_key()
  end
end

function execute_file(template)
  template = template or command[Language]
  if Filename == "noname" or not template then return end
  local executable = Filename:gsub("%.[^./]+$", "")
  if executable == Filename or executable:sub(-1) == "/" then executable = Filename .. ".out" end
  local _, count = template:gsub("%%%%", ""):gsub("%%s", "")
  if count ~= 1 and count ~= 2 then
    return make_dialog("Use one or two %s placeholders", "Error")
  end
  local ok, cmd = pcall(string.format, template, document.quote(Filename), document.quote(executable))
  if not ok then return make_dialog(cmd, "Error") end
  if not save_file(Filename) then return end
  terminal_execute(cmd, count == 2 and executable or nil)
  draw()
  update_view()
end

function Main()
  Running = true

  Screen = 1
  
  -- Screen 1
  keymap_main = {
    UP = function() move_cursor("UP") end,
    DOWN = function() move_cursor("DOWN") end,
    LEFT = function() move_cursor("LEFT") end,
    RIGHT = function() move_cursor("RIGHT") end,
    TEXT = write_down,
    PASTE = paste_text,
    BACKSPACE = do_backspace,
    SHIFT_LEFT = function() mark_current(false) end,
    SHIFT_RIGHT = function() mark_current(true) end,
    SHIFT_UP = function() mark_current(false) move_cursor("UP") end,
    SHIFT_DOWN = function() mark_current(true) move_cursor("DOWN") end,
    ALT_LEFT = function() set_bol() end,
    ALT_RIGHT = function() set_eol() end,
    PAGE_UP = page_up,
    PAGE_DOWN = page_down,
    CTRL_LEFT = function() switch_tab(Tabs.active + 1) end,
    CTRL_RIGHT = function() switch_tab(Tabs.active - 1) end,
    DEL = function() do_delete() end,
    HOME = function() set_home() end,
    END = function() set_end() end,
    ENTER = function() do_enter() end,
    CTRL_N = function() do_new_tab() end,
    CTRL_U = function() unset_all() end,
    CTRL_V = do_paste,
    CTRL_Z = function() Undo() end,
    CTRL_Y = function() Redo() end,
    CTRL_X = function() do_cut() end,
    CTRL_S = function() save_file(Filename) end,
    CTRL_O = function() make_openfile_dialog(Path) end,
    TAB = function() do_tab() end,
    CTRL_H = function() load_help() end,
    CTRL_C = function() do_copy() show_document_position() ansi.cursor.move(CursorY, CursorX) end,
    CTRL_Q = function() close_active_tab() end,
    CTRL_F = function() start_search("find") end,
    CTRL_R = function() start_search("replace") end,
    F3 = function() find_next(1) end,
    SHIFT_F3 = function() find_next(-1) end,
    F5 = execute_file,
    F7 = function() make_select_lang_dialog() end,
    F8 = function() make_compiler_string_dialog() end
  
  }
  -- Screen 2
  keymap_dialog = {
    CTRL_C = function() reset_openfile_dialog() end,
    CTRL_N = function() make_input_folder_dialog() end,
    ENTER = function() select_file(Selected_item, Dir) end,
    UP = function() dialog_key("UP") end,
    DOWN = function() dialog_key("DOWN") end,
    PAGE_UP = function() dialog_key("PAGE_UP") end,
    PAGE_DOWN = function() dialog_key("PAGE_DOWN") end,
    DEL = function() make_delete_dialog() end
  
  }
  
  -- Screen 9
    keymap_select_lang_dialog = {
      CTRL_C = function() reset_select_lang_dialog() end,
      ENTER = function() select_lang() end,
      UP = function() dialog2_key("UP") end,
      DOWN = function() dialog2_key("DOWN") end,
      PAGE_UP = function() dialog2_key("PAGE_UP") end,
      PAGE_DOWN = function() dialog2_key("PAGE_DOWN") end
  }
  
  -- Screen 3
  keymap_error = {
    CTRL_C = reset_dialog,
    ENTER = function() reset_dialog() end,
  }
  
  -- Screen 4
  keymap_input_folder = {
    TEXT = insert_c,
    PASTE = paste_input,
    BACKSPACE = function(c) del_c(c) end,
    CTRL_C = function() reset_input() end,
    ENTER = function() make_input_folder() end
  }
  -- Screen 5
  keymap_modified = {
    CTRL_C = function() reset_modified_dialog() end,
    CTRL_Q = function()
      Modified = false
      reset_modified_dialog()
      close_active_tab()
    end,
    CTRL_S = save_and_close
  }
  
  -- Screen 6
  keymap_saveas = {
    CTRL_C = function() reset_save_as_dialog() end,
    CTRL_S = function() save_as_file() end,
    TEXT = insert_c,
    PASTE = paste_input,
    BACKSPACE = function(c) del_c(c) end,
    ENTER = function() save_as_file() end
  }
  
  keymap_overwrite = {
    CTRL_C = reset_save_as_dialog,
    ENTER = function() save_as_file(true) end
  }

  -- Screen 7
  keymap_delete_dialog = {
    CTRL_C = function() reset_delete_dialog() end,
    ENTER = function() do_file_delete() end,
    DEL = function() do_file_delete() end
  }
  
  -- Screen 8
  keymap_compiler_string = {
    CTRL_C = function() reset_compiler_string() end,
    ENTER = function() do_compiler_string() end,
    TEXT = insert_c,
    PASTE = paste_input,
    BACKSPACE = function(c) del_c(c) end
  }

  while Running do
    -- Search prompts can redraw without losing text. Other dialogs defer
    -- resize until they close to preserve their input or selection.
    if (Screen == 1 or Screen == 11 or Screen == 12) and resize.changed() then
      terminal_size()
      draw()
      if Screen == 12 then
        replacement_view()
      else
        update_view()
        if Screen == 11 then show_search_prompt() end
      end
    end
    io.flush()
    local key, value = read_key()
    if key == "EOF" then break end
    handle_key(key, value)
  end
end

local function run()
  local filename = normalize_path(arg[1])
  if filename then
    local ok, err = open_file(filename)
    if not ok then
      io.stderr:write("Morty: ", display_name(err), "\n")
      return false
    end
  else
    Tabs:init()
    build_AC_List(Content)
  end
  resize.install()
  terminal_size()
  raw_mode.raw(true)
  io.write("\27[?2004h")
  draw()
  update_view()
  Main()
  return true
end

-- A Lua error must never leave the user's terminal in raw mode.
local ok, result = xpcall(run, debug.traceback)
pcall(raw_mode.raw, false)
if TerminalX then
  pcall(resize.uninstall)
  io.write("\27[?2004l", ansi.reset)
  ansi.cursor.show()
  ansi.cursor.home()
  io.flush()
end
if not ok then io.stderr:write(result, "\n") end
if not ok or not result then os.exit(1) end
