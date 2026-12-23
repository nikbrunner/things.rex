-- The open to-do: its fields, the cursor in them and what the keys do there. The store
-- holds the edit, and this holds the text buffers. A field is "title", "notes" or the
-- table of a checklist item, which the store keeps across saves.
local lists = require("things.lists")
local rows = require("things.rows")
local text = require("things.text")

local Editor = {}
Editor.__index = Editor

local CHECKLIST = "checklist-items"

function Editor.new(app, edit, key, after)
	local attributes = edit.attributes
	return setmetatable({
		app = app,
		edit = edit,
		key = key or "new",
		after = after,
		field = "title",
		title = text.new(attributes.title or ""),
		notes = text.new(attributes.notes or "", true),
		checks = {},
		history = text.history(),
	}, Editor)
end

-- The to-do that was open when the plugin stopped. An edit is plain data, so a new one from
-- the store takes all of it over, without asking Things.
function Editor.resume(app, open)
	local edit = app.store:new_todo(app.state.view)
	for key in pairs(edit) do
		edit[key] = nil
	end
	for key, value in pairs(open.edit) do
		edit[key] = value
	end
	local self = Editor.new(app, edit, open.key, open.after)
	self.below, self.back = open.below, open.back
	self.field = self:fields()[open.field] or "title"
	self:buffer().cursor = math.min(open.cursor, #self:buffer().text)
	return self
end

-- What resume needs, for the state of the block.
function Editor:kept()
	return {
		edit = self.edit,
		key = self.key,
		after = self.after,
		below = self.below,
		back = self.back,
		field = self:position(),
		cursor = self:buffer().cursor,
	}
end

function Editor:checklist()
	return self.edit.attributes[CHECKLIST] or {}
end

function Editor:buffer(field)
	field = field or self.field
	if type(field) == "string" then
		return self[field]
	end
	self.checks[field] = self.checks[field] or text.new(field.attributes.title or "")
	return self.checks[field]
end

function Editor:width(field)
	return math.max(1, self.app.list_width - (type(field) == "table" and 10 or 8))
end

-- Puts the open to-do in the list, in its own row or where it was when the list doesn't
-- have it, as a new one or one that just moved elsewhere.
function Editor:place(list)
	local at
	for i, row in ipairs(list) do
		local same = row.kind == "todo" and self.edit.id and row.item.id == self.edit.id
		if same and (not at or row.key == self.key) then
			at = i
		end
	end
	if at then
		self.key = list[at].key
	else
		local above = rows.index(list, self.after)
		at = above and above + (self.below or 1) or self.at
		if not at then
			at = 1
			while list[at] and list[at].kind ~= "blank" do
				at = at + 1
			end
			at = at + 1
		end
		at = math.min(at, #list + 1)
		while list[at] and (list[at].kind == "rule" or list[at].kind == "day") do
			at = at + 1
		end
		table.insert(list, at, {})
	end
	list[at] = { kind = "open", key = self.key, item = self.edit, selectable = true }
	-- The list is still empty after a restart, and says nothing about the place.
	if not self.app.snapshot then
		return
	end
	self.at, self.after = at, nil
	for i = at - 1, 1, -1 do
		if list[i].key then
			self.after, self.below = list[i].key, at - i
			break
		end
	end
end

local function take(buffer, value)
	if buffer.text ~= value then
		buffer.text, buffer.cursor = value, math.min(buffer.cursor, #value)
		while value:find("^[\128-\191]", buffer.cursor + 1) do
			buffer.cursor = buffer.cursor + 1
		end
	end
end

-- Takes over what a load or a save changed.
function Editor:refresh()
	local attributes, known = self.edit.attributes, type(self.field) == "string"
	take(self.title, attributes.title or "")
	take(self.notes, attributes.notes or "")
	for _, row in ipairs(self:checklist()) do
		known = known or row == self.field
		if self.checks[row] then
			take(self.checks[row], row.attributes.title or "")
		end
	end
	if not known then
		-- At the start, where a cmd+backspace meant for the item deletes nothing.
		self:go("notes", 0)
	end
	if not next(self.edit.dirty) then
		self.unsaved = nil
	end
end

function Editor:changed()
	local field, value = self.field, self:buffer().text
	if type(field) == "table" then
		self.edit:set_check(field, value)
	else
		self.edit:set(field, value)
	end
	self.typing, self.failed = true, nil
	self.app:save_soon()
end

function Editor:change(method, ...)
	if self.history:edit(self:buffer(), rex.time.monotonic(), method, ...) then
		self:changed()
	end
end

function Editor:insert(s)
	self:change("insert", s)
end

local function left_out(app, count)
	app:say("A checklist holds " .. lists.MAX_CHECKLIST .. " items" .. (count and ", left out: " .. count or ""), true)
end

function Editor:is_full()
	return #self:checklist() >= lists.MAX_CHECKLIST
end

-- Each line pasted into the checklist becomes an item of its own.
function Editor:paste(s)
	self.history:together(function()
		if type(self.field) == "string" then
			return self:insert(s)
		end
		local first, left = true, 0
		for line in s:gmatch("[^\r\n]+") do
			if not first and self:is_full() then
				left = left + 1
			else
				if not first then
					self:add_check("")
				end
				self:insert(line)
			end
			first = false
		end
		if left > 0 then
			left_out(self.app, left)
		end
	end)
end

function Editor:field_of(buffer)
	for _, field in ipairs(self:fields()) do
		if self:buffer(field) == buffer then
			return field
		end
	end
end

-- Takes a change of the history back with "from" and brings it again with "to". Its buffer
-- names a checklist item there, since an item that comes back is a new table.
function Editor:apply(change, side)
	local field = self:field_of(change.buffer)
	if change.kind == "item" and side == change.adds then
		if field then
			return false
		elseif self:is_full() then
			left_out(self.app)
			return true
		end
		local after = change.after and self:field_of(change.after)
		field = self.edit:add_check(change.buffer.text, after)
		self.checks[field] = change.buffer
		if not after then
			self.edit:move_check(field, "top")
		end
		if change.ticked then
			self.edit:tick_check(field)
		end
	elseif not field then
		return false
	elseif change.kind == "item" then
		self.edit:remove_check(field)
		field = change.after and self:field_of(change.after) or "notes"
	elseif change.kind == "tick" then
		self.edit:tick_check(field)
	elseif change.kind == "move" then
		self.field = field
		local steps = change[side] - self:position()
		for _ = 1, math.abs(steps) do
			self.edit:move_check(field, steps > 0 and "down" or "up")
		end
	elseif text.apply(change, side) then
		self.field = field
		self:changed()
	else
		return false
	end
	self.field, self.typing = field, false
	return true
end

-- The direction is "undo" or "redo".
function Editor:turn(direction)
	local done = self.history[direction](self.history, function(change, side)
		return self:apply(change, side)
	end)
	if done then
		self.app:save_soon()
	else
		self.app:say("Nothing to " .. direction, true)
	end
end

function Editor:move(method)
	self:buffer()[method](self:buffer())
end

function Editor:go(field, cursor)
	self.field, self.typing = field, false
	local buffer = self:buffer()
	buffer.cursor, buffer.column = cursor or #buffer.text, nil
end

function Editor:fields()
	local fields = { "title", "notes" }
	for _, row in ipairs(self:checklist()) do
		fields[#fields + 1] = row
	end
	return fields
end

function Editor:position()
	for i, field in ipairs(self:fields()) do
		if field == self.field then
			return i
		end
	end
end

-- Title, notes and checklist, whose items count as one field.
function Editor:tab(step)
	local fields = self:fields()
	local at = math.min(self:position(), 3)
	local to = (at - 1 + step) % math.min(#fields, 3) + 1
	self:go(step < 0 and to == 3 and fields[#fields] or fields[to])
end

function Editor:vertical(step)
	local buffer, width = self:buffer(), self:width(self.field)
	local width_of = rex.text.width
	self.typing = false
	if step < 0 and buffer:up(width, width_of) or step > 0 and buffer:down(width, width_of) then
		return
	end
	local field = self:fields()[self:position() + step]
	if not field then
		return
	end
	local _, _, column = buffer:layout(width, width_of)
	self:go(field, step > 0 and 0 or nil)
	-- Keeps the column on the first line below or the last line above.
	buffer, width = self:buffer(), self:width(field)
	local _, line = buffer:layout(width, width_of)
	buffer:line_start()
	if step < 0 then
		buffer.cursor = #buffer.text
		while select(3, buffer:layout(width, width_of)) > column do
			buffer:left()
		end
		return
	end
	while buffer.cursor < #buffer.text and select(3, buffer:layout(width, width_of)) < column do
		local before = buffer.cursor
		buffer:right()
		if select(2, buffer:layout(width, width_of)) ~= line then
			buffer.cursor = before
			break
		end
	end
end

function Editor:add_check(title)
	local items = self:checklist()
	local after = type(self.field) == "table" and self.field or items[#items]
	local row = self.edit:add_check(title, after)
	self.history:add({
		kind = "item",
		adds = "to",
		buffer = self:buffer(row),
		after = after and self:buffer(after),
	})
	self:go(row, 0)
	self.typing = true
	self.app:save_soon()
end

function Editor:start_checklist()
	local items = self:checklist()
	local last = items[#items]
	if last and self:buffer(last).text == "" then
		self:go(last)
	elseif self:is_full() then
		left_out(self.app)
	else
		self.field = last or self.field
		self:add_check("")
	end
end

function Editor:remove_check(to)
	local fields, at, buffer = self:fields(), self:position(), self:buffer()
	local steps = self.history.done
	local last = steps[#steps] or {}
	if buffer.text == "" and #last == 1 and last[1].kind == "item" and last[1].buffer == buffer then
		-- Return twice ends a checklist, which leaves nothing to undo.
		steps[#steps] = nil
	else
		self.history:add({
			kind = "item",
			adds = "from",
			buffer = buffer,
			after = at > 3 and self:buffer(fields[at - 1]) or nil,
			ticked = lists.is_done(self.field),
		})
	end
	self.edit:remove_check(self.field)
	self:go(to or at > 3 and fields[at - 1] or fields[at + 1] or "notes")
	self.app:save_soon()
end

function Editor:enter()
	local buffer = self:buffer()
	if self.field == "title" then
		self.app:close_todo()
	elseif self.field == "notes" then
		self:insert("\n")
	elseif buffer.text == "" then
		self:remove_check("title")
	elseif self:is_full() then
		left_out(self.app)
	else
		self.history:together(function()
			local rest = buffer.text:sub(buffer.cursor + 1)
			self:change("delete_to_end")
			self:add_check(rest)
		end)
	end
end

function Editor:backspace()
	if type(self.field) == "table" and self:buffer().text == "" then
		self:remove_check()
	else
		self:change("backspace")
	end
end

function Editor:delete_line()
	if type(self.field) == "table" then
		self:remove_check()
	else
		self:change("delete_to_line_start")
	end
end

function Editor:tick()
	self.edit:tick_check(self.field)
	self.history:add({ kind = "tick", buffer = self:buffer() })
	self.typing = false
	self.app:save_soon()
end

-- Moves the checklist item with the cursor, or the cursor through the text.
function Editor:shift(position)
	if type(self.field) == "table" then
		local from = self:position()
		self.edit:move_check(self.field, position)
		self.history:add({ kind = "move", buffer = self:buffer(), from = from, to = self:position() })
		self.typing = false
		self.app:save_soon()
	else
		local buffer = self:buffer()
		buffer.cursor = (position == "up" or position == "top") and 0 or #buffer.text
	end
end

return Editor
