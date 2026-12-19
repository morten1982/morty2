-- UTF-8 byte strings, grapheme clusters, and terminal cells are separate.
-- GNU libunistring supplies grapheme boundaries and Unicode properties.
local native = require("unicode_native")
local M = {}
local replacement = utf8.char(0xfffd)

-- Preserve invalid bytes as individual editable units. Feed only validated
-- UTF-8 spans to the Unicode segmentation library.
function M.clusters(s)
  local out = {}
  local function valid_span(first, after)
    if first >= after then return end
    local part = s:sub(first, after - 1)
    local boundaries = native.breaks(part)
    for i = 1, #boundaries - 1 do
      local a, b = boundaries[i], boundaries[i + 1]
      out[#out + 1] = {raw = part:sub(a, b - 1), byte = first + a - 1,
                      after = first + b - 1}
    end
  end
  if utf8.len(s) then
    valid_span(1, #s + 1)
    return out
  end
  local span, i = 1, 1
  while i <= #s do
    local b = s:byte(i)
    local n = b < 0x80 and 1 or b >= 0xc2 and b <= 0xdf and 2
              or b >= 0xe0 and b <= 0xef and 3
              or b >= 0xf0 and b <= 0xf4 and 4 or 0
    if n > 0 and i + n - 1 <= #s and utf8.len(s, i, i + n - 1) then
      i = i + n
    else
      valid_span(span, i)
      out[#out + 1] = {raw = s:sub(i, i), byte = i, after = i + 1, invalid = true}
      i = i + 1
      span = i
    end
  end
  valid_span(span, i)
  return out
end

-- Use conventional non-CJK terminal widths. Emoji presentation, joined
-- pictographs, flags and keycaps are drawn as two cells. Tabs are expanded
-- by the caller. Control and bidi-control characters are never emitted.
local function glyph(cluster)
  if cluster.invalid then return replacement, 1 end
  local cells, emoji, presentation, pictographs, vs16, joiner, keycap = 0, false, false, 0, false, false, false
  for _, cp in utf8.codes(cluster.raw) do
    local flags, w = native.props(cp), native.width(cp)
    if cp < 32 or cp >= 127 and cp <= 159 or flags & 16 ~= 0 or w < 0 then
      return replacement, 1
    end
    cells = cells + w
    emoji = emoji or flags & 2 ~= 0
    presentation = presentation or flags & 4 ~= 0
    if flags & 8 ~= 0 then pictographs = pictographs + 1 end
    vs16 = vs16 or cp == 0xfe0f
    joiner = joiner or cp == 0x200d
    keycap = keycap or cp == 0x20e3
  end
  if presentation or emoji and (vs16 or keycap) or joiner and pictographs > 1 then
    cells = 2
  end
  -- With no base character, use a visible placeholder so an isolated
  -- combining/format character cannot merge into the frame or previous row.
  if cells == 0 then return replacement, 1 end
  return cluster.raw, cells
end

function M.layout(s, tabwidth)
  local clusters, parts, cells = M.clusters(s), {}, 0
  for _, c in ipairs(clusters) do
    c.column = cells + 1
    if c.raw == "\t" then
      c.width = tabwidth or 2
      c.text = string.rep(" ", c.width)
      c.tab = true
    else
      c.text, c.width = glyph(c)
    end
    parts[#parts + 1] = c.text
    cells = cells + c.width
  end
  return {clusters = clusters, text = table.concat(parts), cells = cells}
end

function M.cells(s)
  if not s:find("[^ -~]") then return #s end
  return M.layout(s).cells
end

-- Clip without ever splitting a UTF-8 sequence or a wide grapheme.
function M.slice(layout, column, width)
  local pieces = {}
  local ending = column + math.max(0, width)
  for _, c in ipairs(layout.clusters) do
    local after = c.column + c.width
    if c.column >= ending then break end
    if c.column >= column and after <= ending then
      pieces[#pieces + 1] = c.text
    elseif c.tab and after > column and c.column < ending then
      pieces[#pieces + 1] = string.rep(" ", math.min(after, ending) - math.max(column, c.column))
    end
  end
  return table.concat(pieces)
end

function M.clip(s, width)
  if width <= 0 then return "" end
  if not s:find("[^ -~]") then return s:sub(1, width) end
  return M.slice(M.layout(s), 1, width)
end

function M.tail(s, width)
  local layout = M.layout(s)
  return M.slice(layout, math.max(1, layout.cells - width + 1), width)
end

function M.safe(s)
  if not s:find("[^ -~]") then return s end
  return M.layout(s).text
end

function M.word(cluster)
  local cp = utf8.codepoint(cluster)
  return native.props(cp) & 1 ~= 0
end

function M.last_word(s)
  if not s:find("[^ -~]") then return s:reverse():match("^[%w_]*"):reverse() end
  local clusters = M.clusters(s)
  local first = #s + 1
  for i = #clusters, 1, -1 do
    local c = clusters[i]
    if c.invalid or not M.word(c.raw) then break end
    first = c.byte
  end
  return s:sub(first)
end

function M.words(s)
  local words, first = {}, nil
  if not s:find("[^ -~]") then
    for word in s:gmatch("[%w_]+") do words[#words + 1] = word end
    return words
  end
  for _, c in ipairs(M.clusters(s)) do
    if not c.invalid and M.word(c.raw) then
      first = first or c.byte
    elseif first then
      words[#words + 1] = s:sub(first, c.byte - 1)
      first = nil
    end
  end
  if first then words[#words + 1] = s:sub(first) end
  return words
end

function M.drop_last(s)
  local list = M.clusters(s)
  return #list > 0 and s:sub(1, list[#list].byte - 1) or ""
end

return M
