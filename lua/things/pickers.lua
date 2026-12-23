-- The boxes over a list: When, Deadline, Tags, Move, a name to type and "are you sure?".
-- Each has a label with a text input, a body of lines, and what enter does.
local dates = require("things.dates")
local find = require("things.find")
local icons = require("things.icons")
local paint = require("things.paint")
local rows = require("things.rows")
local text = require("things.text")

local span = paint.span

local WEEKS = 3

local Picker = {}
Picker.__index = Picker

local function new(app, kind, label, fields)
	fields.app, fields.kind, fields.label = app, kind, label
	fields.buffer, fields.history = fields.buffer or text.new(""), text.history()
	fields.at = 1
	return setmetatable(fields, Picker)
end

-- An input with the rows it finds, shared by all but the calendar and the question.
function Picker:body(width)
	local lines = {}
	for i, row in ipairs(self.list or {}) do
		lines[i] = row.selectable and paint.item(row, width, { selected = i == self.at, marked = i == self.at })
			or { left = { "  ", span(row.text or "", 8) } }
	end
	return lines, self.at
end

local function identity(row)
	return row and (row.item and row.item.id or row.value or row.text)
end

-- New rows start at the top. With `keep`, for the same text searched again, the chosen
-- row stays chosen.
function Picker:set(list, keep)
	local chosen = keep and identity(self:row())
	self.list = list
	self.at = rows.step(list, 0, 1) or 1
	for i, row in ipairs(list) do
		if chosen and row.selectable and identity(row) == chosen then
			self.at = i
			return
		end
	end
end

function Picker:changed()
	if self.update then
		self:update()
	end
end

function Picker:change(method, ...)
	if self.history:edit(self.buffer, rex.time.monotonic(), method, ...) then
		self:changed()
	end
end

function Picker:insert(s)
	self:change("insert", s)
end

function Picker:paste(s)
	self.history:together(function()
		self:insert(s)
	end)
end

-- The direction is "undo" or "redo".
function Picker:turn(direction)
	if self.history[direction](self.history, text.apply) then
		self:changed()
	else
		self.app:say("Nothing to " .. direction, true)
	end
end

function Picker:vertical(delta)
	self.at = rows.step(self.list or {}, self.at, delta) or self.at
end

function Picker:horizontal(delta)
	self.buffer[delta < 0 and "left" or "right"](self.buffer)
end

function Picker:row()
	return self.list and self.list[self.at]
end

-- When and Deadline

local Calendar = setmetatable({}, { __index = Picker })
Calendar.__index = Calendar

local ENTRIES = {
	today = { text = "Today", icon = icons.today, color = 11 },
	evening = { text = "This Evening", icon = icons.evening, color = 13 },
	someday = { text = "Someday", icon = icons.someday, color = 3 },
	reminder = { text = "Add Reminder", icon = icons.add, color = 8 },
	clear = { text = "Clear", icon = icons.clear, color = 8 },
}

local function calendar(app, items, fields)
	local today = app.store.today()
	local picker = setmetatable(new(app, fields.kind, fields.label, fields), Calendar)
	picker.items, picker.today, picker.date, picker.first = items, today, today, today
	return picker
end

function Calendar:typed()
	return self.buffer.text:find("%S") ~= nil
end

-- The day a to-do has for a reminder, which is today without a later one.
local function reminder_day(item, today)
	local when = item.attributes.when or ""
	local day = when:match("^%d+-%d+-%d+")
	return when:find("^evening") and "evening" or day and day > today and day or today
end

function Calendar:update(keep)
	if not self:typed() then
		self.list = nil
		return
	end
	local query = self.buffer.text
	local found = self.base and dates.parse(self.base .. " " .. query, self.today) or {}
	local own_days = found[1] and #self.items > 1
	if not found[1] then
		found = dates.parse(query, self.today, self.kind == "deadline")
	end
	local list = {}
	for _, choice in ipairs(found) do
		if not self.base or choice.reminder then
			local day = choice.when:match("^[^@]+")
			local entry = not own_days and ENTRIES[day == self.today and "today" or day]
				or { icon = icons.date, color = 1 }
			list[#list + 1] = {
				text = own_days and choice.reminder .. " on the day of each" or choice.label,
				icon = entry.icon,
				color = entry.color,
				value = choice.when,
				time = own_days and choice.reminder or nil,
				selectable = true,
			}
		end
	end
	if not list[1] then
		list[1] = { text = self.base and "No time like that" or "No date like that" }
	end
	self:set(list, keep)
end

function Calendar:body(width)
	if self.list then
		return Picker.body(self, width)
	elseif self.base then
		return { { left = { "  ", span("8am, 20:00, 7:30p", 8) } } }, 1
	end
	local lines, focus = {}, 1
	local cell = math.min(5, math.floor(width / 7))
	for _, stop in ipairs(self.stops) do
		if stop == "" then
			lines[#lines + 1] = {}
		elseif stop ~= "calendar" then
			local entry = ENTRIES[stop]
			local selected = self.stop == stop
			lines[#lines + 1] = paint.item({
				text = entry.text,
				icon = entry.icon,
				color = entry.color,
				right = stop == "clear" and self.clear_text and { text = self.clear_text } or nil,
			}, width, { selected = selected, marked = selected })
			focus = selected and #lines or focus
		else
			local names = {}
			for day = 1, 7 do
				local name = dates.weekday_name(dates.add("2024-01-01", day - 1)):sub(1, cell > 3 and 3 or 2)
				names[#names + 1] = span((" "):rep(cell - #name) .. name, 8)
			end
			lines[#lines + 1] = { left = names }
			for _, week in ipairs(dates.calendar(self.today, self.first, WEEKS)) do
				local left, cursor = {}, nil
				for day, entry in ipairs(week) do
					local pad = (" "):rep(cell - rex.text.width(entry.text))
					local color = entry.today and 11 or entry.text:find("%a") and 8 or nil
					left[#left + 1] = span(pad .. entry.text, color)
					if self.stop == "calendar" and entry.date == self.date then
						cursor = day * cell
						focus = #lines + 1
					end
				end
				lines[#lines + 1] = { left = left, chosen = cursor and { cursor - 3, 4 } }
			end
		end
	end
	return lines, focus
end

function Calendar:vertical(delta)
	if self.list then
		return Picker.vertical(self, delta)
	elseif self.base then
		return
	end
	if self.stop == "calendar" then
		local date = dates.add(self.date, 7 * delta)
		local last = dates.add(self.first, 7 * WEEKS - dates.weekday(self.first))
		if date <= last and date >= self.today then
			return self:show_date(date)
		end
	end
	for i, stop in ipairs(self.stops) do
		if stop == self.stop then
			local to = i + delta
			while self.stops[to] == "" do
				to = to + delta
			end
			self.stop = self.stops[to] or self.stop
			return
		end
	end
end

function Calendar:horizontal(delta)
	if self:typed() then
		return Picker.horizontal(self, delta)
	elseif self.stop == "calendar" then
		local date = dates.add(self.date, delta)
		if date >= self.today then
			self:show_date(date)
		end
	end
end

function Calendar:show_date(date)
	self.date = date
	local monday = dates.add(self.first, 1 - dates.weekday(self.first))
	if date < monday then
		self.first = date
	elseif date > dates.add(monday, 7 * WEEKS - 1) then
		self.first = dates.add(date, -7 * (WEEKS - 1))
	end
end

function Calendar:enter()
	local value, time
	if self.list then
		local row = self:row() or {}
		value, time = row.value, row.time
	elseif self.stop == "calendar" then
		value = self.date
	elseif self.stop == "reminder" and not self.base then
		self.base = #self.items > 1 and self.today or reminder_day(self.items[1], self.today)
		self.label = "Reminder"
		return
	elseif not self.base then
		value = self.values and self.values[self.stop] or self.stop
	end
	if value then
		self.app.overlay = nil
		self.apply(value, time)
	end
end

local M = { Picker = Picker }

function M.when(app, items)
	local when = items[1].attributes.when or ""
	local day = when:match("^%d+-%d+-%d+")
	local picker = calendar(app, items, {
		kind = "when",
		label = "When",
		stops = { "today", "evening", "", "calendar", "", "someday", "reminder", "clear" },
		stop = when:find("^evening") and "evening" or when == "someday" and "someday" or "today",
		values = { clear = "anytime" },
		clear_text = "back to Anytime",
		apply = function(value, time)
			local today = app.store.today()
			if not time then
				app:act(function(store)
					return store:set_when(items, value)
				end, "When: " .. dates.when_label(value == "today" and today or value, today))
				return
			end
			app:act(function(store)
				return store:change("When", items, function(item)
					local day = reminder_day(item, today)
					-- This evening has no reminder in the morning.
					return { when = (day == "evening" and time < "12:00" and today or day) .. "@" .. time }
				end)
			end, "Reminder: " .. time)
		end,
	})
	if day and day > picker.today then
		picker.stop = "calendar"
		picker:show_date(day)
	end
	return picker
end

function M.deadline(app, items)
	local picker = calendar(app, items, {
		kind = "deadline",
		label = "Deadline",
		stops = { "calendar", "", "clear" },
		stop = "calendar",
		values = { clear = "" },
		apply = function(value)
			app:act(function(store)
				return store:set_deadline(items, value)
			end, value == "" and "Deadline cleared" or "Deadline: " .. dates.long(value, app.store.today()))
		end,
	})
	local deadline = items[1].attributes.deadline
	if deadline and deadline > picker.today then
		picker:show_date(deadline)
	end
	return picker
end

-- Tags and Move

local function searching(app, picker)
	picker:update()
	app.overlay = picker
	app:search_soon()
	return picker
end

-- A line in place of the rows, while there are none.
local function hint(list, message)
	if not list[1] then
		list[1] = { text = message }
	end
	return list
end

function M.tags(app, items)
	local has = {}
	for _, item in ipairs(items) do
		for _, tag in ipairs(item.attributes.tags or {}) do
			has[tag:lower()] = (has[tag:lower()] or 0) + 1
		end
	end
	local picker = new(app, "tags", "Tags", { items = items })
	function picker:update(keep)
		local list = find.tags(self.buffer.text, app.found and app.found.tags or {})
		self:set(app.found and hint(list, "No tags yet, type a name for one") or list, keep)
		for _, row in ipairs(self.list) do
			if row.kind == "tag" and (has[row.text:lower()] or 0) == #items then
				row.right = { text = icons.chosen .. " " }
			end
		end
	end
	function picker:enter(stay)
		local row = self:row()
		if not row or not row.selectable then
			return
		end
		local title = row.title or row.text
		local remove = row.right ~= nil
		if not stay then
			app.overlay = nil
		end
		local done = app:act(function(store)
			return store:change_tags(items, remove and {} or { title }, remove and { title } or {})
		end, (remove and "Removed #" or "Tagged #") .. title)
		if done and stay then
			has[title:lower()] = remove and 0 or #items
			self.buffer, self.history = text.new(""), text.history()
			self:update(true)
		end
	end
	return searching(app, picker)
end

function M.move(app, items)
	local picker = new(app, "move", "Move", { items = items })
	function picker:update(keep)
		local list = {}
		if app.found then
			list = find.move(self.buffer.text, app.found)
		end
		-- A project moves into areas only.
		if items[1].type == "project" then
			for i = #list, 1, -1 do
				if list[i].kind ~= "area" then
					table.remove(list, i)
				end
			end
		end
		self:set(app.found and hint(list, "No areas to move to") or list, keep)
	end
	function picker:enter()
		local row = self:row()
		if not row or not row.selectable then
			return
		end
		app.overlay = nil
		local target = row.kind == "new" and { title = row.title }
			or { type = row.kind == "heading" and "heading" or row.item.type, id = row.item.id }
		app:act(function(store)
			return store:move(items, target)
		end, "Moved to " .. (row.kind == "heading" and row.right.text or row.title or row.text))
	end
	return searching(app, picker)
end

-- A name to type

function M.prompt(app, label, value, apply)
	local picker = new(app, "prompt", label, { buffer = text.new(value) })
	function picker:enter()
		local title = self.buffer.text:gsub("^%s+", ""):gsub("%s+$", "")
		if title ~= "" then
			app.overlay = nil
			apply(title)
		end
	end
	return picker
end

-- { question =, text =, verb =, run = }
function M.confirm(app, question)
	local picker = new(app, "confirm", question.question, question)
	function picker:body(width)
		local lines = {}
		for _, line in ipairs(rex.text.wrap(question.text, width - 3)) do
			lines[#lines + 1] = { left = { " ", span(line, 7) } }
		end
		lines[#lines + 1] = {}
		lines[#lines + 1] = {
			left = { " ", span("↩", 9, true), " " .. question.verb .. "   ", span("esc", 12, true), " keep" },
		}
		return lines, #lines
	end
	function picker:enter()
		app.overlay = nil
		question.run()
	end
	return picker
end

return M
