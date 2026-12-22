-- Lite XL reads this file when this folder is opened as a project.
--
-- The tests write tens of thousands of files into tests/out/, and
-- tests/errors/ is one small file for each error message.  Neither is
-- indexed, so finding a file and searching the project stay quick.  Both
-- folders can still be opened by hand.
--
-- A pattern with a / inside is matched against the path from this folder,
-- which starts with a /.
local config = require "core.config"

local ignore = config.ignore_files
if type(ignore) ~= "table" then ignore = { ignore } end

for _, folder in ipairs { "^/tests/out/", "^/tests/errors/" } do
  local there = false
  for _, pattern in ipairs(ignore) do
    if pattern == folder then there = true end
  end
  if not there then table.insert(ignore, folder) end   -- read again: once is enough
end

config.ignore_files = ignore
