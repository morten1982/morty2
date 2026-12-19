local lfs = require("lfs")

local Tabs = {}
Tabs.items = {}
Tabs.active = 0
Tabs.nextID = 1

local function extract_filename(path)
  return path:match("([^/]+)$") or path
end

local function extract_path(filename)
  return filename:match("^(.*/)") or lfs.currentdir() .. "/"
end

local function createTab(filename)
  filename = filename or "noname"
  return {
    id = Tabs.nextID,
    filename = filename,
    title = extract_filename(filename),
    path = extract_path(filename),
    
    content = {{text = "", marked = false}},
    eol = "\n",
    revision = 0,
    savedRevision = 0,
    nextRevision = 1,
    stringoffset = 1,
    scrolloffset = 1,
    tabwidth = 2,
    view = {},
    documentX = 1,
    documentY = 1,
    
    cursorX = 1,
    cursorY = 2,
    
    undostack = {},
    redostack = {},
    
    input = "",
    ac_list = {},
    ac_word = "",
    
    modified = false
  }
end


function Tabs:saveState(tab)
  tab = tab or self:getActive()
  if not tab then return end
  
  tab.content = Content or {{text = "", marked=false}}
  tab.view = View or {{text="", marked=false}}
  tab.filename = Filename or "noname"
  tab.title = extract_filename(tab.filename)
  tab.documentX = DocumentX or 1
  tab.documentY = DocumentY or 1
  tab.cursorX = CursorX or 1
  tab.cursorY = CursorY or 2
  tab.undostack = UndoStack or {}
  tab.redostack = RedoStack or {}
  tab.stringoffset = StringOffset or 1
  tab.scrolloffset = ScrollOffset or 1
  tab.language = Language or "none"
  tab.tabwidth = TabWidth
  tab.input = Input
  tab.ac_list = AC_List
  tab.ac_word = AC_Word
  tab.modified = Modified or false
  tab.path = extract_path(tab.filename)
end

function Tabs:loadState(tab)
  tab = tab or self:getActive()
  if not tab then return end
  Content = tab.content or {{text = "", marked=false}}
  View = tab.view or {{text = "", marked=false}}
  Filename = tab.filename
  DocumentX = tab.documentX or 1
  DocumentY = tab.documentY or 1
  CursorX = tab.cursorX or 1
  CursorY = tab.cursorY or 2
  UndoStack = tab.undostack or {}
  RedoStack = tab.redostack or {}
  StringOffset = tab.stringoffset
  ScrollOffset = tab.scrolloffset
  Language = tab.language or "none"
  TabWidth = tab.tabwidth
  Input = tab.input
  AC_List = tab.ac_list
  AC_Word = tab.ac_word
  Modified = tab.modified or false
  Path = tab.path
end

function Tabs:getActive()
  if self.active == 0 then return nil end
  
  return self.items[self.active]
end

function Tabs:get(index)
  return self.items[index]
end

function Tabs:new(filename)
  
  -- save current tab first
  if self:getActive() then
    self:saveState(self:getActive())
  end
  
  local tab = createTab(filename)
  
  tab.id = self.nextID
  self.nextID = self.nextID + 1
  
  table.insert(self.items, tab)
  self.active = #self.items
  
  self:loadState(tab)
  
  return tab
  
end

function Tabs:switch(index)
  if not self.items[index] then return false end
  
  -- save current active tab
  if self:getActive() then
    self:saveState(self:getActive())
  end
  
  self.active = index
  
  -- restore new active tab
  self:loadState(self:getActive())
  
  return true
end

function Tabs:close(index)
  if not self.items[index] then return false end
  
  -- Closing a background tab must not reload stale active editor state.
  if index ~= self.active then
    table.remove(self.items, index)
    if index < self.active then self.active = self.active - 1 end
    return true
  end
  
  table.remove(self.items, index)
  
  -- no tabs left
  if #self.items == 0 then
    self.active = 0
    self:new("noname")
    return true
  end
  
  self.active = math.min(index, #self.items)
  
  -- restore active tab
  self:loadState(self:getActive())
  
  return true
end

function Tabs:count()
  return #self.items
end

function Tabs:list()
  return self.items
end

function Tabs:init(filename)
  if self:getActive() then
    return self:getActive()
  end
  
  return self:new(filename or "noname")
end

return Tabs
