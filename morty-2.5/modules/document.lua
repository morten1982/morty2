-- Store original bytes and immutable row layouts. Document columns are
-- terminal cells; edits occur only at grapheme or tab-cell boundaries.
local lfs = require("lfs")
local unicode = require("unicode")
local M = {}

function M.line(raw, eol, width)
  local line = {text = raw, marked = false, eol = eol, width = width or 2}
  if raw:find("[^ -~]") then
    line.raw = raw
    line.layout = unicode.layout(raw, line.width)
    line.text = line.layout.text
  end
  return line
end

function M.cells(line)
  return line.layout and line.layout.cells or #line.text
end

-- Snap a desired cell (for example during vertical navigation) to the
-- preceding character boundary. A tab still permits each visual space.
function M.snap(line, column)
  column = math.max(1, math.min(column, M.cells(line) + 1))
  if line.layout then
    for _, c in ipairs(line.layout.clusters) do
      if c.column >= column then break end
      if not c.tab and c.column + c.width > column then return c.column end
    end
  end
  return column
end

function M.next(line, column)
  local x = math.min(M.cells(line) + 1, column + 1)
  if line.layout then
    for _, c in ipairs(line.layout.clusters) do
      if c.column > column then break end
      if not c.tab and c.column + c.width > column then return c.column + c.width end
    end
  end
  return x
end

function M.prev(line, column)
  return M.snap(line, column - 1)
end

function M.slice(line, column, width)
  if line.layout then return unicode.slice(line.layout, column, width) end
  return line.text:sub(column, column + width - 1)
end

function M.split(line, column)
  if not line.layout then
    return line.text:sub(1, column - 1), line.text:sub(column)
  end
  for _, c in ipairs(line.layout.clusters) do
    if column <= c.column then
      return line.raw:sub(1, c.byte - 1), line.raw:sub(c.byte)
    elseif column < c.column + c.width then
      if c.tab then
        return line.raw:sub(1, c.byte - 1) .. string.rep(" ", column - c.column),
               string.rep(" ", c.column + c.width - column) .. line.raw:sub(c.after)
      end
      return line.raw:sub(1, c.byte - 1), line.raw:sub(c.byte)
    end
  end
  return line.raw, ""
end

-- After an insertion, an accent or joiner can merge two graphemes. Move
-- to the next true boundary at or after the insertion point.
function M.column_at_byte(line, byte)
  if not line.layout then return math.min(byte, #line.text + 1) end
  for _, c in ipairs(line.layout.clusters) do
    if byte <= c.byte then return c.column end
    if byte < c.after then return c.column + c.width end
  end
  return line.layout.cells + 1
end

function M.read(filename, width)
  if lfs.attributes(filename, "mode") ~= "file" then
    return nil, "Cannot open file: " .. filename
  end
  local file, err = io.open(filename, "rb")
  if not file then return nil, err end
  local rows, default_eol = {}, nil
  local sampled, controls = 0, 0
  while true do
    local s, read_err = file:read("L")
    if not s then
      file:close()
      if read_err then return nil, read_err end
      break
    end
    if s:find("\0", 1, true) then
      file:close()
      return nil, "Binary file - cannot open"
    end
    if sampled < 4096 then
      local sample = s:sub(1, 4096 - sampled)
      local _, count = sample:gsub("[%z\1-\8\11\12\14-\31\127]", "")
      sampled, controls = sampled + #sample, controls + count
    end
    local eol = s:match("\r?\n$") or ""
    if eol ~= "" then default_eol = default_eol or eol end
    rows[#rows + 1] = M.line(s:sub(1, #s - #eol), eol, width)
  end
  if controls > 0.05 * sampled then return nil, "Binary file - cannot open" end
  if #rows == 0 then rows[1] = M.line("", "") end
  return rows, default_eol or "\n"
end

function M.quote(str)
  return "'" .. str:gsub("'", "'\\''") .. "'"
end

local function capture(command)
  local pipe, err = io.popen(command, "r")
  if not pipe then return nil, err end
  local output = pipe:read("a")
  local ok = pipe:close()
  if not ok or not output then return nil, "Cannot prepare file for saving" end
  -- Remove just the one terminator printed by the tool, even for odd filenames.
  return output:sub(1, -2)
end

local function write_rows(file, rows, default_eol)
  for i, row in ipairs(rows) do
    local eol = row.eol or default_eol
    if i < #rows and eol == "" then eol = default_eol end
    local ok, err = file:write(row.raw or row.text, eol)
    if not ok then
      file:close()
      return nil, err
    end
  end
  return file:close() -- buffered writes can fail here, too
end

-- Replace only after a complete write. Keep symlinks and the target's mode.
function M.save(filename, rows, default_eol)
  local target = filename
  if lfs.symlinkattributes(filename, "mode") == "link" then
    local err
    target, err = capture("realpath -ez -- " .. M.quote(filename))
    if not target then return nil, err end
  end
  local attr = lfs.attributes(target)
  if attr then
    if attr.mode ~= "file" then return nil, "Not a regular file" end
    if attr.nlink > 1 then return nil, "Cannot replace a multiply linked file" end
    local check, open_err = io.open(target, "r+b")
    if not check then return nil, open_err end
    check:close()
  end

  local dir = target:match("^(.*/)") or "./"
  local tmp, tmp_err = capture("mktemp -- " .. M.quote(dir .. ".morty-XXXXXXXXXX"))
  if not tmp then return nil, tmp_err end
  local file, write_err = io.open(tmp, "wb")
  local ok
  if file then ok, write_err = write_rows(file, rows, default_eol) end
  if ok and attr then
    ok = os.execute("cp --attributes-only --preserve=mode,ownership,xattr -- "
                    .. M.quote(target) .. " " .. M.quote(tmp))
    if not ok then write_err = "Cannot preserve file permissions" end
  end
  if ok then ok, write_err = os.rename(tmp, target) end
  if not ok then os.remove(tmp) end
  return ok, write_err
end

return M
