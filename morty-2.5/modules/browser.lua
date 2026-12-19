local lfs = require("lfs")
local M = {}

function M.list(path)
  local ok, iter, state = pcall(lfs.dir, path)
  if not ok then return nil, iter end
  local entries = {}
  for name in iter, state do
    if name ~= "." then
      local full = path .. "/" .. name
      local mode = lfs.attributes(full, "mode")
      -- A broken link or a file removed while scanning can have no attributes.
      if mode == "directory" or mode == "file" then
        entries[#entries + 1] = {text = name, attr = mode, marked = false}
      end
    end
  end
  table.sort(entries, function(a, b)
    if a.text == ".." or b.text == ".." then return b.text ~= ".." end
    if a.attr ~= b.attr then return a.attr == "directory" end
    if a.text:lower() == b.text:lower() then return a.text < b.text end
    return a.text:lower() < b.text:lower()
  end)
  return entries
end

-- Inspect the directory entry itself at every depth. Removing a link must
-- never recurse into the linked directory.
function M.remove(path)
  if path == "" or path == "/" or path:match("/%.%.?$") then
    return nil, "Invalid selection"
  end
  local mode, err = lfs.symlinkattributes(path, "mode")
  if not mode then return nil, err end
  if mode ~= "directory" then return os.remove(path) end
  local ok, iter, state = pcall(lfs.dir, path)
  if not ok then return nil, iter end
  for name in iter, state do
    if name ~= "." and name ~= ".." then
      local removed, why = M.remove(path .. "/" .. name)
      if not removed then
        state:close()
        return nil, why
      end
    end
  end
  return lfs.rmdir(path)
end

return M
