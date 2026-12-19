-- Literal, case-sensitive, single-line search. Match original bytes, not
-- visual placeholders or expanded tabs. Unicode layouts supply grapheme boundaries.
local M = {}

local function boundaries(row)
  if not row.raw then return nil end
  local map = {[1] = 1}
  if row.layout then
    for _, c in ipairs(row.layout.clusters) do
      map[c.byte], map[c.after] = c.column, c.column + c.width
    end
  else
    local offset, column = 1, 1
    for c in row.raw:gmatch(utf8.len(row.raw) and utf8.charpattern or ".") do
      offset = offset + #c
      column = column + (c == "\t" and (row.width or 2) or 1)
      map[offset] = column
    end
  end
  return map
end

function M.scan(rows, query)
  local result = {matches = {}, rows = {}}
  if query == "" then return result end
  for y, row in ipairs(rows) do
    local raw = row.raw or row.text
    local first, last = raw:find(query, 1, true)
    if first then
      local map = boundaries(row)
      while first do
        local after = last + 1
        local x, finish
        if map then x, finish = map[first], map[after]
        else x, finish = first, after end
        local next_byte = first + 1
        if x and finish then
          local match = {y = y, first = first, after = after, x = x,
                         finish = finish, index = #result.matches + 1}
          result.matches[match.index] = match
          result.rows[y] = result.rows[y] or {}
          table.insert(result.rows[y], match)
          -- Non-overlapping matches, including for replacement.
          next_byte = after
        end
        first, last = raw:find(query, next_byte, true)
      end
    end
  end
  return result
end

-- Lower bound by document position.
local function lower_bound(results, y, x)
  local lo, hi = 1, #results + 1
  while lo < hi do
    local mid = (lo + hi) // 2
    local m = results[mid]
    if m.y < y or m.y == y and m.x < x then lo = mid + 1
    else hi = mid end
  end
  return lo
end

function M.current(result, y, x)
  local m = result.matches[lower_bound(result.matches, y, x)]
  if m and m.y == y and m.x == x then return m end
end

function M.navigate(result, y, x, direction, inclusive)
  local matches = result.matches
  if #matches == 0 then return nil end
  local i = lower_bound(matches, y, x)
  if direction < 0 then
    i = i - 1
  elseif not inclusive and matches[i] and matches[i].y == y and matches[i].x == x then
    i = i + 1
  end
  return matches[(i - 1) % #matches + 1]
end

-- Replace only the provided original, ordered matches. Never search the
-- replacement text itself or expand tabs or alter line endings.
function M.replace(raw, matches, replacement)
  local parts, pos = {}, 1
  for _, match in ipairs(matches) do
    parts[#parts + 1] = raw:sub(pos, match.first - 1)
    parts[#parts + 1] = replacement
    pos = match.after
  end
  parts[#parts + 1] = raw:sub(pos)
  return table.concat(parts)
end

return M
