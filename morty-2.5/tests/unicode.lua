package.path = "modules/?.lua;" .. package.path
package.cpath = "libs/?.so;" .. package.cpath
local u = require("unicode")
local doc = require("document")
local highlighter = require("highlighter")
local count = 0

local function check(actual, expected)
  count = count + 1
  assert(actual == expected, ("check %d: expected %q, got %q"):format(count, tostring(expected), tostring(actual)))
end

for _, item in ipairs({
  {"Grüße", 5, 5},
  {"é", 1, 1},
  {"世界", 2, 4},
  {"👨‍👩‍👧‍👦", 1, 2},
  {"👩🏽‍💻", 1, 2},
  {"🇩🇪🇮🇪", 2, 4},
  {"1️⃣", 1, 2},
  {"☺️", 1, 2},
  {"a\255b", 3, 3},
}) do
  local layout = u.layout(item[1])
  check(#layout.clusters, item[2])
  check(layout.cells, item[3])
  local raw = {}
  for _, c in ipairs(layout.clusters) do raw[#raw + 1] = c.raw end
  check(table.concat(raw), item[1])
end

check(u.clip("x世界", 2), "x")
check(u.clip("x世界", 3), "x世")
check(u.drop_last("x👩🏽‍💻"), "x")
check(u.last_word("alpha Grüße"), "Grüße")
check(table.concat(u.words("Grüße 世界_2."), "|"), "Grüße|世界_2")
check(u.safe("\27[31m"), "�[31m")
check(u.safe("x\194\155y"), "x�y")
check(u.safe("x\226\128\174y"), "x�y")
check(u.safe("a\255b"), "a�b")

local row = doc.line("a\t世é👩‍💻z", "", 4)
check(doc.cells(row), 11)
check(doc.snap(row, 7), 6)
check(doc.next(row, 6), 8)
check(doc.prev(row, 8), 6)
check(doc.slice(row, 5, 4), " 世é")
local left, right = doc.split(row, 3)
check(left, "a ")
check(right, "   世é👩‍💻z")
left, right = doc.split(row, 8)
check(left, "a\t世")
check(right, "é👩‍💻z")
check(doc.column_at_byte(row, #("a\t世e") + 1), 9)

for _, lang in ipairs({"none", "lua", "python", "c", "cpp", "ruby", "rust", "pascal"}) do
  for _, str in ipairs({'local Grüße = "世界 👩‍💻"', 'é = 1', '{Hallo} if Grüße then', '-- 😃', '"escaped\\"ä"'}) do
    local rendered = highlighter.highlight(str, lang)
    check(rendered:gsub("\27%[[0-9;]*m", ""), str)
    -- Each colored span, between escape sequences, is well-formed UTF-8.
    for span in rendered:gmatch("[^\27]+") do
      check(utf8.len(span) ~= nil, true)
    end
  end
end
print(("%d Unicode and rendering checks passed"):format(count))
