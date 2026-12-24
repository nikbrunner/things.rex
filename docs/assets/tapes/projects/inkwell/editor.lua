-- The text of one file, its cursor and what the window shows of it.
local markdown = require("inkwell.markdown")
local undo = require("inkwell.undo")

local Editor = {}
Editor.__index = Editor

function Editor.open(path)
  local file = assert(io.open(path))
  local text = file:read("*a")
  file:close()
  return setmetatable({ path = path, text = text, cursor = 1, top = 1 }, Editor)
end

function Editor:insert(typed)
  undo.remember(self)
  self.text = self.text:sub(1, self.cursor - 1) .. typed .. self.text:sub(self.cursor)
  self.cursor = self.cursor + #typed
  self.changed = true
end

function Editor:line()
  return select(2, self.text:sub(1, self.cursor - 1):gsub("\n", "")) + 1
end

-- Keeps two lines in view above and below the cursor.
function Editor:follow(height)
  local line = self:line()
  self.top = math.max(1, math.min(self.top, line - 2))
  self.top = math.max(self.top, line + 2 - height)
end

function Editor:draw(window)
  self:follow(window.height)
  for y, line in markdown.lines(self.text, self.top, window.height) do
    window:print(1, y, line)
  end
end

return Editor
