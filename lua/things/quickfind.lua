-- Quick Find: a box over the list with the places and to-dos that match what is typed.
local find = require("things.find")
local icons = require("things.icons")
local paint = require("things.paint")
local pickers = require("things.pickers")
local rows = require("things.rows")
local text = require("things.text")

local Find = setmetatable({}, { __index = pickers.Picker })
Find.__index = Find

local RULE = { rule = true }

function Find:update(keep)
	local app, query = self.app, self.buffer.text
	if self.more and self.more_query ~= query then
		self.more = nil
	end
	local list = {}
	if app.found then
		local recent = {}
		for _, view in ipairs(app.state.recent) do
			if rows.view_key(view) ~= rows.view_key(app.state.view) then
				recent[#recent + 1] = view
			end
		end
		local data = setmetatable({ found = self.more }, { __index = app.found })
		local result = find.search(query, data, { recent = recent })
		for _, group in ipairs({ result.places, result.todos }) do
			if list[1] and group[1] then
				list[#list + 1] = RULE
			end
			for _, row in ipairs(group) do
				list[#list + 1] = row
			end
		end
	end
	if query:find("%S") and not self.more then
		list[#list + 1] = list[1] and RULE or nil
		list[#list + 1] = {
			kind = "more",
			text = "Continue Search",
			icon = icons.search,
			color = 8,
			right = { text = "notes, checklists, Logbook" },
			selectable = true,
		}
	elseif self.more and not list[1] then
		list[1] = { text = "Nothing found" }
	end
	self:set(list, keep)
end

function Find:body(width)
	local lines = {}
	for i, row in ipairs(self.list) do
		if row.rule then
			lines[i] = { rule = { 2, width - 1 } }
		elseif row.selectable then
			lines[i] = paint.item(row, width, { selected = i == self.at, marked = i == self.at })
		else
			lines[i] = { left = { "  ", paint.span(row.text, 8) } }
		end
	end
	return lines, self.at
end

function Find:enter()
	local app, row = self.app, self:row()
	if not row or not row.selectable then
		return
	elseif row.kind == "more" then
		local query = self.buffer.text
		local found, err = app.store:continue_search(query)
		if not found then
			return app:say(err, true)
		end
		local at = self.at
		self.more, self.more_query = found, query
		self:update()
		self.at = self.list[at] and self.list[at].selectable and at or self.at
		return
	end
	app.overlay = nil
	if row.kind == "todo" then
		return app:reveal(row.item, row.logged)
	end
	local heading = row.kind == "heading" and row.item.id or nil
	if app:go(row.view, heading) and heading and not app:row() then
		app:say("“" .. row.text .. "” is not in this list", true)
	end
end

return function(app, query)
	if not app:leave() then
		return
	end
	app.overlay = setmetatable({
		app = app,
		kind = "find",
		label = "Quick Find",
		buffer = text.new(""),
		history = text.history(),
		at = 1,
	}, Find)
	app.overlay:update()
	app.overlay:insert(query)
	app:search_soon()
end
