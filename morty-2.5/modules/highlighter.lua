local M = {}

local color = {
    reset  = "\27[0m",
    white  = "\27[37m",
    yellow = "\27[33m",
    cyan   = "\27[36m",
    green  = "\27[32m",
    gray   = "\27[90m",
    bright_black   = "\27[90m",
    bright_red     = "\27[91m",
    bright_green   = "\27[92m",
    bright_yellow  = "\27[93m",
    bright_blue    = "\27[94m",
    bright_magenta = "\27[95m",
    bright_cyan    = "\27[96m",
    bright_white   = "\27[97m"
  }

-- Scan grapheme clusters, never individual UTF-8 bytes. The language
-- dictionaries below remain unchanged.
local unicode = require("unicode")
local function highlight_line(str, keywords, globals, comment, pascal)
  local chars = unicode.clusters(str)
  local output, i = {}, 1
  local function at(index)
    return chars[index] and chars[index].raw or ""
  end
  local function emit(first, after, shade)
    local a = chars[first].byte
    local b = chars[after] and chars[after].byte or #str + 1
    output[#output + 1] = shade .. str:sub(a, b - 1) .. color.reset
  end
  local function word(index)
    local c = chars[index]
    return c and not c.invalid and unicode.word(c.raw)
  end
  while i <= #chars do
    local ch, first = at(i), i
    if ch == comment or ch .. at(i + 1) == comment then
      emit(i, #chars + 1, color.gray)
      break
    elseif pascal and ch == "{" then
      i = i + 1
      while i <= #chars and at(i) ~= "}" do i = i + 1 end
      if i <= #chars then i = i + 1 end
      emit(first, i, color.gray)
    elseif ch == '"' or ch == "'" then
      i = i + 1
      while i <= #chars do
        if at(i) == "\\" then
          i = math.min(i + 2, #chars + 1)
        elseif at(i) == ch then
          i = i + 1
          break
        else
          i = i + 1
        end
      end
      emit(first, i, color.green)
    elseif word(i) then
      i = i + 1
      while word(i) do i = i + 1 end
      local ending = chars[i] and chars[i].byte or #str + 1
      local token = str:sub(chars[first].byte, ending - 1)
      emit(first, i, keywords[token] and color.yellow or globals[token] and color.cyan or color.white)
    else
      i = i + 1
      emit(first, i, color.bright_white)
    end
  end
  return table.concat(output)
end

local extensions = {
  lua = "lua",
  py = "python",
  rb = "ruby",
  c = "c",
  h = "c",
  pas = "pascal",
  pp = "pascal",
  p = "pascal",
  rs = "rust",
  cc = "cpp",
  cxx = "cpp",
  cpp = "cpp",
  hpp = "cpp",
  hh = "cpp"
}

--
-- None
--

M.none = {}

do
  local none = M.none
  
  local keywords = {}

  local globals = {}
    
  none.tabwidth = 2
  
  function none.highlight(str)
    return str
  end
  
  none.keywords = keywords
  none.globals = globals
end

--
-- Lua
--

M.lua = {}

do
  local lua = M.lua
  
  local keywords = {}
  for _, word in ipairs({
    "and", "break", "do", "else",
    "elseif", "end", "false", "for", "function",
    "in", "if", "local", "nil", "not",
    "or", "repeat", "return", "then",
    "true", "until", "while"
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "assert", "collectgarbage","coroutine", "dofile", "error", "file",
    "getmetatable", "ipairs", "io", "load", "loadfile", "math",
    "next", "os", "package", "pairs", "pcall", "print", "rawequal",
    "rawget", "rawlen", "rawset", "require",
    "select", "setmetatable", "string", "tonumber", "tostring",
    "table", "utf8", "type", "xpcall"
  }) do
    globals[word] = true
  end
  
  lua.tabwidth = 2
  
  function lua.highlight(str)
    return highlight_line(str, keywords, globals, "--")
  end

  lua.keywords = keywords
  lua.globals = globals
end


--
-- Ruby
--

M.ruby = {}

do
  local ruby = M.ruby
  
  local keywords = {}
  for _, word in ipairs({
    "alias", "and", "begin", "break", "case", "class",
    "def", "defined?", "do", "else", "elsif", "end",
    "ensure", "false", "for", "if", "in", "module",
    "next", "nil", "not", "or", "redo", "rescue",
    "retry", "return", "self", "super", "then",
    "true", "undef", "unless", "until", "when",
    "while", "yield", "__FILE__", "__LINE__", "__ENCODING__"
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
      "puts", "print", "printf", "gets", "readline", "readlines",
      "p", "pp", "warn", "require", "load", "autoload", "exit",
      "abort", "at_exit", "raise", "fail", "sleep", "system",
      "exec", "open", "File", "Dir", "IO", "Array", "Hash",
      "String", "Integer", "Float", "Numeric", "Symbol", "Regexp",
      "Range", "Proc", "Method", "Class", "Module", "Exception",
      "StandardError", "Time", "Date", "Random", "ARGV", "ARGF",
      "ENV", "STDIN", "STDOUT", "STDERR", "RUBY_VERSION",
      "RUBY_PLATFORM", "caller", "binding", "lambda", "proc",
      "loop", "rand", "srand", "format", "sprintf", "chomp", "chop",
      "scan", "sub", "gsub", "eval", "instance_eval", "class_eval",
      "define_method", "method_missing", "require_relative"
  }) do
    globals[word] = true
  end
  
  ruby.tabwidth = 2
  
  function ruby.highlight(str)
    return highlight_line(str, keywords, globals, "#")
  end

  ruby.keywords = keywords
  ruby.globals = globals
end

  
--
-- Python
--

M.python = {}
  
do
  local python = M.python
    
  local keywords = {}
  for _, word in ipairs({
    "and", "as", "assert", "async", "await", "break",
    "class", "continue", "def", "del", "elif", "else",
    "except", "False", "finally", "for", "from", "global",
    "if", "import", "in", "is", "lambda", "None", "nonlocal",
    "not", "or", "pass", "raise", "return", "True", "try",
    "while", "with", "yield"
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "__import__", "abs", "all", "any", "ascii", "bin",
    "bool", "breakpoint", "bytearray", "bytes", "callable", "chr",
    "classmethod", "compile", "complex", "delattr", "dict", "dir",
    "divmod", "enumerate", "eval", "exec", "filter", "float", "format",
    "frozenset", "getattr", "globals", "hasattr", "hash", "help", "hex",
    "id", "input", "int", "isinstance", "issubclass", "iter", "len",
    "list", "locals", "map", "max", "memoryview", "min", "next",
    "object", "oct", "open", "ord", "pow", "print", "property", "range",
    "repr", "reversed", "round", "set", "setattr", "slice", "sorted",
    "staticmethod", "str", "sum", "super", "tuple", "type", "vars",
    "zip", "__build_class__", "__debug__", "__doc__", "__name__",
    "__package__", "__loader__", "__spec__", "__annotations__"
  }) do
    globals[word] = true
  end
  
  python.tabwidth = 4
  
  function python.highlight(str)
    return highlight_line(str, keywords, globals, "#")
  end

  python.keywords = keywords
  python.globals = globals
end


--
-- C
--

M.c = {}

do
  local c = M.c
  
  local keywords = {}
  for _, word in ipairs({
    "auto", "break", "case", "char", "const", "continue",
    "default", "do", "double", "else", "enum", "extern",
    "float", "for", "goto", "if", "int", "long", "register",
    "return", "short", "signed", "sizeof", "static", "struct",
    "switch", "typedef", "union", "unsigned", "void",
    "volatile", "while", "inline", "restrict", "alignas",
    "alignof", "bool", "constexpr", "false", "nullptr",
    "static_assert", "thread_local", "true", "typeof",
    "typeof_unqaul"
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "define", "undef", "include", "printf", "fprintf",
    "sprintf", "snprintf", "scanf", "fscanf", "sscanf",
    "getchar", "putchar", "puts", "fputs", "fgets",
    "fopen", "fclose", "freopen", "fflush", "fread",
    "fwrite", "fseek", "ftell", "rewind", "feof",
    "ferror", "clearerr", "perror", "remove", "rename",
    "tmpfile", "tmpnam", "malloc", "calloc", "realloc",
    "free", "atoi", "atol", "atoll", "strtol", "strtoul",
    "strtod", "strtof", "abs", "labs", "llabs", 
    "rand", "srand", "exit", "abort", "atexit", "system", 
    "getenv", "qsort", "bsearch", "div", "ldiv", "lldiv",
  }) do
    globals[word] = true
  end
  
  c.tabwidth = 4
  
  function c.highlight(str)
    return highlight_line(str, keywords, globals, "//")
  end

  c.keywords = keywords
  c.globals = globals
end


--
-- Pascal
--

M.pascal = {}

do
  local pascal = M.pascal
  
  local keywords = {}
  for _, word in ipairs({
    "program", "begin", "end", "var", "const", "type",
    "integer", "real", "string", "char", "boolean",
    "if", "then", "else", "case", "for", "to", "downto",
    "while", "do", "repeat", "until", "procedure",
    "function", "array", "record", "and", "or", "not",
    "div", "mod", "uses", "class", "object", "private",
    "protected", "public", "property", "destructor",
    "inherited", "virtual", "override", "overload",
    "abstract", "interface", "implementation",
    "initialization", "finalization", "unit", "try",
    "except", "finally", "raise", "is", "as", "self",
    "nil", "sealed", "strict"
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "write", "writeln", "read", "readln", "Abs", "Sqr",
    "Sqrt", "Power", "Sin", "Cos", "Tan", "Arctan",
    "Exp", "Ln", "Pi", "Round", "Inc", "Dec", "Length",
    "Copy", "Delete", "Insert", "Concat", "LowerCase",
    "UpperCase", "Str", "IntToStr", "StrToInt", "Chr",
    "Random", "Randomize", "Date", "Time", "DecodeDate",
    "EncodeDate", "DayOfWeek", "High", "Low", "SizeOf",
    "TypeOf", "New", "Dispose", "Exit", "Assigned",
    "Continue", "break", "Val"
  }) do
    globals[word] = true
  end
  
  pascal.tabwidth = 2
  
  function pascal.highlight(str)
    return highlight_line(str, keywords, globals, "//", true)
  end

  pascal.keywords = keywords
  pascal.globals = globals
end

--
-- Rust
--

M.rust = {}

do
  local rust = M.rust
  
  local keywords = {}
  for _, word in ipairs({
    "as", "async", "await", "break", "const", "continue",
    "crate", "dyn", "else", "enum", "extern", "false",
    "fn", "for", "if", "impl", "in", "let", "loop",
    "match", "mod", "move", "mut", "pub", "ref", "return",
    "self", "Self", "static", "struct", "super", "trait",
    "true", "type", "unsafe", "use", "where", "while",
    
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "Option", "Result", "Some", "None", "Ok", "Err",
    "String", "Vec", "Box", "Clone", "Copy",
    "Default", "Drop", "Iterator", "IntoIterator",
    "ToString", "From", "Into", "AsRef", "AsMut",
    "println!", "print!", "format!", "vec!",
    "panic!", "assert!", "assert_eq!", "assert_ne!",
    "dbg!", "todo!", "unimplemented!", "matches!"
  }) do
    globals[word] = true
  end
  
  rust.tabwidth = 2
  
  function rust.highlight(str)
    return highlight_line(str, keywords, globals, "//")
  end

  rust.keywords = keywords
  rust.globals = globals
end

--
-- CPP
--

M.cpp = {}

do
  local cpp = M.cpp
  
  local keywords = {}
  for _, word in ipairs({
    "alignas", "alignof", "and", "and_eq", "asm", "auto", "bitand",
    "bitor", "bool", "break", "case", "catch", "char", "char8_t",
    "char16_t", "char32_t", "class", "compl", "concept", "const",
    "consteval", "constexpr", "constinit", "co_await", "co_return",
    "co_yield", "decltype", "default", "delete", "do", "double",
    "dynamic_cast", "else", "enum", "explicit", "export", "extern",
    "false", "float", "for", "friend", "goto", "if", "int", "inline",
    "long", "mutable", "namespace", "new", "noexcept", "not",
    "not_eq", "nullptr", "operator", "or", "or_eq", "private",
    "protected", "public", "register", "reinterpret_cast", "requires",
    "return", "short", "signed", "sizeof", "static", "static_assert",
    "static_cast", "struct", "switch", "template", "this", "thread_local",
    "throw", "true", "try", "typedef", "typeid", "typename", "union",
    "unsigned", "using", "virtual", "void", "volatile", "wchar_t",
    "while", "xor", "xor_eq"
    
  }) do
    keywords[word] = true
  end
  
  local globals = {}
    for _, word in ipairs({
    "main", "exit", "abort", "atexit", "system", "getenv", "rand",
    "srand", "malloc", "calloc", "realloc", "free", "std::cout",
    "std::cin", "std::cerr", "std::clog", "std::abs", "std::max",
    "std::min", "std::swap", "std::sort", "std::sqrt", "std::pow",
    "std::ceil", "std::floor", "std::round", "include"
  }) do
    globals[word] = true
  end
  
  cpp.tabwidth = 4
  
  function cpp.highlight(str)
    return highlight_line(str, keywords, globals, "//")
  end

  cpp.keywords = keywords
  cpp.globals = globals
end



-- ----------------------------------
-- ----------------------------------

function M.highlight(str, language)
  language = language or "lua"
  local lang = M[language] or M.none
  
  return lang.highlight(str)
end

function M.get_tabwidth(language)
  local lang = M[language or "lua"]
  
  return lang and lang.tabwidth or 2
end

function M.get_keywords(language)
  local lang = M[language or "lua"]
  
  if not lang then return {} end
  
  return lang.keywords or {}
end

function M.get_globals(language)
  local lang = M[language or "lua"]
  
  if not lang then return {} end
  
  return lang.globals or {}
end

function M.get_extensions()
  return extensions
end

function M.reset()
  return color.reset
end



return M

